-- NutriFresh v157.1 Combined Migration:
--   1. Role escalation guards (nf_staff_role_key, nf_employees, nf_staff_roles, nf_office_hr_requests)
--   2. Strict RLS separation (store_settings owner-only write, HR/Finance UPDATE, Owner-only DELETE)
--   3. Safe public inventory view (nf_inventory_public) + duplicate policy/index cleanup
--   4. PIN brute-force rate limiting (nf_pin_rate_limits) + session revocation on PIN change/reset
--   5. GPS NULL/zero bypass fix & multi-branch clock-out
--   6. Voucher expiry/ownership/min_spend enforcement + CSPRNG tokens + stockResults + multi-PO fix

-- ===== PART 1A: Role Guards, Safe View & Duplicate Index/Overload Cleanup =====

CREATE OR REPLACE FUNCTION public.nf_staff_role_key(p_tenant_id text DEFAULT 'nutrifresh'::text)
RETURNS text
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_role TEXT;
BEGIN
    IF public.nf_is_owner(p_tenant_id) THEN RETURN 'owner'; END IF;

    SELECT lower(COALESCE(role, '')) INTO v_role
    FROM public.nf_employees
    WHERE tenant_id = p_tenant_id
      AND lower(trim(COALESCE(email, ''))) = public.nf_current_email()
      AND COALESCE(status, 'Aktif') <> 'Non-Aktif'
    LIMIT 1;

    IF v_role IS NULL THEN RETURN 'anon'; END IF;
    IF v_role LIKE '%bendahara%' OR v_role LIKE '%keuangan%' OR v_role LIKE '%finance%' THEN RETURN 'bendahara'; END IF;
    IF v_role LIKE '%hr%' OR v_role LIKE '%sdm%' OR v_role LIKE '%personalia%' THEN RETURN 'hr'; END IF;
    RETURN 'karyawan';
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_guard_employee_role_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_tid text := COALESCE(NEW.tenant_id, 'nutrifresh');
    v_new_role text := lower(trim(COALESCE(NEW.role, '')));
    v_new_data_role text := lower(trim(COALESCE(NEW.data->>'role', '')));
    v_old_role text := CASE WHEN TG_OP = 'UPDATE' THEN lower(trim(COALESCE(OLD.role, ''))) ELSE '' END;
    v_old_data_role text := CASE WHEN TG_OP = 'UPDATE' THEN lower(trim(COALESCE(OLD.data->>'role', ''))) ELSE '' END;
    v_priv_regex text := '(owner|pemilik|bendahara|keuangan|finance)';
BEGIN
    IF COALESCE(auth.role(), '') = 'service_role' OR public.nf_is_owner(v_tid) THEN
        RETURN NEW;
    END IF;

    IF TG_OP = 'UPDATE'
       AND lower(trim(COALESCE(OLD.email, ''))) <> ''
       AND lower(trim(COALESCE(OLD.email, ''))) = public.nf_current_email()
       AND (v_new_role IS DISTINCT FROM v_old_role OR v_new_data_role IS DISTINCT FROM v_old_data_role) THEN
        RAISE EXCEPTION 'FORBIDDEN: Anda tidak dapat mengubah role akun Anda sendiri.';
    END IF;

    IF (v_new_role ~* v_priv_regex OR v_new_data_role ~* v_priv_regex) THEN
        IF TG_OP = 'INSERT'
           OR v_new_role IS DISTINCT FROM v_old_role
           OR v_new_data_role IS DISTINCT FROM v_old_data_role THEN
            RAISE EXCEPTION 'FORBIDDEN: Hanya Owner yang boleh menetapkan role Owner atau Bendahara/Keuangan.';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_nf_guard_employee_role ON public.nf_employees;
CREATE TRIGGER trg_nf_guard_employee_role
    BEFORE INSERT OR UPDATE ON public.nf_employees
    FOR EACH ROW EXECUTE FUNCTION public.nf_guard_employee_role_trg();

CREATE OR REPLACE FUNCTION public.nf_guard_staff_roles_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_tid text := COALESCE(NEW.tenant_id, 'nutrifresh');
    v_new_role text := lower(trim(COALESCE(NEW.role, '')));
    v_old_role text := CASE WHEN TG_OP = 'UPDATE' THEN lower(trim(COALESCE(OLD.role, ''))) ELSE '' END;
    v_priv_regex text := '(owner|pemilik|bendahara|keuangan|finance|\yhr\y|\ysdm\y|personalia)';
BEGIN
    IF COALESCE(auth.role(), '') = 'service_role' OR public.nf_is_owner(v_tid) THEN
        RETURN NEW;
    END IF;

    NEW.is_owner := false;
    IF NEW.data IS NOT NULL AND jsonb_typeof(NEW.data) = 'object' THEN
        NEW.data := NEW.data || jsonb_build_object('isOwner', false);
    END IF;

    IF v_new_role ~* v_priv_regex AND (TG_OP = 'INSERT' OR v_new_role IS DISTINCT FROM v_old_role) THEN
        RAISE EXCEPTION 'FORBIDDEN: Role administratif hanya dapat diubah oleh Owner.';
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_nf_guard_staff_roles ON public.nf_staff_roles;
CREATE TRIGGER trg_nf_guard_staff_roles
    BEFORE INSERT OR UPDATE ON public.nf_staff_roles
    FOR EACH ROW EXECUTE FUNCTION public.nf_guard_staff_roles_trg();

CREATE OR REPLACE FUNCTION public.nf_guard_hr_request_update_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_tid text := COALESCE(NEW.tenant_id, 'nutrifresh');
    v_caller_id text := public.nf_s2_caller_employee_id(v_tid);
    v_caller_name text := lower(trim(COALESCE(public.nf_s2_caller_employee_name(v_tid), '')));
    v_row_emp_id text := trim(COALESCE(OLD.data->>'employeeId', ''));
    v_row_emp_name text := lower(trim(COALESCE(OLD.emp_name, OLD.data->>'empName', '')));
    v_is_self boolean := false;
BEGIN
    IF COALESCE(auth.role(), '') = 'service_role' OR public.nf_is_owner(v_tid) THEN
        RETURN NEW;
    END IF;

    v_is_self := (v_caller_id <> '' AND v_row_emp_id = v_caller_id)
              OR (v_caller_name <> '' AND v_row_emp_name = v_caller_name);

    IF v_is_self AND COALESCE(OLD.status, 'Menunggu') = 'Menunggu' AND NEW.status IS DISTINCT FROM OLD.status THEN
        RAISE EXCEPTION 'FORBIDDEN: Anda tidak dapat menyetujui atau menolak pengajuan Anda sendiri.';
    END IF;

    IF public.nf_is_finance_access(v_tid) AND NOT public.nf_is_hr_access(v_tid) THEN
        IF COALESCE(OLD.req_type, OLD.data->>'type', '') <> 'Kasbon'
           OR COALESCE(OLD.status, '') <> 'Disetujui'
           OR NEW.status IS DISTINCT FROM OLD.status
           OR NEW.cash_amount IS DISTINCT FROM OLD.cash_amount THEN
            RAISE EXCEPTION 'FORBIDDEN: Bendahara hanya dapat mencairkan Kasbon yang sudah disetujui HR/Owner.';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_nf_guard_hr_request_update ON public.nf_office_hr_requests;
CREATE TRIGGER trg_nf_guard_hr_request_update
    BEFORE UPDATE ON public.nf_office_hr_requests
    FOR EACH ROW EXECUTE FUNCTION public.nf_guard_hr_request_update_trg();

CREATE OR REPLACE VIEW public.nf_inventory_public
WITH (security_invoker = true) AS
SELECT
    id, tenant_id, branch_id, name, category, unit, barcode,
    price, stock, min_stock, active, img_url,
    (COALESCE(data, '{}'::jsonb) - 'cost' - 'juiceRecipe') AS data,
    updated_at
FROM public.nf_inventory
WHERE active IS DISTINCT FROM false;

GRANT SELECT ON public.nf_inventory_public TO anon, authenticated;

DROP INDEX IF EXISTS public.idx_nf_mem_email;
DROP INDEX IF EXISTS public.idx_nf_mem_phone;
DROP FUNCTION IF EXISTS public.nf_customer_get_orders(jsonb, text);

-- ===== PART 1B: RLS Hardening & Duplicate Policy Cleanup =====

DROP POLICY IF EXISTS set_staff_operational ON public.nf_settings;
CREATE POLICY set_staff_operational ON public.nf_settings
    FOR ALL TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)) AND id = 'active_shift_state')
    WITH CHECK ((SELECT public.nf_is_staff(tenant_id)) AND id = 'active_shift_state');

DROP POLICY IF EXISTS off_hr_owner_upd ON public.nf_office_hr_requests;
DROP POLICY IF EXISTS off_hr_mgmt_upd ON public.nf_office_hr_requests;
CREATE POLICY off_hr_mgmt_upd ON public.nf_office_hr_requests
    FOR UPDATE TO authenticated
    USING (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_is_hr_access(tenant_id))
        OR (SELECT public.nf_is_finance_access(tenant_id))
    )
    WITH CHECK (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_is_hr_access(tenant_id))
        OR (SELECT public.nf_is_finance_access(tenant_id))
    );

DROP POLICY IF EXISTS tx_staff_all ON public.nf_transactions;
DROP POLICY IF EXISTS tx_staff_sel ON public.nf_transactions;
DROP POLICY IF EXISTS tx_staff_ins ON public.nf_transactions;
DROP POLICY IF EXISTS tx_staff_upd ON public.nf_transactions;
DROP POLICY IF EXISTS tx_owner_del ON public.nf_transactions;
CREATE POLICY tx_staff_sel ON public.nf_transactions FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY tx_staff_ins ON public.nf_transactions FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY tx_staff_upd ON public.nf_transactions FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY tx_owner_del ON public.nf_transactions FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS att_staff_all ON public.nf_attendance;
DROP POLICY IF EXISTS att_staff_sel ON public.nf_attendance;
DROP POLICY IF EXISTS att_staff_ins ON public.nf_attendance;
DROP POLICY IF EXISTS att_staff_upd ON public.nf_attendance;
DROP POLICY IF EXISTS att_owner_del ON public.nf_attendance;
CREATE POLICY att_staff_sel ON public.nf_attendance FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY att_staff_ins ON public.nf_attendance FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY att_staff_upd ON public.nf_attendance FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY att_owner_del ON public.nf_attendance FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS exp_staff_all ON public.nf_expenses;
DROP POLICY IF EXISTS exp_staff_sel ON public.nf_expenses;
DROP POLICY IF EXISTS exp_staff_ins ON public.nf_expenses;
DROP POLICY IF EXISTS exp_staff_upd ON public.nf_expenses;
DROP POLICY IF EXISTS exp_owner_del ON public.nf_expenses;
CREATE POLICY exp_staff_sel ON public.nf_expenses FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY exp_staff_ins ON public.nf_expenses FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY exp_staff_upd ON public.nf_expenses FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY exp_owner_del ON public.nf_expenses FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS shf_staff_all ON public.nf_shift_logs;
DROP POLICY IF EXISTS shf_staff_sel ON public.nf_shift_logs;
DROP POLICY IF EXISTS shf_staff_ins ON public.nf_shift_logs;
DROP POLICY IF EXISTS shf_staff_upd ON public.nf_shift_logs;
DROP POLICY IF EXISTS shf_owner_del ON public.nf_shift_logs;
CREATE POLICY shf_staff_sel ON public.nf_shift_logs FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY shf_staff_ins ON public.nf_shift_logs FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY shf_staff_upd ON public.nf_shift_logs FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY shf_owner_del ON public.nf_shift_logs FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS pur_staff_all ON public.nf_purchases;
DROP POLICY IF EXISTS pur_staff_sel ON public.nf_purchases;
DROP POLICY IF EXISTS pur_staff_ins ON public.nf_purchases;
DROP POLICY IF EXISTS pur_staff_upd ON public.nf_purchases;
DROP POLICY IF EXISTS pur_owner_del ON public.nf_purchases;
CREATE POLICY pur_staff_sel ON public.nf_purchases FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY pur_staff_ins ON public.nf_purchases FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY pur_staff_upd ON public.nf_purchases FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY pur_owner_del ON public.nf_purchases FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS wst_staff_all ON public.nf_waste_logs;
DROP POLICY IF EXISTS wst_staff_sel ON public.nf_waste_logs;
DROP POLICY IF EXISTS wst_staff_ins ON public.nf_waste_logs;
DROP POLICY IF EXISTS wst_staff_upd ON public.nf_waste_logs;
DROP POLICY IF EXISTS wst_owner_del ON public.nf_waste_logs;
CREATE POLICY wst_staff_sel ON public.nf_waste_logs FOR SELECT TO authenticated USING ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY wst_staff_ins ON public.nf_waste_logs FOR INSERT TO authenticated WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY wst_staff_upd ON public.nf_waste_logs FOR UPDATE TO authenticated USING ((SELECT public.nf_is_staff(tenant_id))) WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));
CREATE POLICY wst_owner_del ON public.nf_waste_logs FOR DELETE TO authenticated USING ((SELECT public.nf_is_owner(tenant_id)));

DROP POLICY IF EXISTS nf_owner_read_error_logs ON public.nf_error_logs;
DROP POLICY IF EXISTS nf_hr_announcements_auth_all ON public.nf_hr_announcements;
DROP POLICY IF EXISTS nf_hr_dzikir_auth_all ON public.nf_hr_dzikir;
DROP POLICY IF EXISTS nf_hr_leave_quotas_auth_all ON public.nf_hr_leave_quotas;
DROP POLICY IF EXISTS nf_hr_loans_auth_all ON public.nf_hr_loans;
DROP POLICY IF EXISTS nf_hr_schedules_auth_all ON public.nf_hr_schedules;
DROP POLICY IF EXISTS mem_public_upsert ON public.nf_members;
DROP POLICY IF EXISTS mem_self_update ON public.nf_members;

-- ===== PART 2: PIN Rate Limits, GPS Bypass Fix, Voucher & RPC Hardening =====

CREATE TABLE IF NOT EXISTS public.nf_pin_rate_limits (
    key text PRIMARY KEY,
    fail_count integer NOT NULL DEFAULT 0,
    locked_until timestamptz NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.nf_pin_rate_limits ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.nf_check_pin_lock(p_key text)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_until timestamptz;
BEGIN
    SELECT locked_until INTO v_until
    FROM public.nf_pin_rate_limits
    WHERE key = p_key;

    IF v_until IS NOT NULL AND v_until > now() THEN
        RETURN v_until;
    END IF;
    RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_record_pin_result(p_key text, p_ok boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
BEGIN
    IF p_ok THEN
        DELETE FROM public.nf_pin_rate_limits WHERE key = p_key;
        RETURN;
    END IF;

    INSERT INTO public.nf_pin_rate_limits (key, fail_count, locked_until, updated_at)
    VALUES (p_key, 1, NULL, now())
    ON CONFLICT (key) DO UPDATE
    SET fail_count = CASE
            WHEN nf_pin_rate_limits.locked_until IS NOT NULL AND nf_pin_rate_limits.locked_until <= now() THEN 1
            ELSE nf_pin_rate_limits.fail_count + 1
        END,
        locked_until = CASE
            WHEN (CASE WHEN nf_pin_rate_limits.locked_until IS NOT NULL AND nf_pin_rate_limits.locked_until <= now() THEN 1 ELSE nf_pin_rate_limits.fail_count + 1 END) >= 5
            THEN now() + interval '15 minutes'
            ELSE NULL
        END,
        updated_at = now();
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_check_pin_lock(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.nf_record_pin_result(text, boolean) FROM PUBLIC, anon, authenticated;

ALTER TABLE public.nf_recovery_challenges
    ADD COLUMN IF NOT EXISTS attempt_count integer NOT NULL DEFAULT 0;

CREATE OR REPLACE FUNCTION public.nf_verify_owner_pin(p_pin text, p_tenant_id text DEFAULT 'nutrifresh'::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_raw TEXT := trim(COALESCE(p_pin, ''));
    v_stored TEXT;
    v_salted_sha TEXT;
    v_legacy_sha TEXT;
    v_ok BOOLEAN := FALSE;
    v_lock_key TEXT := 'owner:' || COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh') || ':' || COALESCE(public.nf_current_email(), 'anon');
    v_locked TIMESTAMPTZ;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Login staf aktif diperlukan.';
    END IF;

    v_locked := public.nf_check_pin_lock(v_lock_key);
    IF v_locked IS NOT NULL THEN
        RETURN jsonb_build_object('ok', false, 'locked', true, 'reason', 'Terlalu banyak percobaan PIN Owner salah. Tunggu 15 menit.');
    END IF;

    IF v_raw = '' THEN RETURN jsonb_build_object('ok', false); END IF;

    SELECT COALESCE(data->>'ownerPinHash', '') INTO v_stored
    FROM public.nf_settings
    WHERE tenant_id = p_tenant_id AND id = 'security_config';

    IF COALESCE(v_stored, '') = '' THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'PIN Owner belum dikonfigurasi di server.');
    END IF;

    IF v_stored LIKE '$2%' THEN
        v_ok := (extensions.crypt(v_raw, v_stored) = v_stored);
    ELSE
        v_salted_sha := encode(extensions.digest('NF_CILACAP_2026_SALT::' || v_raw, 'sha256'), 'hex');
        v_legacy_sha := encode(extensions.digest(v_raw, 'sha256'), 'hex');
        v_ok := (v_salted_sha = v_stored OR v_legacy_sha = v_stored);
        IF v_ok THEN
            UPDATE public.nf_settings
            SET data = jsonb_set(data, '{ownerPinHash}', to_jsonb(extensions.crypt(v_raw, extensions.gen_salt('bf', 10))), true),
                updated_at = NOW()
            WHERE tenant_id = p_tenant_id AND id = 'security_config';
        END IF;
    END IF;

    PERFORM public.nf_record_pin_result(v_lock_key, v_ok);
    RETURN jsonb_build_object('ok', v_ok);
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_verify_employee_pin(p_employee_id text, p_pin text, p_tenant_id text DEFAULT 'nutrifresh'::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_emp public.nf_employees%ROWTYPE;
    v_hash TEXT;
    v_lock_key TEXT;
    v_locked TIMESTAMPTZ;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Perangkat toko wajib terhubung akun Google staf/Owner aktif.';
    END IF;

    IF p_pin IS NULL OR length(trim(p_pin)) < 4 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'PIN tidak valid.');
    END IF;

    v_lock_key := 'emp:' || COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh') || ':' || COALESCE(trim(p_employee_id), '');
    v_locked := public.nf_check_pin_lock(v_lock_key);
    IF v_locked IS NOT NULL THEN
        RETURN jsonb_build_object('ok', false, 'locked', true, 'reason', 'Terlalu banyak percobaan PIN pegawai salah. Tunggu 15 menit.');
    END IF;

    SELECT * INTO v_emp
    FROM public.nf_employees
    WHERE tenant_id = p_tenant_id AND id = p_employee_id AND COALESCE(status, 'Aktif') <> 'Non-Aktif';

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'Pegawai tidak ditemukan atau non-aktif.');
    END IF;

    SELECT pin_hash INTO v_hash
    FROM public.nf_private_pins
    WHERE tenant_id = p_tenant_id AND employee_id = p_employee_id;

    IF v_hash IS NULL THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'PIN pegawai belum diatur oleh Owner/HR.');
    END IF;

    IF extensions.crypt(trim(p_pin), v_hash) = v_hash THEN
        PERFORM public.nf_record_pin_result(v_lock_key, true);
        RETURN jsonb_build_object(
            'ok', true,
            'employee', jsonb_build_object(
                'id', v_emp.id,
                'name', v_emp.name,
                'email', COALESCE(v_emp.email, '-'),
                'role', COALESCE(v_emp.role, 'Kasir & Operasional'),
                'branch', COALESCE(v_emp.branch, 'Cabang 1 - Cilacap Tengah')
            )
        );
    END IF;

    PERFORM public.nf_record_pin_result(v_lock_key, false);
    RETURN jsonb_build_object('ok', false, 'reason', 'PIN pribadi pegawai salah.');
END;
$function$;

DROP FUNCTION IF EXISTS public.nf_member_login_pin(text, text, text);
CREATE OR REPLACE FUNCTION public.nf_member_login_pin(
    p_phone text,
    p_pin text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_soft_error boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_pin text := trim(COALESCE(p_pin, ''));
    v_m record;
    v_res jsonb;
    v_tok text;
    v_lock_key text;
    v_locked timestamptz;
BEGIN
    IF length(v_phone) < 10 THEN
        IF p_soft_error THEN RETURN jsonb_build_object('ok', false, 'error', 'INVALID_PHONE: Nomor WhatsApp tidak valid.'); END IF;
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp tidak valid.';
    END IF;

    v_lock_key := 'mem:' || COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh') || ':' || v_phone;
    v_locked := public.nf_check_pin_lock(v_lock_key);
    IF v_locked IS NOT NULL THEN
        IF p_soft_error THEN RETURN jsonb_build_object('ok', false, 'error', 'PIN_LOCKED: Terlalu banyak percobaan PIN salah. Tunggu 15 menit.'); END IF;
        RAISE EXCEPTION 'PIN_LOCKED: Terlalu banyak percobaan PIN salah. Tunggu 15 menit.';
    END IF;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1;

    IF NOT FOUND THEN
        IF p_soft_error THEN RETURN jsonb_build_object('ok', false, 'error', 'NOT_FOUND: Nomor WhatsApp belum terdaftar. Silakan pilih tab Daftar Baru.'); END IF;
        RAISE EXCEPTION 'NOT_FOUND: Nomor WhatsApp belum terdaftar. Silakan pilih tab Daftar Baru.';
    END IF;

    IF v_m.pin_hash IS NULL OR v_m.pin_hash = '' THEN
        IF p_soft_error THEN RETURN jsonb_build_object('ok', false, 'error', 'NO_PIN_SET: Nomor WA Anda sudah punya data di kasir, namun belum membuat PIN 6 digit. Silakan pilih tab Daftar Baru memakai nomor ini untuk membuat PIN (poin lama Anda tetap aman!).'); END IF;
        RAISE EXCEPTION 'NO_PIN_SET: Nomor WA Anda sudah punya data di kasir, namun belum membuat PIN 6 digit. Silakan pilih tab Daftar Baru memakai nomor ini untuk membuat PIN (poin lama Anda tetap aman!).';
    END IF;

    IF extensions.crypt(v_pin, v_m.pin_hash) <> v_m.pin_hash THEN
        IF p_soft_error THEN
            PERFORM public.nf_record_pin_result(v_lock_key, false);
            RETURN jsonb_build_object('ok', false, 'error', 'WRONG_PIN: PIN 6 digit salah. Coba lagi atau klik Lupa PIN.');
        END IF;
        RAISE EXCEPTION 'WRONG_PIN: PIN 6 digit salah. Coba lagi atau klik Lupa PIN.';
    END IF;

    PERFORM public.nf_record_pin_result(v_lock_key, true);
    v_res := public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_m.id, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_member_reset_pin_via_email_otp(p_new_pin text, p_tenant_id text DEFAULT 'nutrifresh'::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_email text := lower(trim(COALESCE(auth.jwt() ->> 'email', '')));
    v_pin text := trim(COALESCE(p_new_pin, ''));
    v_m record;
    v_new_hash text;
    v_data jsonb;
    v_res jsonb;
    v_tok text;
BEGIN
    IF v_email = '' THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Verifikasi kode OTP email belum selesai.';
    END IF;

    IF v_pin !~ '^[0-9]{6}$' THEN
        RAISE EXCEPTION 'INVALID_PIN: PIN baru harus tepat 6 digit angka.';
    END IF;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id
      AND lower(trim(COALESCE(email, ''))) = v_email
    ORDER BY COALESCE(total_spend, 0) DESC, updated_at DESC NULLS LAST
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'MEMBER_NOT_FOUND: Email % belum terdaftar sebagai Member NutriFresh.', v_email;
    END IF;

    v_new_hash := extensions.crypt(v_pin, extensions.gen_salt('bf'));
    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object('pinResetViaEmailAt', now());

    UPDATE public.nf_members
    SET pin_hash = v_new_hash,
        pin_updated_at = now(),
        data = v_data,
        updated_at = now()
    WHERE id = v_m.id
      AND tenant_id = p_tenant_id;

    DELETE FROM public.nf_member_sessions
    WHERE tenant_id = p_tenant_id AND member_id = v_m.id;

    v_res := public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_m.id, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_member_update_profile(
    p_phone text,
    p_name text,
    p_address text DEFAULT ''::text,
    p_address_note text DEFAULT ''::text,
    p_current_pin text DEFAULT ''::text,
    p_new_pin text DEFAULT ''::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
    v_auth text := trim(COALESCE(p_current_pin, ''));
    v_m record;
    v_is_google_owner boolean := false;
    v_has_session boolean := false;
    v_pin_ok boolean := false;
    v_new_hash text;
    v_data jsonb;
BEGIN
    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id
      AND (
          (v_phone <> '' AND (phone = v_phone OR id = v_phone))
          OR (v_email <> '' AND lower(trim(COALESCE(email, ''))) = v_email)
      )
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Data member tidak ditemukan.';
    END IF;

    v_is_google_owner := (v_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_email);
    IF left(v_auth, 4) = 'SES:' THEN
        v_has_session := public.nf_verify_member_session(v_m.id, v_auth, p_tenant_id);
    ELSIF v_auth <> '' AND v_m.pin_hash IS NOT NULL THEN
        v_pin_ok := (extensions.crypt(v_auth, v_m.pin_hash) = v_m.pin_hash);
    END IF;

    IF trim(COALESCE(p_new_pin, '')) <> '' THEN
        IF NOT (v_is_google_owner OR v_pin_ok) THEN
            RAISE EXCEPTION 'WRONG_PIN: PIN saat ini tidak cocok.';
        END IF;
        IF trim(p_new_pin) !~ '^[0-9]{6}$' THEN
            RAISE EXCEPTION 'INVALID_PIN: PIN baru harus tepat 6 digit angka.';
        END IF;
        v_new_hash := extensions.crypt(trim(p_new_pin), extensions.gen_salt('bf'));
    ELSE
        IF NOT (v_is_google_owner OR v_pin_ok OR v_has_session) THEN
            RAISE EXCEPTION 'UNAUTHORIZED: Sesi member habis, silakan masuk ulang.';
        END IF;
        v_new_hash := v_m.pin_hash;
    END IF;

    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object(
        'name', COALESCE(NULLIF(trim(p_name), ''), v_m.name),
        'address', trim(COALESCE(p_address, '')),
        'addressNote', trim(COALESCE(p_address_note, ''))
    );

    UPDATE public.nf_members
    SET name = COALESCE(NULLIF(trim(p_name), ''), name),
        address = trim(COALESCE(p_address, '')),
        address_note = trim(COALESCE(p_address_note, '')),
        pin_hash = v_new_hash,
        pin_updated_at = CASE WHEN trim(COALESCE(p_new_pin, '')) <> '' THEN now() ELSE pin_updated_at END,
        data = v_data,
        updated_at = now()
    WHERE id = v_m.id;

    IF trim(COALESCE(p_new_pin, '')) <> '' THEN
        DELETE FROM public.nf_member_sessions
        WHERE tenant_id = p_tenant_id AND member_id = v_m.id;
    END IF;

    RETURN public.nf_build_member_portal_json(v_m.id, p_tenant_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_clock_in_server(
    p_employee_id text,
    p_employee_name text,
    p_employee_role text,
    p_shift_name text,
    p_lat double precision,
    p_lng double precision,
    p_note text DEFAULT '-'::text,
    p_device_id text DEFAULT ''::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_settings JSONB;
    v_br_cfg JSONB;
    v_store_lat DOUBLE PRECISION;
    v_store_lng DOUBLE PRECISION;
    v_max_radius INTEGER;
    v_dist_m INTEGER;
    v_now_utc TIMESTAMPTZ := NOW();
    v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
    v_date_str TEXT := to_char(v_now_wib, 'YYYY-MM-DD');
    v_shift_start_str TEXT;
    v_shift_start_ts TIMESTAMP;
    v_late_tol INTEGER;
    v_late_min INTEGER;
    v_status TEXT;
    v_att_id TEXT;
    v_record JSONB;
    v_caller_emp_id TEXT := public.nf_s2_caller_employee_id(p_tenant_id);
    v_emp public.nf_employees%ROWTYPE;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melakukan absensi.';
    END IF;

    IF p_lat IS NULL OR p_lng IS NULL OR (p_lat = 0 AND p_lng = 0) OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180 THEN
        RAISE EXCEPTION 'GPS_WAJIB: Koordinat GPS tidak valid. Aktifkan lokasi perangkat Anda.';
    END IF;

    SELECT * INTO v_emp
    FROM public.nf_employees
    WHERE tenant_id = p_tenant_id AND id = p_employee_id AND COALESCE(status, 'Aktif') <> 'Non-Aktif'
    LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'PEGAWAI_TIDAK_AKTIF: Data karyawan tidak ditemukan atau non-aktif.';
    END IF;

    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_s2_is_hr_admin(p_tenant_id)
       AND NOT public.nf_is_caller_terminal_device(p_tenant_id)
       AND v_caller_emp_id <> p_employee_id THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Anda hanya dapat melakukan absen untuk akun Anda sendiri.';
    END IF;

    SELECT COALESCE(data, '{}'::jsonb) INTO v_settings
    FROM public.nf_settings
    WHERE tenant_id = p_tenant_id AND id = 'store_settings';

    v_br_cfg := COALESCE(v_settings->'branches'->p_branch_id, '{}'::jsonb);
    v_store_lat := COALESCE((v_br_cfg->>'storeLat')::double precision, (v_settings->>'storeLat')::double precision, -7.705366);
    v_store_lng := COALESCE((v_br_cfg->>'storeLng')::double precision, (v_settings->>'storeLng')::double precision, 109.014959);
    v_max_radius := COALESCE((v_br_cfg->>'storeRadiusMeters')::integer, (v_settings->>'storeRadiusMeters')::integer, 50);
    v_late_tol := COALESCE((v_settings->>'lateToleranceMinutes')::integer, 10);

    v_dist_m := ROUND(
        6371000 * 2 * asin(sqrt(
            power(sin(radians((p_lat - v_store_lat) / 2)), 2) +
            cos(radians(v_store_lat)) * cos(radians(p_lat)) *
            power(sin(radians((p_lng - v_store_lng) / 2)), 2)
        ))
    )::integer;

    IF v_dist_m IS NULL OR v_dist_m > v_max_radius THEN
        RAISE EXCEPTION 'DI_LUAR_RADIUS: Jarak Anda % meter (maksimal % meter dari toko).', COALESCE(v_dist_m, 99999), v_max_radius;
    END IF;

    v_att_id := 'ATT-' || v_date_str || '-' || p_employee_id;
    IF EXISTS (SELECT 1 FROM public.nf_attendance WHERE tenant_id = p_tenant_id AND id = v_att_id) THEN
        RAISE EXCEPTION 'SUDAH_ABSEN: Anda sudah melakukan Absen Masuk hari ini.';
    END IF;

    v_shift_start_str := CASE
        WHEN p_shift_name ILIKE '%2%' OR p_shift_name ILIKE '%sore%' THEN COALESCE(v_settings->>'shift2Start', '14:00')
        ELSE COALESCE(v_settings->>'shift1Start', '07:00')
    END;

    v_shift_start_ts := (v_date_str || ' ' || v_shift_start_str || ':00')::timestamp;
    v_late_min := GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (v_now_wib - v_shift_start_ts)) / 60)::integer);

    IF v_late_min > v_late_tol THEN
        IF trim(COALESCE(p_note, '')) IN ('', '-') THEN
            RAISE EXCEPTION 'WAJIB_ALASAN: Terlambat % menit (waktu server). Mohon isi keterangan.', v_late_min;
        END IF;
        v_status := 'Terlambat ' || v_late_min || ' Menit';
    ELSE
        v_status := 'Tepat Waktu';
    END IF;

    v_record := jsonb_build_object(
        'id', v_att_id,
        'dateStr', v_date_str,
        'shiftName', COALESCE(p_shift_name, 'Shift 1'),
        'employeeId', p_employee_id,
        'employeeName', COALESCE(NULLIF(trim(v_emp.name), ''), p_employee_name),
        'employeeRole', COALESCE(v_emp.role, p_employee_role, 'Karyawan'),
        'clockInTime', to_char(v_now_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'clockOutTime', NULL,
        'durationMinutes', 0,
        'durationText', '-',
        'distanceMeters', v_dist_m,
        'status', v_status,
        'note', COALESCE(NULLIF(trim(p_note), ''), '-'),
        'deviceId', COALESCE(p_device_id, ''),
        'serverVerified', true
    );

    INSERT INTO public.nf_attendance (
        tenant_id, branch_id, id, date_str, employee_id, employee_name,
        shift_name, clock_in_time, clock_out_time, status, data, updated_at
    ) VALUES (
        p_tenant_id, p_branch_id, v_att_id, v_date_str, p_employee_id, v_record->>'employeeName',
        COALESCE(p_shift_name, 'Shift 1'), v_now_utc, NULL, v_status, v_record, v_now_utc
    );

    RETURN v_record;
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_clock_out_server(
    p_employee_id text,
    p_lat double precision,
    p_lng double precision,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_settings JSONB;
    v_br_cfg JSONB;
    v_store_lat DOUBLE PRECISION;
    v_store_lng DOUBLE PRECISION;
    v_max_radius INTEGER;
    v_dist_m INTEGER;
    v_now_utc TIMESTAMPTZ := NOW();
    v_now_wib TIMESTAMP := NOW() AT TIME ZONE 'Asia/Jakarta';
    v_date_str TEXT := to_char(v_now_wib, 'YYYY-MM-DD');
    v_row public.nf_attendance%ROWTYPE;
    v_diff_mins INTEGER;
    v_dur_text TEXT;
    v_new_data JSONB;
    v_caller_emp_id TEXT := public.nf_s2_caller_employee_id(p_tenant_id);
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melakukan absensi.';
    END IF;

    IF p_lat IS NULL OR p_lng IS NULL OR (p_lat = 0 AND p_lng = 0) OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180 THEN
        RAISE EXCEPTION 'GPS_WAJIB: Koordinat GPS tidak valid. Aktifkan lokasi perangkat Anda.';
    END IF;

    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_s2_is_hr_admin(p_tenant_id)
       AND NOT public.nf_is_caller_terminal_device(p_tenant_id)
       AND v_caller_emp_id <> p_employee_id THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Anda hanya dapat melakukan absen pulang untuk akun Anda sendiri.';
    END IF;

    SELECT * INTO v_row
    FROM public.nf_attendance
    WHERE tenant_id = p_tenant_id
      AND date_str = v_date_str
      AND employee_id = p_employee_id
      AND clock_out_time IS NULL
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'BELUM_ABSEN_MASUK: Tidak ditemukan catatan Absen Masuk aktif hari ini.';
    END IF;

    SELECT COALESCE(data, '{}'::jsonb) INTO v_settings
    FROM public.nf_settings
    WHERE tenant_id = p_tenant_id AND id = 'store_settings';

    v_br_cfg := COALESCE(v_settings->'branches'->COALESCE(NULLIF(v_row.branch_id, ''), 'cabang-1'), '{}'::jsonb);
    v_store_lat := COALESCE((v_br_cfg->>'storeLat')::double precision, (v_settings->>'storeLat')::double precision, -7.705366);
    v_store_lng := COALESCE((v_br_cfg->>'storeLng')::double precision, (v_settings->>'storeLng')::double precision, 109.014959);
    v_max_radius := COALESCE((v_br_cfg->>'storeRadiusMeters')::integer, (v_settings->>'storeRadiusMeters')::integer, 50);

    v_dist_m := ROUND(
        6371000 * 2 * asin(sqrt(
            power(sin(radians((p_lat - v_store_lat) / 2)), 2) +
            cos(radians(v_store_lat)) * cos(radians(p_lat)) *
            power(sin(radians((p_lng - v_store_lng) / 2)), 2)
        ))
    )::integer;

    IF v_dist_m IS NULL OR v_dist_m > v_max_radius THEN
        RAISE EXCEPTION 'DI_LUAR_RADIUS: Jarak Anda % meter (maksimal % meter dari toko).', COALESCE(v_dist_m, 99999), v_max_radius;
    END IF;

    v_diff_mins := GREATEST(1, ROUND(EXTRACT(EPOCH FROM (v_now_utc - v_row.clock_in_time)) / 60)::integer);
    v_dur_text := (v_diff_mins / 60)::text || 'j ' || (v_diff_mins % 60)::text || 'm';

    v_new_data := COALESCE(v_row.data, '{}'::jsonb)
        || jsonb_build_object(
            'clockOutTime', to_char(v_now_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
            'durationMinutes', v_diff_mins,
            'durationText', v_dur_text,
            'clockOutDistanceMeters', v_dist_m
        );

    UPDATE public.nf_attendance
    SET clock_out_time = v_now_utc, data = v_new_data, updated_at = v_now_utc
    WHERE tenant_id = p_tenant_id AND id = v_row.id;

    RETURN v_new_data;
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_get_office_cash_summary(p_tenant_id text DEFAULT 'nutrifresh'::text, p_branch_id text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_main_cash NUMERIC := 0;
    v_reserve_cash NUMERIC := 0;
    v_emp_receivable NUMERIC := 0;
    v_total_rows BIGINT := 0;
BEGIN
    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_is_finance_access(p_tenant_id) THEN
        RAISE EXCEPTION 'Akses ditolak: ringkasan kas perusahaan hanya untuk Owner atau Bendahara.';
    END IF;

    SELECT
        COALESCE(SUM(
            CASE
                WHEN kind = 'SETORAN_TOKO' THEN COALESCE(amount, 0)
                WHEN kind = 'DARI_CADANGAN' THEN COALESCE(amount, 0)
                WHEN kind = 'PELUNASAN_PIUTANG' THEN COALESCE(amount, 0)
                WHEN kind = 'BEBAN_PERUSAHAAN' THEN -COALESCE(amount, 0)
                WHEN kind = 'KE_CADANGAN' THEN -COALESCE(amount, 0)
                WHEN kind = 'PIUTANG_KARYAWAN' THEN -COALESCE(amount, 0)
                ELSE 0
            END
        ), 0),
        COALESCE(SUM(
            CASE
                WHEN kind = 'KE_CADANGAN' THEN COALESCE(amount, 0)
                WHEN kind = 'DARI_CADANGAN' THEN -COALESCE(amount, 0)
                ELSE 0
            END
        ), 0),
        COALESCE(SUM(
            CASE
                WHEN kind = 'PIUTANG_KARYAWAN' THEN COALESCE(amount, 0)
                WHEN kind = 'PELUNASAN_PIUTANG' THEN -COALESCE(amount, 0)
                ELSE 0
            END
        ), 0),
        COUNT(*)
    INTO v_main_cash, v_reserve_cash, v_emp_receivable, v_total_rows
    FROM public.nf_office_cashbook
    WHERE tenant_id = p_tenant_id
      AND COALESCE(data->>'status', 'active') <> 'voided'
      AND (p_branch_id IS NULL OR p_branch_id = '' OR p_branch_id = 'ALL' OR branch_id = p_branch_id);

    RETURN jsonb_build_object(
        'main_cash', ROUND(v_main_cash),
        'reserve_cash', ROUND(v_reserve_cash),
        'employee_receivable', ROUND(GREATEST(0, v_emp_receivable)),
        'total_active_rows', v_total_rows,
        'branch_filter', COALESCE(NULLIF(p_branch_id, ''), 'ALL')
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_pos_settle_member_tx(
    p_member_phone text,
    p_member_name text,
    p_tx_id text,
    p_tx_total numeric,
    p_points_redeemed integer DEFAULT 0,
    p_voucher_id text DEFAULT ''::text,
    p_points_earned integer DEFAULT 0,
    p_cashier text DEFAULT 'Kasir'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_phone text := public.nf_norm_phone(p_member_phone);
    v_m record;
    v_v record;
    v_before integer := 0;
    v_cur integer := 0;
    v_redeem integer := GREATEST(0, COALESCE(p_points_redeemed, 0));
    v_earn integer := GREATEST(0, COALESCE(p_points_earned, 0));
    v_new_spend numeric;
    v_new_visits integer;
    v_new_tier text;
    v_code text;
BEGIN
    IF NOT public.nf_is_active_staff_t6(p_tenant_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: Hanya kasir/staf aktif yang dapat memproses poin transaksi.';
    END IF;
    IF length(v_phone) < 10 THEN
        RETURN jsonb_build_object('skipped', true);
    END IF;

    v_code := 'MEM-' || v_phone;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        INSERT INTO public.nf_members (
            id, tenant_id, phone, name, member_code, points, visits, total_spend, tier, is_active, data, updated_at
        ) VALUES (
            v_phone, p_tenant_id, v_phone, COALESCE(NULLIF(trim(p_member_name), ''), 'Pelanggan'), v_code,
            0, 0, 0, 'Fresh', true,
            jsonb_build_object('id', v_phone, 'phone', v_phone, 'name', COALESCE(NULLIF(trim(p_member_name), ''), 'Pelanggan'), 'memberCode', v_code, 'points', 0, 'visits', 0, 'totalSpend', 0, 'joined', now()::text),
            now()
        )
        RETURNING * INTO v_m;
    END IF;

    v_before := COALESCE(v_m.points, 0);
    v_cur := v_before;

    IF v_redeem > 0 THEN
        IF v_cur < v_redeem THEN
            RAISE EXCEPTION 'INSUFFICIENT_POINTS: Saldo poin member (% poin) tidak cukup untuk dipotong % poin.', v_cur, v_redeem;
        END IF;
        INSERT INTO public.nf_point_ledger (
            id, tenant_id, branch_id, member_id, member_phone, delta_points, balance_before, balance_after,
            entry_type, ref_id, note, actor
        ) VALUES (
            'PTS-R-' || upper(encode(extensions.gen_random_bytes(5), 'hex')),
            p_tenant_id, p_branch_id, v_m.id, v_phone, -v_redeem, v_cur, v_cur - v_redeem,
            'redeem_pos', p_tx_id, 'Potong poin transaksi ' || p_tx_id, COALESCE(p_cashier, 'Kasir')
        );
        v_cur := v_cur - v_redeem;
    END IF;

    IF trim(COALESCE(p_voucher_id, '')) <> '' THEN
        SELECT * INTO v_v
        FROM public.nf_member_vouchers
        WHERE tenant_id = p_tenant_id
          AND (id = trim(p_voucher_id) OR upper(trim(voucher_code)) = upper(trim(p_voucher_id)))
        LIMIT 1
        FOR UPDATE;

        IF NOT FOUND OR v_v.status <> 'active' THEN
            RAISE EXCEPTION 'VOUCHER_INVALID: Voucher sudah terpakai atau tidak ditemukan.';
        END IF;

        IF v_v.expires_at IS NOT NULL AND v_v.expires_at < now() THEN
            RAISE EXCEPTION 'VOUCHER_EXPIRED: Voucher sudah melewati masa berlaku.';
        END IF;

        IF (COALESCE(v_v.member_id, '') <> '' AND v_v.member_id <> v_m.id)
           AND (COALESCE(v_v.member_phone, '') <> '' AND public.nf_norm_phone(v_v.member_phone) <> v_phone) THEN
            RAISE EXCEPTION 'VOUCHER_OWNER_MISMATCH: Voucher ini bukan milik member tersebut.';
        END IF;

        IF COALESCE(v_v.min_spend, 0) > 0 AND COALESCE(p_tx_total, 0) < COALESCE(v_v.min_spend, 0) THEN
            RAISE EXCEPTION 'VOUCHER_MIN_SPEND: Total belanja belum memenuhi syarat minimum voucher.';
        END IF;

        UPDATE public.nf_member_vouchers
        SET status = 'used', used_at = now(), used_tx_id = p_tx_id, updated_at = now()
        WHERE id = v_v.id;
    END IF;

    IF v_earn > 0 THEN
        INSERT INTO public.nf_point_ledger (
            id, tenant_id, branch_id, member_id, member_phone, delta_points, balance_before, balance_after,
            entry_type, ref_id, note, actor
        ) VALUES (
            'PTS-E-' || upper(encode(extensions.gen_random_bytes(5), 'hex')),
            p_tenant_id, p_branch_id, v_m.id, v_phone, v_earn, v_cur, v_cur + v_earn,
            'earn', p_tx_id, 'Poin belanja nota ' || p_tx_id, COALESCE(p_cashier, 'Kasir')
        );
        v_cur := v_cur + v_earn;
    END IF;

    v_new_visits := COALESCE(v_m.visits, 0) + 1;
    v_new_spend  := COALESCE(v_m.total_spend, 0) + GREATEST(0, COALESCE(p_tx_total, 0));
    v_new_tier   := public.nf_calc_member_tier(v_new_spend);

    UPDATE public.nf_members
    SET name = COALESCE(NULLIF(trim(p_member_name), ''), name),
        points = v_cur,
        visits = v_new_visits,
        total_spend = v_new_spend,
        tier = v_new_tier,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'name', COALESCE(NULLIF(trim(p_member_name), ''), name),
            'points', v_cur,
            'visits', v_new_visits,
            'totalSpend', v_new_spend,
            'tier', v_new_tier
        ),
        updated_at = now()
    WHERE id = v_m.id;

    RETURN jsonb_build_object(
        'pointsBefore', v_before,
        'pointsRedeemed', v_redeem,
        'pointsEarned', v_earn,
        'pointsAfter', v_cur,
        'tier', v_new_tier
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_pos_commit_transaction(
    p_tx jsonb,
    p_deductions jsonb DEFAULT '[]'::jsonb,
    p_member jsonb DEFAULT NULL::jsonb,
    p_linked_po_ids text[] DEFAULT ARRAY[]::text[],
    p_linked_online_id text DEFAULT ''::text,
    p_reseller_id text DEFAULT ''::text,
    p_prevent_negative boolean DEFAULT true,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_tx_id text := trim(COALESCE(p_tx->>'id', ''));
    v_tx_data jsonb := COALESCE(p_tx, '{}'::jsonb);
    v_total numeric := COALESCE((v_tx_data->>'total')::numeric, 0);
    v_profit numeric := COALESCE((v_tx_data->>'grossProfit')::numeric, (v_tx_data->>'profit')::numeric, 0);
    v_cashier text := COALESCE(NULLIF(trim(v_tx_data->>'cashier'), ''), 'Kasir');
    v_channel text := COALESCE(NULLIF(trim(v_tx_data->>'salesChannel'), ''), 'Toko');
    v_pm text := COALESCE(NULLIF(trim(v_tx_data->>'paymentMethod'), ''), 'Tunai');
    v_cname text := COALESCE(NULLIF(trim(v_tx_data->>'customerName'), ''), 'Pelanggan');
    v_cphone text := public.nf_norm_phone(v_tx_data->>'customerPhone');
    v_status text := COALESCE(NULLIF(trim(v_tx_data->>'status'), ''), 'success');
    v_tx_date timestamptz := COALESCE(public.nf_safe_timestamptz(v_tx_data->>'date'), now());
    v_branch text := COALESCE(NULLIF(trim(v_tx_data->>'branchId'), ''), NULLIF(trim(p_branch_id), ''), 'cabang-1');
    v_pt_res jsonb := NULL;
    v_stock_results jsonb := '[]'::jsonb;
    v_po_id text;
    v_po_count int := COALESCE(array_length(p_linked_po_ids, 1), 0);
    v_ded_arr jsonb := '[]'::jsonb;
    v_d jsonb;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat menyimpan transaksi POS.';
    END IF;
    IF v_tx_id = '' THEN
        RAISE EXCEPTION 'INVALID_TX: ID transaksi wajib diisi.';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtext(p_tenant_id || ':tx:' || v_tx_id));

    IF EXISTS (SELECT 1 FROM public.nf_transactions WHERE tenant_id = p_tenant_id AND id = v_tx_id) THEN
        RETURN jsonb_build_object('ok', true, 'idempotent', true, 'txId', v_tx_id);
    END IF;

    IF jsonb_typeof(p_deductions) = 'array' AND jsonb_array_length(p_deductions) > 0 THEN
        FOR v_d IN SELECT * FROM jsonb_array_elements(p_deductions) LOOP
            v_ded_arr := v_ded_arr || jsonb_build_array(jsonb_build_object(
                'product_id', COALESCE(v_d->>'product_id', v_d->>'productId'),
                'delta_qty', COALESCE((v_d->>'delta_qty')::numeric, (v_d->>'deltaQty')::numeric, 0),
                'reason', COALESCE(v_d->>'reason', 'Penjualan Kasir (' || v_tx_id || ')')
            ));
        END LOOP;

        v_stock_results := public.nf_batch_adjust_stock_atomic(
            p_items := v_ded_arr,
            p_reason := 'Penjualan Kasir (' || v_tx_id || ')',
            p_ref_id := v_tx_id,
            p_actor := v_cashier,
            p_prevent_negative := COALESCE(p_prevent_negative, true),
            p_tenant_id := p_tenant_id,
            p_branch_id := v_branch
        );
    END IF;

    IF p_member IS NOT NULL AND jsonb_typeof(p_member) = 'object'
       AND length(public.nf_norm_phone(p_member->>'memberPhone')) >= 10 THEN
        v_pt_res := public.nf_pos_settle_member_tx(
            p_member_phone := p_member->>'memberPhone',
            p_member_name := COALESCE(p_member->>'memberName', v_cname),
            p_tx_id := v_tx_id,
            p_tx_total := v_total,
            p_points_redeemed := COALESCE((p_member->>'pointsRedeemed')::int, 0),
            p_voucher_id := COALESCE(p_member->>'voucherId', ''),
            p_points_earned := COALESCE((p_member->>'pointsEarned')::int, 0),
            p_cashier := v_cashier,
            p_tenant_id := p_tenant_id,
            p_branch_id := v_branch
        );
        IF v_pt_res IS NOT NULL AND v_pt_res ? 'pointsAfter' THEN
            v_tx_data := v_tx_data || jsonb_build_object(
                'pointsBefore', COALESCE((v_pt_res->>'pointsBefore')::int, 0),
                'pointsAfter', COALESCE((v_pt_res->>'pointsAfter')::int, 0)
            );
        END IF;
    END IF;

    IF trim(COALESCE(p_reseller_id, '')) <> '' THEN
        UPDATE public.nf_resellers
        SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'totalOrders', COALESCE((data->>'totalOrders')::numeric, 0) + 1,
                'totalSpend', COALESCE((data->>'totalSpend')::numeric, 0) + GREATEST(0, v_total)
            ),
            updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = trim(p_reseller_id);
    END IF;

    INSERT INTO public.nf_transactions (
        tenant_id, branch_id, id, tx_date, cashier, channel, payment_method,
        customer_name, customer_phone, total, profit, status, data, updated_at
    ) VALUES (
        p_tenant_id, v_branch, v_tx_id, v_tx_date, v_cashier, v_channel, v_pm,
        v_cname, NULLIF(v_cphone, ''), v_total, v_profit, v_status, v_tx_data, now()
    );

    IF v_po_count > 0 THEN
        FOREACH v_po_id IN ARRAY p_linked_po_ids LOOP
            IF trim(COALESCE(v_po_id, '')) <> '' THEN
                UPDATE public.nf_parcel_orders
                SET order_status = 'Selesai',
                    payment_status = 'Lunas',
                    data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                        'orderStatus', 'Selesai',
                        'paymentStatus', 'Lunas',
                        'linkedTxId', v_tx_id
                    ),
                    updated_at = now()
                WHERE tenant_id = p_tenant_id AND id = trim(v_po_id);

                UPDATE public.nf_online_orders
                SET order_status = 'Selesai',
                    linked_tx_id = v_tx_id,
                    final_total = CASE WHEN v_po_count = 1 THEN GREATEST(final_total, v_total) ELSE final_total END,
                    data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                        'orderStatus', 'Selesai',
                        'paymentStatus', 'Lunas',
                        'linkedTxId', v_tx_id
                    ),
                    updated_at = now()
                WHERE tenant_id = p_tenant_id AND id = trim(v_po_id);
            END IF;
        END LOOP;
    END IF;

    IF trim(COALESCE(p_linked_online_id, '')) <> '' THEN
        UPDATE public.nf_online_orders
        SET order_status = 'Selesai',
            linked_tx_id = v_tx_id,
            final_total = v_total,
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'orderStatus', 'Selesai',
                'linkedTxId', v_tx_id,
                'finalTotal', v_total
            ),
            updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = trim(p_linked_online_id);
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'idempotent', false,
        'txId', v_tx_id,
        'points', v_pt_res,
        'stockResults', v_stock_results
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_submit_online_order(
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb,
    p_delivery_mode text DEFAULT 'Kirim ke Rumah'::text,
    p_address text DEFAULT ''::text,
    p_payment_method text DEFAULT 'QRIS'::text,
    p_voucher_code text DEFAULT ''::text,
    p_voucher_title text DEFAULT ''::text,
    p_estimated_total numeric DEFAULT 0,
    p_branch_id text DEFAULT 'cabang-1'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_name text := left(trim(COALESCE(p_customer_name, '')), 100);
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_id text;
    v_code text;
    v_token text;
    v_member_id text := NULL;
    v_member_name text := NULL;
    v_item jsonb;
    v_prod public.nf_inventory%ROWTYPE;
    v_clean_items jsonb := '[]'::jsonb;
    v_qty numeric;
    v_unit text;
    v_divisor numeric;
    v_uprice numeric;
    v_bqty numeric;
    v_bprice numeric;
    v_bcount numeric;
    v_rem numeric;
    v_raw_amt numeric;
    v_line_sub numeric;
    v_gross numeric := 0;
    v_vch_code text := upper(trim(COALESCE(p_voucher_code, '')));
    v_vch_title text := trim(COALESCE(p_voucher_title, ''));
    v_vch_id text := '';
    v_vch_disc numeric := 0;
    v_vch public.nf_member_vouchers%ROWTYPE;
    v_est numeric := 0;
    v_payload jsonb;
BEGIN
    IF length(v_name) < 2 THEN
        RAISE EXCEPTION 'INVALID_NAME: Nama pemesan wajib diisi.';
    END IF;
    IF length(v_phone) < 10 THEN
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp aktif wajib diisi (minimal 10 digit).';
    END IF;
    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'EMPTY_ITEMS: Keranjang belanja tidak boleh kosong.';
    END IF;
    IF jsonb_array_length(p_items) > 100 THEN
        RAISE EXCEPTION 'TOO_MANY_ITEMS: Maksimal 100 item dalam satu order.';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        SELECT * INTO v_prod
        FROM public.nf_inventory inv
        WHERE inv.tenant_id = p_tenant_id
          AND inv.id = trim(COALESCE(v_item->>'id', ''))
          AND COALESCE(inv.active, true) = true
        LIMIT 1;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'PRODUCT_UNAVAILABLE: Produk "%" tidak tersedia atau non-aktif.', COALESCE(v_item->>'name', v_item->>'id', 'Produk');
        END IF;

        v_qty := ROUND(COALESCE((v_item->>'qty')::numeric, 0));
        IF v_qty <= 0 OR v_qty > 500000 THEN
            RAISE EXCEPTION 'INVALID_QTY: Jumlah untuk % tidak valid.', v_prod.name;
        END IF;

        v_unit := COALESCE(NULLIF(trim(v_prod.unit), ''), 'Gram');
        v_divisor := CASE WHEN v_unit IN ('Gram', 'ml') THEN 1000.0 ELSE 1.0 END;
        v_uprice := GREATEST(0, COALESCE(v_prod.price, 0));
        v_bqty := COALESCE((v_prod.data->>'bundleQty')::numeric, 0);
        v_bprice := COALESCE((v_prod.data->>'bundlePrice')::numeric, 0);

        IF v_bqty >= 2 AND v_bprice > 0 AND v_qty >= v_bqty THEN
            v_bcount := FLOOR(v_qty / v_bqty);
            v_rem := GREATEST(0, v_qty - (v_bcount * v_bqty));
            v_raw_amt := (v_bcount * v_bprice) + ((v_rem / v_divisor) * v_uprice);
        ELSE
            v_raw_amt := (v_qty / v_divisor) * v_uprice;
        END IF;

        IF v_raw_amt <= 0 THEN
            v_line_sub := 0;
        ELSE
            v_line_sub := ROUND(v_raw_amt / 1000.0) * 1000;
            IF v_line_sub = 0 THEN v_line_sub := 1000; END IF;
        END IF;

        v_gross := v_gross + v_line_sub;
        v_clean_items := v_clean_items || jsonb_build_array(jsonb_build_object(
            'id', v_prod.id,
            'name', v_prod.name,
            'price', v_uprice,
            'unit', v_unit,
            'qty', v_qty,
            'requestedQty', v_qty,
            'subtotal', v_line_sub,
            'weightPref', left(COALESCE(v_item->>'weightPref', 'Boleh lebih sedikit'), 60),
            'itemNote', left(COALESCE(v_item->>'itemNote', ''), 160)
        ));
    END LOOP;

    SELECT id, name INTO v_member_id, v_member_name
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1;

    IF v_vch_code <> '' THEN
        SELECT * INTO v_vch
        FROM public.nf_member_vouchers mv
        WHERE mv.tenant_id = p_tenant_id
          AND upper(trim(mv.voucher_code)) = v_vch_code
          AND (mv.member_id = v_member_id OR public.nf_norm_phone(mv.member_phone) = v_phone)
        LIMIT 1
        FOR UPDATE;

        IF FOUND AND v_vch.status = 'active'
           AND (v_vch.expires_at IS NULL OR v_vch.expires_at >= now())
           AND v_gross >= COALESCE(v_vch.min_spend, 0)
           AND NOT EXISTS (
               SELECT 1 FROM public.nf_online_orders o
               WHERE o.tenant_id = p_tenant_id
                 AND upper(trim(COALESCE(o.voucher_code, ''))) = v_vch_code
                 AND o.order_status NOT IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)')
           ) THEN
            v_vch_id := v_vch.id;
            v_vch_title := COALESCE(NULLIF(v_vch.title, ''), v_vch_title);
            IF v_vch.reward_type = 'voucher_rp' THEN
                v_vch_disc := LEAST(v_gross, GREATEST(0, COALESCE(v_vch.discount_rp, 0)));
            END IF;
        ELSE
            v_vch_code := '';
            v_vch_title := '';
            v_vch_disc := 0;
        END IF;
    END IF;

    v_est := GREATEST(0, v_gross - v_vch_disc);
    v_code := 'ORD-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDD') || '-' || upper(encode(extensions.gen_random_bytes(3), 'hex'));
    v_id := v_code;
    v_token := upper(encode(extensions.gen_random_bytes(8), 'hex'));

    v_payload := jsonb_build_object(
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'branchId', COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        'customerName', v_name,
        'customerPhone', v_phone,
        'memberId', v_member_id,
        'memberName', v_member_name,
        'deliveryMode', COALESCE(NULLIF(trim(p_delivery_mode), ''), 'Kirim ke Rumah'),
        'address', left(trim(COALESCE(p_address, '')), 300),
        'paymentMethod', COALESCE(NULLIF(trim(p_payment_method), ''), 'QRIS'),
        'voucherId', v_vch_id,
        'voucherCode', v_vch_code,
        'voucherTitle', v_vch_title,
        'voucherDiscountRp', v_vch_disc,
        'estimatedTotal', v_est,
        'finalTotal', v_est,
        'orderStatus', 'Menunggu Timbang',
        'items', v_clean_items,
        'createdAt', now()
    );

    INSERT INTO public.nf_online_orders (
        id, tenant_id, branch_id, order_code, receipt_token,
        customer_name, customer_phone, delivery_mode, address, payment_method,
        voucher_code, voucher_title, member_id, estimated_total, final_total,
        order_status, items, data
    ) VALUES (
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        v_code, v_token, v_name, v_phone,
        COALESCE(NULLIF(trim(p_delivery_mode), ''), 'Kirim ke Rumah'),
        left(trim(COALESCE(p_address, '')), 300),
        COALESCE(NULLIF(trim(p_payment_method), ''), 'QRIS'),
        v_vch_code, v_vch_title,
        v_member_id, v_est, v_est, 'Menunggu Timbang', v_clean_items, v_payload
    );

    RETURN jsonb_build_object(
        'ok', true,
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'estimatedTotal', v_est,
        'voucherCode', v_vch_code,
        'voucherDiscountRp', v_vch_disc,
        'isMember', (v_member_id IS NOT NULL)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_courier_update_delivery(
    p_order_id text,
    p_new_status text,
    p_courier_name text DEFAULT 'Kurir NutriFresh'::text,
    p_proof_url text DEFAULT ''::text,
    p_note text DEFAULT ''::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_dest_index integer DEFAULT '-1'::integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_ord RECORD;
    v_po RECORD;
    v_cname text := COALESCE(NULLIF(trim(p_courier_name), ''), 'Kurir NutriFresh');
    v_proof text := trim(COALESCE(p_proof_url, ''));
    v_data jsonb;
    v_dests jsonb;
    v_new_dests jsonb := '[]'::jsonb;
    v_d jsonb;
    v_i int;
    v_all_delivered boolean := true;
    v_delivered_cnt int := 0;
    v_total_dests int := 0;
    v_final_status text := trim(COALESCE(p_new_status, ''));
    v_chat jsonb;
    v_chat_msg text := '';
    v_po_items jsonb;
    v_new_po_items jsonb := '[]'::jsonb;
    v_pit jsonb;
    v_pdests jsonb;
    v_new_pdests jsonb;
    v_pd jsonb;
    v_pi int;
    v_pj int;
    v_target_item_idx int := -1;
    v_target_dest_idx int := -1;
    v_target_addr text := '';
BEGIN
    IF NOT public.nf_po_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: Hanya kurir/staf aktif yang diizinkan.';
    END IF;

    IF NOT public.nf_is_safe_media_url(v_proof) THEN
        RAISE EXCEPTION 'INVALID_MEDIA_URL: URL bukti pengiriman tidak valid.';
    END IF;

    IF v_final_status <> '' AND v_final_status NOT IN ('Siap Diambil Kurir', 'Diantar Kurir', 'Terkirim • Lunas', 'Terkirim • Tunggu Setor COD') THEN
        RAISE EXCEPTION 'INVALID_STATUS: Status pengantaran "%" tidak diizinkan.', v_final_status;
    END IF;

    SELECT * INTO v_ord
    FROM public.nf_online_orders
    WHERE tenant_id = p_tenant_id AND (id = p_order_id OR order_code = p_order_id)
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Pesanan tidak ditemukan.';
    END IF;

    IF v_ord.order_status IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)') THEN
        RAISE EXCEPTION 'ORDER_LOCKED: Pesanan sudah berstatus %.', v_ord.order_status;
    END IF;

    v_data := COALESCE(v_ord.data, '{}'::jsonb);
    v_dests := CASE WHEN jsonb_typeof(v_data->'destinations') = 'array' THEN v_data->'destinations' ELSE '[]'::jsonb END;
    v_total_dests := jsonb_array_length(v_dests);

    IF p_dest_index >= 0 AND v_total_dests > 0 AND p_dest_index < v_total_dests THEN
        FOR v_i IN 0 .. v_total_dests - 1 LOOP
            v_d := v_dests -> v_i;
            IF v_i = p_dest_index THEN
                v_target_item_idx := COALESCE((v_d->>'itemIdx')::int, -1);
                v_target_dest_idx := COALESCE((v_d->>'destIdx')::int, -1);
                v_target_addr := COALESCE(v_d->>'address', '');
                v_d := v_d || jsonb_build_object(
                    'delivered', true,
                    'deliveredAt', now(),
                    'deliveredBy', v_cname,
                    'deliveryProofUrl', CASE WHEN v_proof <> '' THEN v_proof ELSE COALESCE(v_d->>'deliveryProofUrl', '') END
                );
            END IF;
            IF COALESCE((v_d->>'delivered')::boolean, false) THEN
                v_delivered_cnt := v_delivered_cnt + 1;
            ELSE
                v_all_delivered := false;
            END IF;
            v_new_dests := v_new_dests || jsonb_build_array(v_d);
        END LOOP;
        v_data := jsonb_set(v_data, '{destinations}', v_new_dests, true);
        IF v_all_delivered THEN
            v_final_status := CASE
                WHEN lower(COALESCE(v_ord.payment_method, '')) ~ '(cash|tunai|cod)'
                     AND COALESCE(v_data->>'paymentStatus', '') <> 'Lunas'
                THEN 'Terkirim • Tunggu Setor COD'
                ELSE 'Terkirim • Lunas'
            END;
            v_chat_msg := '📦 Semua titik alamat (' || v_total_dests::text || '/' || v_total_dests::text || ') telah selesai diantar oleh ' || v_cname || '.';
        ELSE
            v_final_status := 'Diantar Kurir';
            v_chat_msg := '✅ Titik alamat terkirim (' || v_delivered_cnt::text || '/' || v_total_dests::text || '): ' || v_target_addr || ' oleh ' || v_cname || '.';
        END IF;
    ELSIF v_final_status LIKE 'Terkirim%' AND v_total_dests > 0 THEN
        FOR v_i IN 0 .. v_total_dests - 1 LOOP
            v_d := v_dests -> v_i;
            IF NOT COALESCE((v_d->>'delivered')::boolean, false) THEN
                v_d := v_d || jsonb_build_object(
                    'delivered', true,
                    'deliveredAt', now(),
                    'deliveredBy', v_cname,
                    'deliveryProofUrl', CASE WHEN v_proof <> '' THEN v_proof ELSE COALESCE(v_d->>'deliveryProofUrl', '') END
                );
            END IF;
            v_new_dests := v_new_dests || jsonb_build_array(v_d);
        END LOOP;
        v_data := jsonb_set(v_data, '{destinations}', v_new_dests, true);
        v_all_delivered := true;
    END IF;

    v_data := v_data || jsonb_build_object(
        'orderStatus', v_final_status,
        'courierName', v_cname
    );
    IF v_proof <> '' THEN
        v_data := jsonb_set(v_data, '{deliveryProofUrl}', to_jsonb(v_proof), true);
    END IF;

    v_chat := COALESCE(v_ord.order_chat, v_data->'orderChat', '[]'::jsonb);
    IF jsonb_typeof(v_chat) <> 'array' THEN v_chat := '[]'::jsonb; END IF;
    IF v_chat_msg <> '' THEN
        v_chat := v_chat || jsonb_build_array(jsonb_build_object(
            'id', 'MSG-' || floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint::text,
            'sender', 'courier',
            'name', v_cname,
            'text', v_chat_msg,
            'imageUrl', v_proof,
            'at', now()
        ));
        v_data := jsonb_set(v_data, '{orderChat}', v_chat, true);
    END IF;

    UPDATE public.nf_online_orders
    SET order_status = v_final_status,
        courier_name = v_cname,
        delivery_proof_url = CASE WHEN v_proof <> '' THEN v_proof ELSE delivery_proof_url END,
        order_chat = v_chat,
        data = v_data,
        updated_at = now()
    WHERE id = v_ord.id;

    SELECT * INTO v_po FROM public.nf_parcel_orders WHERE tenant_id = p_tenant_id AND id = v_ord.id LIMIT 1 FOR UPDATE;
    IF FOUND THEN
        v_po_items := COALESCE(v_po.items, v_po.data->'items', '[]'::jsonb);
        IF jsonb_typeof(v_po_items) = 'array' AND jsonb_array_length(v_po_items) > 0 THEN
            FOR v_pi IN 0 .. jsonb_array_length(v_po_items) - 1 LOOP
                v_pit := v_po_items -> v_pi;
                IF v_pit ? 'destinations' AND jsonb_typeof(v_pit->'destinations') = 'array' THEN
                    v_pdests := v_pit->'destinations';
                    v_new_pdests := '[]'::jsonb;
                    FOR v_pj IN 0 .. jsonb_array_length(v_pdests) - 1 LOOP
                        v_pd := v_pdests -> v_pj;
                        IF (p_dest_index >= 0 AND v_pi = v_target_item_idx AND v_pj = v_target_dest_idx)
                           OR (p_dest_index < 0 AND v_final_status LIKE 'Terkirim%') THEN
                            v_pd := v_pd || jsonb_build_object(
                                'delivered', true,
                                'deliveredAt', now(),
                                'deliveredBy', v_cname,
                                'deliveryProofUrl', CASE WHEN v_proof <> '' THEN v_proof ELSE COALESCE(v_pd->>'deliveryProofUrl', '') END
                            );
                        END IF;
                        v_new_pdests := v_new_pdests || jsonb_build_array(v_pd);
                    END LOOP;
                    v_pit := jsonb_set(v_pit, '{destinations}', v_new_pdests, true);
                END IF;
                v_new_po_items := v_new_po_items || jsonb_build_array(v_pit);
            END LOOP;
        ELSE
            v_new_po_items := v_po_items;
        END IF;

        UPDATE public.nf_parcel_orders
        SET order_status = CASE
                WHEN v_final_status = 'Diantar Kurir' THEN 'Diantar Kurir'
                WHEN v_final_status LIKE 'Terkirim%' THEN v_final_status
                ELSE order_status
            END,
            items = v_new_po_items,
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'orderStatus', CASE WHEN v_final_status = 'Diantar Kurir' THEN 'Diantar Kurir' WHEN v_final_status LIKE 'Terkirim%' THEN v_final_status ELSE order_status END,
                'courierName', v_cname,
                'items', v_new_po_items
            ),
            updated_at = now()
        WHERE id = v_po.id;
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'orderId', v_ord.id,
        'orderStatus', v_final_status,
        'allDelivered', v_all_delivered,
        'destinations', CASE WHEN jsonb_array_length(v_new_dests) > 0 THEN v_new_dests ELSE v_dests END
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_customer_approve_order(
    p_order_id text,
    p_token text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_row public.nf_online_orders%ROWTYPE;
    v_next_status text;
    v_chat jsonb;
    v_msg jsonb;
    v_new_data jsonb;
    v_is_cod boolean;
    v_is_paid boolean;
BEGIN
    SELECT * INTO v_row
    FROM public.nf_online_orders
    WHERE tenant_id = p_tenant_id
      AND id = trim(coalesce(p_order_id, ''))
      AND upper(trim(coalesce(receipt_token, data ->> 'receiptToken', ''))) = upper(trim(coalesce(p_token, '')))
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pesanan tidak ditemukan atau token keamanan tidak valid.';
    END IF;

    IF v_row.order_status IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)') THEN
        RAISE EXCEPTION 'Pesanan sudah berstatus %.', v_row.order_status;
    END IF;

    IF v_row.order_status NOT IN ('Menunggu Pembayaran', 'Menunggu Konfirmasi', 'Menunggu Persetujuan', 'Siap Konfirmasi') THEN
        RAISE EXCEPTION 'INVALID_STAGE: Pesanan berstatus "%" belum dapat disetujui.', v_row.order_status;
    END IF;

    v_is_cod := lower(coalesce(v_row.payment_method, v_row.data->>'paymentMethod', '')) ~ '(cash|tunai|cod)';
    v_is_paid := (coalesce(v_row.data->>'paymentStatus', '') = 'Lunas');
    IF NOT v_is_cod AND NOT v_is_paid THEN
        RAISE EXCEPTION 'PAYMENT_REQUIRED: Unggah bukti bayar QRIS/Transfer sebelum persetujuan pesanan.';
    END IF;

    v_next_status := CASE
        WHEN lower(coalesce(v_row.delivery_mode, '')) LIKE '%ambil%' THEN 'Disetujui — Siap Diambil'
        ELSE 'Disetujui — Siap Kirim'
    END;

    v_chat := coalesce(v_row.order_chat, v_row.data -> 'orderChat', '[]'::jsonb);
    IF jsonb_typeof(v_chat) <> 'array' THEN v_chat := '[]'::jsonb; END IF;

    v_msg := jsonb_build_object(
        'id', 'MSG-' || floor(extract(epoch from clock_timestamp()) * 1000)::text,
        'sender', 'customer',
        'name', coalesce(v_row.customer_name, 'Pelanggan'),
        'text', '✅ Saya setuju dengan hasil timbangan & total final. Silakan diproses!',
        'at', now()
    );
    v_chat := v_chat || jsonb_build_array(v_msg);

    v_new_data := coalesce(v_row.data, '{}'::jsonb) || jsonb_build_object(
        'orderStatus', v_next_status,
        'customerApprovedAt', now(),
        'orderChat', v_chat
    );

    UPDATE public.nf_online_orders
    SET order_status = v_next_status,
        customer_approved_at = now(),
        order_chat = v_chat,
        status_updated_at = now(),
        data = v_new_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_row.id;

    RETURN jsonb_build_object('ok', true, 'id', v_row.id, 'orderStatus', v_next_status);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_commit_transaction(jsonb, jsonb, jsonb, text[], text, text, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_commit_transaction(jsonb, jsonb, jsonb, text[], text, text, boolean, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_settle_member_tx(text, text, text, numeric, integer, text, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_settle_member_tx(text, text, text, numeric, integer, text, integer, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_clock_in_server(text, text, text, text, double precision, double precision, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_clock_in_server(text, text, text, text, double precision, double precision, text, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_clock_out_server(text, double precision, double precision, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_clock_out_server(text, double precision, double precision, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_verify_owner_pin(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_verify_owner_pin(text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_verify_employee_pin(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_verify_employee_pin(text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_courier_update_delivery(text, text, text, text, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_courier_update_delivery(text, text, text, text, text, text, integer) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_member_reset_pin_via_email_otp(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_member_reset_pin_via_email_otp(text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_member_login_pin(text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_member_login_pin(text, text, text, boolean) TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.nf_guard_employee_role_trg() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.nf_guard_hr_request_update_trg() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.nf_guard_staff_roles_trg() FROM PUBLIC, anon, authenticated;
