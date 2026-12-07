-- =========================================================================
-- NutriFresh v157 — Comprehensive Security, RLS, RPC & Atomicity Hardening
-- =========================================================================
-- Menutup temuan keamanan, RLS terlalu permisif, kebocoran PII/token RPC,
-- manipulasi harga order online/parsel, serta menyediakan checkout POS atomik
-- yang idempoten dan pembersihan index duplikat.
-- =========================================================================

-- -------------------------------------------------------------------------
-- 1. Tabel Sesi Member Opak (menggantikan penyimpanan PIN ter-Base64 di klien)
-- -------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.nf_member_sessions (
    id text PRIMARY KEY,
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    member_id text NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_nf_member_sessions_member
    ON public.nf_member_sessions (tenant_id, member_id);

CREATE INDEX IF NOT EXISTS idx_nf_member_sessions_exp
    ON public.nf_member_sessions (expires_at);

ALTER TABLE public.nf_member_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nf_member_sessions FROM PUBLIC, anon, authenticated;

-- Challenge OTP Reset PIN agar email utuh member tidak pernah dibocorkan ke anon
CREATE TABLE IF NOT EXISTS public.nf_recovery_challenges (
    id text PRIMARY KEY,
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    member_id text NOT NULL,
    email text NOT NULL,
    masked_email text NOT NULL,
    expires_at timestamptz NOT NULL,
    used_at timestamptz NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_nf_recovery_challenges_exp
    ON public.nf_recovery_challenges (expires_at);

ALTER TABLE public.nf_recovery_challenges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nf_recovery_challenges FROM PUBLIC, anon, authenticated;

-- -------------------------------------------------------------------------
-- 2. Drop Index Duplikat (Performance Advisor)
-- -------------------------------------------------------------------------
DROP INDEX IF EXISTS public.idx_nf_mem_email;
DROP INDEX IF EXISTS public.idx_nf_mem_phone;

-- Tambah index parsial bermanfaat untuk antrian order aktif & voucher aktif
CREATE INDEX IF NOT EXISTS idx_nf_online_orders_active_branch
    ON public.nf_online_orders (tenant_id, branch_id, created_at DESC)
    WHERE order_status NOT IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)');

CREATE INDEX IF NOT EXISTS idx_nf_member_vouchers_active
    ON public.nf_member_vouchers (tenant_id, member_id, status)
    WHERE status = 'active';

-- -------------------------------------------------------------------------
-- 3. Fungsi Helper Keamanan dengan search_path Tetap & Terisolasi
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_current_email()
RETURNS text
LANGUAGE sql
STABLE
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT lower(trim(COALESCE(auth.jwt() ->> 'email', '')));
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_current_email()
RETURNS text
LANGUAGE sql
STABLE
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT lower(trim(COALESCE(auth.jwt() ->> 'email', '')));
$$;

CREATE OR REPLACE FUNCTION public.nf_norm_phone(p_raw text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    d text;
BEGIN
    d := regexp_replace(COALESCE(p_raw, ''), '\D', '', 'g');
    IF d = '' THEN RETURN ''; END IF;
    IF left(d, 1) = '0' THEN
        d := '62' || substr(d, 2);
    ELSIF left(d, 1) = '8' THEN
        d := '62' || d;
    END IF;
    RETURN d;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_calc_member_tier(p_spend numeric)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
BEGIN
    IF COALESCE(p_spend, 0) >= 5000000 THEN RETURN 'Gold'; END IF;
    IF COALESCE(p_spend, 0) >= 1000000 THEN RETURN 'Silver'; END IF;
    RETURN 'Fresh';
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_safe_numeric(val text, fallback numeric DEFAULT 0)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
BEGIN
    IF val IS NULL OR trim(val) = '' THEN RETURN fallback; END IF;
    RETURN val::numeric;
EXCEPTION WHEN OTHERS THEN
    RETURN fallback;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_safe_timestamptz(val text)
RETURNS timestamp with time zone
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
BEGIN
    IF val IS NULL OR trim(val) = '' THEN RETURN NULL; END IF;
    RETURN val::timestamptz;
EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_server_now()
RETURNS timestamp with time zone
LANGUAGE sql
STABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
    SELECT NOW();
$$;

CREATE OR REPLACE FUNCTION public.nf_is_safe_media_url(p_url text)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_u text := trim(COALESCE(p_url, ''));
BEGIN
    IF v_u = '' THEN RETURN true; END IF;
    IF v_u ~ E'[\r\n<>''"`]' THEN RETURN false; END IF;
    IF v_u ~* '^https?://[a-z0-9]' THEN
        RETURN length(v_u) <= 2048;
    END IF;
    IF v_u ~* '^data:image/(jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=]+$' THEN
        RETURN length(v_u) <= 400000;
    END IF;
    RETURN false;
END;
$$;

CREATE OR REPLACE FUNCTION public.is_nutrifresh_owner()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_owner('nutrifresh');
$$;

CREATE OR REPLACE FUNCTION public.is_nutrifresh_staff()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_staff('nutrifresh');
$$;

CREATE OR REPLACE FUNCTION public.nf_po_is_staff(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.nf_employees
        WHERE tenant_id = p_tenant_id
          AND lower(trim(COALESCE(email, data->>'email', ''))) <> ''
          AND lower(trim(COALESCE(email, data->>'email', ''))) = public.nf_current_email()
          AND COALESCE(status, data->>'status', 'Aktif') <> 'Non-Aktif'
    )
    OR EXISTS (
        SELECT 1 FROM public.nf_staff_roles
        WHERE tenant_id = p_tenant_id
          AND lower(trim(COALESCE(email, data->>'email', ''))) <> ''
          AND lower(trim(COALESCE(email, data->>'email', ''))) = public.nf_current_email()
          AND COALESCE(active, true) = true
    )
    OR public.nf_is_owner(p_tenant_id);
$$;

CREATE OR REPLACE FUNCTION public.nf_is_active_staff_t6(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_owner(p_tenant_id)
        OR public.nf_po_is_staff(p_tenant_id);
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_is_owner(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_owner(p_tenant_id);
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_is_staff(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_active_staff_t6(p_tenant_id);
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_is_hr_admin(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_is_owner(p_tenant_id)
        OR EXISTS (
            SELECT 1
            FROM public.nf_employees e
            WHERE e.tenant_id = p_tenant_id
              AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
              AND COALESCE(e.status, e.data->>'status', 'Aktif') <> 'Non-Aktif'
              AND (
                  lower(COALESCE(e.role, e.data->>'role', '')) ~ '(owner|pemilik|\yhr\y|\ysdm\y|personalia)'
              )
        );
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_caller_employee_id(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS text
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE((
        SELECT e.id
        FROM public.nf_employees e
        WHERE e.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
        LIMIT 1
    ), '');
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_caller_employee_name(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS text
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE((
        SELECT e.name
        FROM public.nf_employees e
        WHERE e.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
        LIMIT 1
    ), '');
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_caller_branch_key(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS text
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE((
        SELECT lower(trim(COALESCE(NULLIF(e.branch, ''), NULLIF(e.data->>'branch', ''), 'cabang 1 - cilacap tengah')))
        FROM public.nf_employees e
        WHERE e.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
        LIMIT 1
    ), 'cabang 1 - cilacap tengah');
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_is_hr_or_owner(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT public.nf_s2_is_hr_admin(p_tenant_id)
        OR EXISTS (
            SELECT 1
            FROM public.nf_employees e
            WHERE e.tenant_id = p_tenant_id
              AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
              AND COALESCE(e.status, e.data->>'status', 'Aktif') <> 'Non-Aktif'
              AND lower(COALESCE(e.role, e.data->>'role', '')) LIKE '%kepala toko%'
        );
$$;

CREATE OR REPLACE FUNCTION public.nf_s2_can_manage_schedule(
    p_tenant_id text,
    p_employee_id text,
    p_employee_name text,
    p_row_branch text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_is_head boolean := false;
    v_caller_branch text;
    v_target_branch text;
BEGIN
    IF public.nf_s2_is_hr_admin(p_tenant_id) THEN
        RETURN true;
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.nf_employees e
        WHERE e.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
          AND COALESCE(e.status, e.data->>'status', 'Aktif') <> 'Non-Aktif'
          AND lower(COALESCE(e.role, e.data->>'role', '')) LIKE '%kepala toko%'
    ) INTO v_is_head;

    IF NOT v_is_head THEN
        RETURN false;
    END IF;

    v_caller_branch := public.nf_s2_caller_branch_key(p_tenant_id);
    SELECT lower(trim(COALESCE(NULLIF(e.branch, ''), NULLIF(e.data->>'branch', ''), NULLIF(p_row_branch, ''), v_caller_branch)))
    INTO v_target_branch
    FROM public.nf_employees e
    WHERE e.tenant_id = p_tenant_id
      AND (
          (COALESCE(p_employee_id, '') <> '' AND e.id = p_employee_id)
          OR (COALESCE(p_employee_name, '') <> '' AND lower(trim(e.name)) = lower(trim(p_employee_name)))
      )
    LIMIT 1;

    IF v_target_branch IS NULL THEN
        v_target_branch := lower(trim(COALESCE(NULLIF(p_row_branch, ''), v_caller_branch)));
    END IF;

    RETURN v_target_branch = v_caller_branch;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_is_caller_terminal_device(p_tenant_id text DEFAULT 'nutrifresh')
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.nf_employees e
        WHERE e.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = public.nf_current_email()
          AND COALESCE(e.status, e.data->>'status', 'Aktif') <> 'Non-Aktif'
          AND (
              COALESCE(e.data->>'isDeviceAccount', 'false') = 'true'
              OR lower(COALESCE(e.name, '')) LIKE '%perangkat kasir%'
              OR lower(COALESCE(e.name, '')) LIKE '%terminal%'
              OR lower(COALESCE(e.email, '')) LIKE 'kasir.%'
          )
    );
$$;

-- Sesi Member Internal Helpers (tidak pernah diekspos via PostgREST langsung)
CREATE OR REPLACE FUNCTION public.nf_issue_member_session(
    p_member_id text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_raw text;
    v_hash text;
    v_sid text;
BEGIN
    DELETE FROM public.nf_member_sessions
    WHERE tenant_id = p_tenant_id
      AND (expires_at < now() OR member_id = p_member_id);

    v_raw := encode(extensions.gen_random_bytes(24), 'hex');
    v_hash := encode(extensions.digest(v_raw, 'sha256'), 'hex');
    v_sid := 'MS-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 14));

    INSERT INTO public.nf_member_sessions (id, tenant_id, member_id, token_hash, expires_at)
    VALUES (v_sid, p_tenant_id, p_member_id, v_hash, now() + interval '30 days');

    RETURN v_raw;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_verify_member_session(
    p_member_id text,
    p_session_token text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_tok text := trim(COALESCE(p_session_token, ''));
    v_hash text;
BEGIN
    IF COALESCE(p_member_id, '') = '' OR length(v_tok) < 16 THEN
        RETURN false;
    END IF;
    v_hash := encode(extensions.digest(v_tok, 'sha256'), 'hex');
    RETURN EXISTS (
        SELECT 1
        FROM public.nf_member_sessions s
        WHERE s.tenant_id = p_tenant_id
          AND s.member_id = p_member_id
          AND s.token_hash = v_hash
          AND s.expires_at > now()
    );
END;
$$;

REVOKE ALL ON FUNCTION public.nf_issue_member_session(text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.nf_verify_member_session(text, text, text) FROM PUBLIC, anon, authenticated;

-- -------------------------------------------------------------------------
-- 4. Perketat RLS Policies (Hapus USING (true) & Isolasi Data HR / Member)
-- -------------------------------------------------------------------------

-- nf_hr_announcements
DROP POLICY IF EXISTS nf_hr_announcements_auth_all ON public.nf_hr_announcements;
DROP POLICY IF EXISTS nf_hr_ann_select ON public.nf_hr_announcements;
DROP POLICY IF EXISTS nf_hr_ann_write ON public.nf_hr_announcements;

CREATE POLICY nf_hr_ann_select ON public.nf_hr_announcements
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_s2_is_staff(tenant_id)));

CREATE POLICY nf_hr_ann_write ON public.nf_hr_announcements
    FOR ALL TO authenticated
    USING ((SELECT public.nf_s2_is_hr_or_owner(tenant_id)))
    WITH CHECK ((SELECT public.nf_s2_is_hr_or_owner(tenant_id)));

-- nf_hr_dzikir
DROP POLICY IF EXISTS nf_hr_dzikir_auth_all ON public.nf_hr_dzikir;
DROP POLICY IF EXISTS nf_hr_dzikir_staff_all ON public.nf_hr_dzikir;

CREATE POLICY nf_hr_dzikir_staff_sel ON public.nf_hr_dzikir
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY nf_hr_dzikir_staff_ins ON public.nf_hr_dzikir
    FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY nf_hr_dzikir_staff_upd ON public.nf_hr_dzikir
    FOR UPDATE TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    )
    WITH CHECK (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY nf_hr_dzikir_owner_del ON public.nf_hr_dzikir
    FOR DELETE TO authenticated
    USING ((SELECT public.nf_is_owner(tenant_id)));

-- nf_hr_leave_quotas (privasi cuti per pegawai + HR/Owner)
DROP POLICY IF EXISTS nf_hr_leave_quotas_auth_all ON public.nf_hr_leave_quotas;
DROP POLICY IF EXISTS nf_hr_quota_select ON public.nf_hr_leave_quotas;
DROP POLICY IF EXISTS nf_hr_quota_write ON public.nf_hr_leave_quotas;

CREATE POLICY nf_hr_quota_select ON public.nf_hr_leave_quotas
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY nf_hr_quota_write ON public.nf_hr_leave_quotas
    FOR ALL TO authenticated
    USING ((SELECT public.nf_s2_is_hr_admin(tenant_id)))
    WITH CHECK ((SELECT public.nf_s2_is_hr_admin(tenant_id)));

-- nf_hr_loans (privasi pinjaman per pegawai + Owner/HR/Bendahara)
DROP POLICY IF EXISTS nf_hr_loans_auth_all ON public.nf_hr_loans;
DROP POLICY IF EXISTS nf_hr_loans_select ON public.nf_hr_loans;
DROP POLICY IF EXISTS nf_hr_loans_write ON public.nf_hr_loans;

CREATE POLICY nf_hr_loans_select ON public.nf_hr_loans
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_admin(tenant_id))
        OR (SELECT public.nf_is_finance_access(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(employee_id, '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(employee_name, ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY nf_hr_loans_write ON public.nf_hr_loans
    FOR ALL TO authenticated
    USING ((SELECT public.nf_s2_is_hr_admin(tenant_id)) OR (SELECT public.nf_is_finance_access(tenant_id)))
    WITH CHECK ((SELECT public.nf_s2_is_hr_admin(tenant_id)) OR (SELECT public.nf_is_finance_access(tenant_id)));

-- nf_hr_schedules (Kepala Toko terisolasi per cabang!)
DROP POLICY IF EXISTS nf_hr_schedules_auth_all ON public.nf_hr_schedules;
DROP POLICY IF EXISTS nf_hr_sched_select ON public.nf_hr_schedules;
DROP POLICY IF EXISTS nf_hr_sched_write ON public.nf_hr_schedules;

CREATE POLICY nf_hr_sched_select ON public.nf_hr_schedules
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_s2_is_staff(tenant_id)));

CREATE POLICY nf_hr_sched_write ON public.nf_hr_schedules
    FOR ALL TO authenticated
    USING ((SELECT public.nf_s2_can_manage_schedule(tenant_id, employee_id, employee_name, COALESCE(data->>'branch', branch_id))))
    WITH CHECK ((SELECT public.nf_s2_can_manage_schedule(tenant_id, employee_id, employee_name, COALESCE(data->>'branch', branch_id))));

-- nf_office_hr_requests (staf hanya lihat/ajukan miliknya sendiri; HR/Kepala Toko/Owner/Bendahara kelola sesuai haknya)
DROP POLICY IF EXISTS off_hr_staff_sel ON public.nf_office_hr_requests;
DROP POLICY IF EXISTS off_hr_staff_ins ON public.nf_office_hr_requests;

CREATE POLICY off_hr_staff_sel ON public.nf_office_hr_requests
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (SELECT public.nf_is_finance_access(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(data->>'employeeId', '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(emp_name, data->>'empName', ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY off_hr_staff_ins ON public.nf_office_hr_requests
    FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.nf_s2_is_hr_or_owner(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND COALESCE(status, 'Menunggu') = 'Menunggu'
            AND (
                NULLIF(trim(COALESCE(data->>'employeeId', '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(emp_name, data->>'empName', ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

-- nf_office_payroll (staf hanya baca slip gajinya sendiri; HR/Owner/Bendahara kelola)
DROP POLICY IF EXISTS off_pay_hr_sel ON public.nf_office_payroll;
DROP POLICY IF EXISTS off_pay_hr_upd ON public.nf_office_payroll;

CREATE POLICY off_pay_hr_sel ON public.nf_office_payroll
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_is_hr_access(tenant_id))
        OR (SELECT public.nf_is_finance_access(tenant_id))
        OR (
            (SELECT public.nf_s2_is_staff(tenant_id))
            AND (
                NULLIF(trim(COALESCE(data->>'employeeId', '')), '') = NULLIF((SELECT public.nf_s2_caller_employee_id(tenant_id)), '')
                OR NULLIF(lower(trim(COALESCE(emp_name, data->>'empName', ''))), '') = NULLIF(lower(trim(COALESCE((SELECT public.nf_s2_caller_employee_name(tenant_id)), ''))), '')
            )
        )
    );

CREATE POLICY off_pay_hr_upd ON public.nf_office_payroll
    FOR UPDATE TO authenticated
    USING ((SELECT public.nf_is_hr_access(tenant_id)) OR (SELECT public.nf_is_finance_access(tenant_id)))
    WITH CHECK ((SELECT public.nf_is_hr_access(tenant_id)) OR (SELECT public.nf_is_finance_access(tenant_id)));

-- nf_members (cabut insert publik bebas & update bebas WITH CHECK (true))
DROP POLICY IF EXISTS mem_public_upsert ON public.nf_members;
DROP POLICY IF EXISTS mem_self_update ON public.nf_members;
DROP POLICY IF EXISTS mem_self_select ON public.nf_members;

CREATE POLICY mem_self_select ON public.nf_members
    FOR SELECT TO authenticated
    USING (
        (lower(COALESCE(email, '')) <> '' AND lower(email) = (SELECT public.nf_current_email()))
    );

-- nf_error_logs (hanya Owner yang baca log error)
DROP POLICY IF EXISTS nf_owner_read_error_logs ON public.nf_error_logs;

-- -------------------------------------------------------------------------
-- 5. Hardening Member RPCs & Penambahan Session Token Opak
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_member_login_pin(
    p_phone text,
    p_pin text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_pin text := trim(COALESCE(p_pin, ''));
    v_m record;
    v_res jsonb;
    v_tok text;
BEGIN
    IF length(v_phone) < 10 THEN
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp tidak valid.';
    END IF;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Nomor WhatsApp belum terdaftar. Silakan pilih tab Daftar Baru.';
    END IF;

    IF v_m.pin_hash IS NULL OR v_m.pin_hash = '' THEN
        RAISE EXCEPTION 'NO_PIN_SET: Nomor WA Anda sudah punya data di kasir, namun belum membuat PIN 6 digit. Silakan pilih tab Daftar Baru memakai nomor ini untuk membuat PIN (poin lama Anda tetap aman!).';
    END IF;

    IF extensions.crypt(v_pin, v_m.pin_hash) <> v_m.pin_hash THEN
        RAISE EXCEPTION 'WRONG_PIN: PIN 6 digit salah. Coba lagi atau klik Lupa PIN.';
    END IF;

    v_res := public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_m.id, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_member_register_pin(
    p_phone text,
    p_name text,
    p_pin text,
    p_address text DEFAULT '',
    p_address_note text DEFAULT '',
    p_email text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_name text := trim(COALESCE(p_name, ''));
    v_pin text := trim(COALESCE(p_pin, ''));
    v_email text := lower(trim(COALESCE(p_email, '')));
    v_existing record;
    v_hash text;
    v_code text;
    v_data jsonb;
    v_res jsonb;
    v_tok text;
BEGIN
    IF length(v_phone) < 10 THEN
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp tidak valid (minimal 10 digit).';
    END IF;
    IF length(v_name) < 2 THEN
        RAISE EXCEPTION 'INVALID_NAME: Nama lengkap wajib diisi.';
    END IF;
    IF v_pin !~ '^[0-9]{6}$' THEN
        RAISE EXCEPTION 'INVALID_PIN: PIN harus tepat 6 digit angka (contoh: 123456).';
    END IF;

    IF v_email <> '' THEN
        IF position('@' IN v_email) <= 1 THEN
            RAISE EXCEPTION 'INVALID_EMAIL: Format email tidak valid.';
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.nf_members m
            WHERE m.tenant_id = p_tenant_id
              AND lower(trim(COALESCE(m.email, ''))) = v_email
              AND m.phone <> v_phone
              AND m.id <> v_phone
        ) THEN
            RAISE EXCEPTION 'EMAIL_IN_USE: Email ini sudah tertaut ke akun member lain. Gunakan tab Masuk atau Lupa PIN.';
        END IF;
    END IF;

    SELECT * INTO v_existing
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1
    FOR UPDATE;

    v_hash := extensions.crypt(v_pin, extensions.gen_salt('bf'));
    v_code := 'MEM-' || v_phone;

    IF FOUND THEN
        IF v_existing.pin_hash IS NOT NULL AND v_existing.pin_hash <> '' THEN
            RAISE EXCEPTION 'ALREADY_REGISTERED: Nomor WhatsApp ini sudah terdaftar. Silakan masuk memakai PIN 6 digit Anda (atau klik Lupa PIN).';
        END IF;

        v_data := COALESCE(v_existing.data, '{}'::jsonb) || jsonb_build_object(
            'id', v_existing.id,
            'phone', v_phone,
            'name', v_name,
            'address', COALESCE(NULLIF(trim(p_address), ''), v_existing.address, ''),
            'addressNote', COALESCE(NULLIF(trim(p_address_note), ''), v_existing.address_note, ''),
            'email', COALESCE(NULLIF(v_email, ''), v_existing.email, ''),
            'memberCode', v_code,
            'tier', public.nf_calc_member_tier(COALESCE(v_existing.total_spend, 0))
        );

        UPDATE public.nf_members
        SET phone = v_phone,
            name = v_name,
            email = COALESCE(NULLIF(v_email, ''), email),
            address = COALESCE(NULLIF(trim(p_address), ''), address),
            address_note = COALESCE(NULLIF(trim(p_address_note), ''), address_note),
            member_code = v_code,
            pin_hash = v_hash,
            pin_updated_at = now(),
            tier = public.nf_calc_member_tier(COALESCE(total_spend, 0)),
            data = v_data,
            updated_at = now()
        WHERE id = v_existing.id;

        v_res := public.nf_build_member_portal_json(v_existing.id, p_tenant_id);
        v_tok := public.nf_issue_member_session(v_existing.id, p_tenant_id);
        RETURN v_res || jsonb_build_object('sessionToken', v_tok);
    END IF;

    v_data := jsonb_build_object(
        'id', v_phone,
        'phone', v_phone,
        'name', v_name,
        'address', trim(COALESCE(p_address, '')),
        'addressNote', trim(COALESCE(p_address_note, '')),
        'email', v_email,
        'memberCode', v_code,
        'points', 0,
        'visits', 0,
        'totalSpend', 0,
        'tier', 'Fresh',
        'joined', now()::text
    );

    INSERT INTO public.nf_members (
        id, tenant_id, phone, email, name, address, address_note, member_code,
        pin_hash, pin_updated_at, points, visits, total_spend, tier, is_active, data, updated_at
    ) VALUES (
        v_phone, p_tenant_id, v_phone, v_email, v_name, trim(COALESCE(p_address, '')), trim(COALESCE(p_address_note, '')),
        v_code, v_hash, now(), 0, 0, 0, 'Fresh', true, v_data, now()
    );

    v_res := public.nf_build_member_portal_json(v_phone, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_phone, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_member_reset_pin_via_email_otp(
    p_new_pin text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'MEMBER_NOT_FOUND: Email % belum terdaftar sebagai Member NutriFresh.', v_email;
    END IF;

    v_new_hash := extensions.crypt(v_pin, extensions.gen_salt('bf'));
    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object(
        'pinResetViaEmailAt', now()
    );

    UPDATE public.nf_members
    SET pin_hash = v_new_hash,
        pin_updated_at = now(),
        data = v_data,
        updated_at = now()
    WHERE id = v_m.id
      AND tenant_id = p_tenant_id;

    v_res := public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_m.id, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$$;

DROP FUNCTION IF EXISTS public.nf_member_get_portal(text, text, text);
CREATE OR REPLACE FUNCTION public.nf_member_get_portal(
    p_phone text,
    p_pin text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_session_token text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
    v_m record;
BEGIN
    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id
      AND (
          (v_phone <> '' AND (phone = v_phone OR id = v_phone))
          OR (v_email <> '' AND lower(trim(COALESCE(email, ''))) = v_email)
      )
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF (v_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_email)
       OR (COALESCE(p_pin, '') <> '' AND v_m.pin_hash IS NOT NULL AND extensions.crypt(p_pin, v_m.pin_hash) = v_m.pin_hash)
       OR public.nf_verify_member_session(v_m.id, p_session_token, p_tenant_id)
       OR public.nf_is_active_staff_t6(p_tenant_id)
    THEN
        RETURN public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    END IF;

    RAISE EXCEPTION 'UNAUTHORIZED: Sesi Member habis, silakan masuk ulang.';
END;
$$;

DROP FUNCTION IF EXISTS public.nf_member_redeem_reward(text, text, text, text);
CREATE OR REPLACE FUNCTION public.nf_member_redeem_reward(
    p_phone text,
    p_reward_id text,
    p_pin text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_session_token text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
    v_m record;
    v_r record;
    v_before integer;
    v_after integer;
    v_vid text;
    v_vcode text;
    v_exp timestamptz;
    v_lid text;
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
        RAISE EXCEPTION 'NOT_FOUND: Member tidak ditemukan.';
    END IF;

    IF NOT ((v_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_email)
            OR (COALESCE(p_pin, '') <> '' AND v_m.pin_hash IS NOT NULL AND extensions.crypt(p_pin, v_m.pin_hash) = v_m.pin_hash)
            OR public.nf_verify_member_session(v_m.id, p_session_token, p_tenant_id)) THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Verifikasi akun gagal, silakan login ulang.';
    END IF;

    SELECT * INTO v_r
    FROM public.nf_point_rewards
    WHERE id = p_reward_id AND tenant_id = p_tenant_id AND active = true
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'REWARD_NOT_FOUND: Promo / Voucher sudah tidak tersedia.';
    END IF;

    v_before := COALESCE(v_m.points, 0);
    IF v_before < v_r.points_cost THEN
        RAISE EXCEPTION 'INSUFFICIENT_POINTS: Poin Anda (% poin) belum cukup untuk menukar % (% poin).', v_before, v_r.title, v_r.points_cost;
    END IF;

    v_after := v_before - v_r.points_cost;
    v_vid := 'VCH-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10));
    v_vcode := 'NFV-' || upper(substr(md5(random()::text || v_m.id || clock_timestamp()::text), 1, 6));
    v_exp := now() + make_interval(days => GREATEST(1, COALESCE(v_r.valid_days, 30)));
    v_lid := 'PTS-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10));

    UPDATE public.nf_members
    SET points = v_after,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('points', v_after),
        updated_at = now()
    WHERE id = v_m.id;

    INSERT INTO public.nf_member_vouchers (
        id, tenant_id, member_id, member_phone, reward_id, voucher_code, title,
        reward_type, discount_rp, product_id, product_name, min_spend, points_spent,
        status, expires_at, data
    ) VALUES (
        v_vid, p_tenant_id, v_m.id, COALESCE(v_m.phone, ''), v_r.id, v_vcode, v_r.title,
        v_r.reward_type, v_r.discount_rp, COALESCE(v_r.product_id, ''), COALESCE(v_r.product_name, ''),
        COALESCE(v_r.min_spend, 0), v_r.points_cost, 'active', v_exp,
        jsonb_build_object('voucherCode', v_vcode, 'title', v_r.title, 'rewardType', v_r.reward_type, 'discountRp', v_r.discount_rp)
    );

    INSERT INTO public.nf_point_ledger (
        id, tenant_id, member_id, member_phone, delta_points, balance_before, balance_after,
        entry_type, ref_id, note, actor
    ) VALUES (
        v_lid, p_tenant_id, v_m.id, COALESCE(v_m.phone, ''), -v_r.points_cost, v_before, v_after,
        'redeem_voucher', v_vcode, 'Tukar poin: ' || v_r.title, COALESCE(v_m.name, 'Member')
    );

    RETURN jsonb_build_object(
        'voucherCode', v_vcode,
        'voucherTitle', v_r.title,
        'portal', public.nf_build_member_portal_json(v_m.id, p_tenant_id)
    );
END;
$$;

DROP FUNCTION IF EXISTS public.nf_member_update_profile(text, text, text, text, text, text, text);
CREATE OR REPLACE FUNCTION public.nf_member_update_profile(
    p_phone text,
    p_name text,
    p_address text DEFAULT '',
    p_address_note text DEFAULT '',
    p_current_pin text DEFAULT '',
    p_new_pin text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_session_token text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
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
    v_pin_ok := (v_m.pin_hash IS NOT NULL AND COALESCE(p_current_pin, '') <> '' AND extensions.crypt(p_current_pin, v_m.pin_hash) = v_m.pin_hash);
    v_has_session := public.nf_verify_member_session(v_m.id, p_session_token, p_tenant_id);

    IF trim(COALESCE(p_new_pin, '')) <> '' THEN
        IF NOT (v_is_google_owner OR v_pin_ok) THEN
            RAISE EXCEPTION 'WRONG_PIN: PIN saat ini tidak cocok untuk mengubah PIN.';
        END IF;
        IF trim(p_new_pin) !~ '^[0-9]{6}$' THEN
            RAISE EXCEPTION 'INVALID_PIN: PIN baru harus tepat 6 digit angka.';
        END IF;
        v_new_hash := extensions.crypt(trim(p_new_pin), extensions.gen_salt('bf'));
    ELSE
        IF NOT (v_is_google_owner OR v_pin_ok OR v_has_session) THEN
            RAISE EXCEPTION 'UNAUTHORIZED: Sesi member tidak valid. Silakan masuk ulang.';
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

    RETURN public.nf_build_member_portal_json(v_m.id, p_tenant_id);
END;
$$;

-- Hapus kebocoran email utuh pada lookup pemulihan PIN
CREATE OR REPLACE FUNCTION public.nf_member_lookup_recovery_email(
    p_identifier text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_raw text := trim(COALESCE(p_identifier, ''));
    v_phone text := '';
    v_email_in text := '';
    v_m record;
    v_found_email text := '';
    v_at int;
    v_local text;
    v_domain text;
    v_masked text := '';
BEGIN
    IF v_raw = '' THEN
        RETURN jsonb_build_object('found', false, 'hasEmail', false);
    END IF;

    IF position('@' IN v_raw) > 1 THEN
        v_email_in := lower(v_raw);
        SELECT id, phone, email, name INTO v_m
        FROM public.nf_members
        WHERE tenant_id = p_tenant_id
          AND lower(trim(COALESCE(email, ''))) = v_email_in
        LIMIT 1;
    ELSE
        v_phone := public.nf_norm_phone(v_raw);
        IF length(v_phone) < 10 THEN
            RETURN jsonb_build_object('found', false, 'hasEmail', false);
        END IF;
        SELECT id, phone, email, name INTO v_m
        FROM public.nf_members
        WHERE tenant_id = p_tenant_id
          AND (phone = v_phone OR id = v_phone)
        LIMIT 1;
    END IF;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', false, 'hasEmail', false);
    END IF;

    v_found_email := lower(trim(COALESCE(v_m.email, '')));
    IF v_found_email = '' OR position('@' IN v_found_email) <= 1 THEN
        RETURN jsonb_build_object('found', true, 'hasEmail', false);
    END IF;

    v_at := position('@' IN v_found_email);
    v_local := left(v_found_email, v_at - 1);
    v_domain := substr(v_found_email, v_at);
    IF length(v_local) <= 2 THEN
        v_masked := left(v_local, 1) || '***' || v_domain;
    ELSE
        v_masked := left(v_local, 2) || repeat('*', LEAST(5, length(v_local) - 2)) || v_domain;
    END IF;

    -- Hanya kembalikan email tersamarkan (maskedEmail), JANGAN pernah kembalikan email utuh ke publik!
    RETURN jsonb_build_object(
        'found', true,
        'hasEmail', true,
        'maskedEmail', v_masked
    );
END;
$$;

-- Kunci lookup member by phone agar tidak bisa di-scrape anonim
CREATE OR REPLACE FUNCTION public.nf_lookup_member_by_phone(
    p_phone text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_clean text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
    v_row public.nf_members%ROWTYPE;
BEGIN
    IF length(v_clean) < 10 THEN RETURN NULL; END IF;

    IF NOT public.nf_is_active_staff_t6(p_tenant_id) THEN
        IF v_email = '' THEN
            RAISE EXCEPTION 'UNAUTHORIZED: Akses lookup member memerlukan login staf atau pemilik akun.';
        END IF;
    END IF;

    SELECT * INTO v_row
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (id = v_clean OR phone = v_clean)
    LIMIT 1;

    IF NOT FOUND THEN RETURN NULL; END IF;

    IF NOT public.nf_is_active_staff_t6(p_tenant_id)
       AND lower(trim(COALESCE(v_row.email, ''))) <> v_email THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Tidak berhak mengakses profil member lain.';
    END IF;

    RETURN jsonb_build_object(
        'id', v_row.id,
        'phone', v_row.phone,
        'name', v_row.name,
        'address', COALESCE(NULLIF(v_row.address, ''), v_row.data->>'address', ''),
        'points', COALESCE(v_row.points, 0),
        'visits', COALESCE(v_row.visits, 0)
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.nf_lookup_member_by_phone(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_lookup_member_by_phone(text, text) TO authenticated, service_role;

-- -------------------------------------------------------------------------
-- 6. Hardening Order Tracking, Chat URL Validation, Cleanup & Push Device
-- -------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.nf_customer_get_orders(jsonb, text);
DROP FUNCTION IF EXISTS public.nf_customer_get_orders(jsonb, text, text);

CREATE OR REPLACE FUNCTION public.nf_customer_get_orders(
    p_refs jsonb DEFAULT '[]',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_phone text DEFAULT '',
    p_pin text DEFAULT '',
    p_session_token text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_orders jsonb := '[]'::jsonb;
    v_store jsonb := '{}'::jsonb;
    v_seen_ids text[] := ARRAY[]::text[];
    v_item jsonb;
    v_ref_id text;
    v_ref_tok text;
    v_clean_phone text;
    v_email text := public.nf_current_email();
    v_m record;
    v_phone_authorized boolean := false;
    v_row public.nf_online_orders%ROWTYPE;
    v_merged jsonb;
BEGIN
    SELECT COALESCE(s.data, '{}'::jsonb) INTO v_store
    FROM public.nf_settings s
    WHERE s.tenant_id = p_tenant_id AND s.id = 'store_settings'
    LIMIT 1;

    -- A. Ambil berdasarkan token rujukan perangkat (tamu yang memiliki ID + receipt_token)
    IF jsonb_typeof(p_refs) = 'array' THEN
        FOR v_item IN SELECT * FROM jsonb_array_elements(p_refs) LIMIT 30
        LOOP
            v_ref_id := trim(COALESCE(v_item ->> 'id', ''));
            v_ref_tok := upper(trim(COALESCE(v_item ->> 'token', '')));
            IF v_ref_id <> '' AND v_ref_tok <> '' AND NOT (v_ref_id = ANY(v_seen_ids)) THEN
                SELECT * INTO v_row
                FROM public.nf_online_orders o
                WHERE o.tenant_id = p_tenant_id
                  AND o.id = v_ref_id
                  AND upper(trim(COALESCE(o.receipt_token, o.data ->> 'receiptToken', ''))) = v_ref_tok
                LIMIT 1;

                IF FOUND THEN
                    v_seen_ids := array_append(v_seen_ids, v_row.id);
                    v_merged := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object(
                        'id', v_row.id,
                        'orderCode', COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
                        'receiptToken', COALESCE(v_row.receipt_token, v_row.data ->> 'receiptToken', ''),
                        'customerName', COALESCE(v_row.customer_name, v_row.data ->> 'customerName', 'Pelanggan'),
                        'customerPhone', COALESCE(v_row.customer_phone, v_row.data ->> 'customerPhone', '-'),
                        'deliveryMode', COALESCE(v_row.delivery_mode, v_row.data ->> 'deliveryMode', 'Kirim ke Rumah'),
                        'address', COALESCE(v_row.address, v_row.data ->> 'address', ''),
                        'paymentMethod', COALESCE(v_row.payment_method, v_row.data ->> 'paymentMethod', 'QRIS'),
                        'estimatedTotal', COALESCE(v_row.estimated_total, 0),
                        'finalTotal', COALESCE(v_row.final_total, v_row.estimated_total, 0),
                        'shippingFee', COALESCE(v_row.shipping_fee, (v_row.data ->> 'shippingFee')::numeric, 0),
                        'orderStatus', COALESCE(v_row.order_status, v_row.data ->> 'orderStatus', 'Menunggu Timbang'),
                        'linkedTxId', v_row.linked_tx_id,
                        'weighPhotoUrl', COALESCE(v_row.weigh_photo_url, v_row.data ->> 'weighPhotoUrl', ''),
                        'paymentProofUrl', COALESCE(v_row.payment_proof_url, v_row.data ->> 'paymentProofUrl', ''),
                        'deliveryProofUrl', COALESCE(v_row.delivery_proof_url, v_row.data ->> 'deliveryProofUrl', ''),
                        'courierName', COALESCE(v_row.courier_name, v_row.data ->> 'courierName', ''),
                        'cashierNote', COALESCE(v_row.cashier_note, v_row.data ->> 'cashierNote', ''),
                        'customerApprovedAt', v_row.customer_approved_at,
                        'orderChat', COALESCE(v_row.order_chat, v_row.data -> 'orderChat', '[]'::jsonb),
                        'items', COALESCE(v_row.items, v_row.data -> 'items', '[]'::jsonb),
                        'createdAt', COALESCE(v_row.created_at, now()),
                        'statusUpdatedAt', COALESCE(v_row.status_updated_at, v_row.updated_at, v_row.created_at, now())
                    );
                    v_orders := v_orders || jsonb_build_array(v_merged);
                END IF;
            END IF;
        END LOOP;
    END IF;

    -- B. Ambil riwayat cloud berdasarkan nomor WA HANYA JIKA terverifikasi sebagai pemiliknya atau staf!
    v_clean_phone := public.nf_norm_phone(p_phone);
    IF length(v_clean_phone) >= 10 THEN
        IF public.nf_is_active_staff_t6(p_tenant_id) THEN
            v_phone_authorized := true;
        ELSE
            SELECT * INTO v_m
            FROM public.nf_members m
            WHERE m.tenant_id = p_tenant_id AND (m.phone = v_clean_phone OR m.id = v_clean_phone)
            LIMIT 1;
            IF FOUND THEN
                IF (v_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_email)
                   OR (COALESCE(p_pin, '') <> '' AND v_m.pin_hash IS NOT NULL AND extensions.crypt(p_pin, v_m.pin_hash) = v_m.pin_hash)
                   OR public.nf_verify_member_session(v_m.id, p_session_token, p_tenant_id)
                THEN
                    v_phone_authorized := true;
                END IF;
            END IF;
        END IF;

        IF v_phone_authorized THEN
            FOR v_row IN
                SELECT *
                FROM public.nf_online_orders o
                WHERE o.tenant_id = p_tenant_id
                  AND public.nf_norm_phone(o.customer_phone) = v_clean_phone
                ORDER BY o.created_at DESC
                LIMIT 30
            LOOP
                IF NOT (v_row.id = ANY(v_seen_ids)) THEN
                    v_seen_ids := array_append(v_seen_ids, v_row.id);
                    v_merged := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object(
                        'id', v_row.id,
                        'orderCode', COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
                        'receiptToken', COALESCE(v_row.receipt_token, v_row.data ->> 'receiptToken', ''),
                        'customerName', COALESCE(v_row.customer_name, v_row.data ->> 'customerName', 'Pelanggan'),
                        'customerPhone', COALESCE(v_row.customer_phone, v_row.data ->> 'customerPhone', '-'),
                        'deliveryMode', COALESCE(v_row.delivery_mode, v_row.data ->> 'deliveryMode', 'Kirim ke Rumah'),
                        'address', COALESCE(v_row.address, v_row.data ->> 'address', ''),
                        'paymentMethod', COALESCE(v_row.payment_method, v_row.data ->> 'paymentMethod', 'QRIS'),
                        'estimatedTotal', COALESCE(v_row.estimated_total, 0),
                        'finalTotal', COALESCE(v_row.final_total, v_row.estimated_total, 0),
                        'shippingFee', COALESCE(v_row.shipping_fee, (v_row.data ->> 'shippingFee')::numeric, 0),
                        'orderStatus', COALESCE(v_row.order_status, v_row.data ->> 'orderStatus', 'Menunggu Timbang'),
                        'linkedTxId', v_row.linked_tx_id,
                        'weighPhotoUrl', COALESCE(v_row.weigh_photo_url, v_row.data ->> 'weighPhotoUrl', ''),
                        'paymentProofUrl', COALESCE(v_row.payment_proof_url, v_row.data ->> 'paymentProofUrl', ''),
                        'deliveryProofUrl', COALESCE(v_row.delivery_proof_url, v_row.data ->> 'deliveryProofUrl', ''),
                        'courierName', COALESCE(v_row.courier_name, v_row.data ->> 'courierName', ''),
                        'cashierNote', COALESCE(v_row.cashier_note, v_row.data ->> 'cashierNote', ''),
                        'customerApprovedAt', v_row.customer_approved_at,
                        'orderChat', COALESCE(v_row.order_chat, v_row.data -> 'orderChat', '[]'::jsonb),
                        'items', COALESCE(v_row.items, v_row.data -> 'items', '[]'::jsonb),
                        'createdAt', COALESCE(v_row.created_at, now()),
                        'statusUpdatedAt', COALESCE(v_row.status_updated_at, v_row.updated_at, v_row.created_at, now())
                    );
                    v_orders := v_orders || jsonb_build_array(v_merged);
                END IF;
            END LOOP;
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'orders', v_orders,
        'paymentInfo', jsonb_build_object(
            'qrisImg', COALESCE(v_store ->> 'qrisImg', ''),
            'bankInfo', COALESCE(v_store ->> 'bankTransferInfo', ''),
            'freeShippingMin', COALESCE((v_store ->> 'freeShippingMinOrder')::numeric, 0),
            'waNumber', COALESCE(v_store ->> 'waNumber', '6289508011241')
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_customer_send_order_chat(
    p_order_id text,
    p_token text,
    p_message text,
    p_sender_name text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_image_url text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_ord RECORD;
    v_msg text := left(trim(COALESCE(p_message, '')), 1000);
    v_img text := trim(COALESCE(p_image_url, ''));
    v_name text;
    v_chat jsonb;
    v_entry jsonb;
    v_new_data jsonb;
BEGIN
    IF v_msg = '' AND v_img = '' THEN
        RAISE EXCEPTION 'EMPTY_MESSAGE: Pesan atau foto wajib diisi.';
    END IF;
    IF NOT public.nf_is_safe_media_url(v_img) THEN
        RAISE EXCEPTION 'INVALID_URL: Format tautan foto chat tidak valid.';
    END IF;

    SELECT * INTO v_ord
    FROM public.nf_online_orders
    WHERE tenant_id = p_tenant_id
      AND (id = p_order_id OR order_code = p_order_id)
      AND upper(COALESCE(receipt_token, data->>'receiptToken', '')) = upper(trim(COALESCE(p_token, '')))
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Pesanan atau token keamanan tidak cocok.';
    END IF;

    v_name := left(COALESCE(NULLIF(trim(p_sender_name), ''), v_ord.customer_name, 'Pelanggan'), 80);
    v_chat := COALESCE(v_ord.order_chat, v_ord.data->'orderChat', '[]'::jsonb);
    IF jsonb_typeof(v_chat) <> 'array' THEN v_chat := '[]'::jsonb; END IF;

    v_entry := jsonb_build_object(
        'id', 'MSG-' || floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint::text,
        'sender', 'customer',
        'name', v_name,
        'text', CASE WHEN v_msg <> '' THEN v_msg ELSE '📷 Mengirim foto' END,
        'imageUrl', v_img,
        'at', now()
    );
    v_chat := v_chat || jsonb_build_array(v_entry);
    v_new_data := jsonb_set(COALESCE(v_ord.data, '{}'::jsonb), '{orderChat}', v_chat, true);

    UPDATE public.nf_online_orders
    SET order_chat = v_chat, data = v_new_data, updated_at = now()
    WHERE id = v_ord.id;

    RETURN jsonb_build_object('ok', true, 'orderId', v_ord.id, 'orderChat', v_chat);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_staff_send_order_chat(
    p_order_id text,
    p_message text,
    p_sender_name text DEFAULT 'Kasir Toko',
    p_sender_role text DEFAULT 'store',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_image_url text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_ord RECORD;
    v_msg text := left(trim(COALESCE(p_message, '')), 1000);
    v_img text := trim(COALESCE(p_image_url, ''));
    v_role text := CASE WHEN lower(COALESCE(p_sender_role, '')) = 'courier' THEN 'courier' ELSE 'store' END;
    v_name text := left(COALESCE(NULLIF(trim(p_sender_name), ''), CASE WHEN v_role = 'courier' THEN 'Kurir NutriFresh' ELSE 'Kasir Toko' END), 80);
    v_chat jsonb;
    v_entry jsonb;
    v_new_data jsonb;
BEGIN
    IF v_msg = '' AND v_img = '' THEN
        RAISE EXCEPTION 'EMPTY_MESSAGE: Pesan atau foto wajib diisi.';
    END IF;
    IF NOT public.nf_po_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: Hanya staf atau owner aktif yang diizinkan.';
    END IF;
    IF NOT public.nf_is_safe_media_url(v_img) THEN
        RAISE EXCEPTION 'INVALID_URL: Format tautan foto chat tidak valid.';
    END IF;

    SELECT * INTO v_ord
    FROM public.nf_online_orders
    WHERE tenant_id = p_tenant_id AND (id = p_order_id OR order_code = p_order_id)
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Pesanan tidak ditemukan.';
    END IF;

    v_chat := COALESCE(v_ord.order_chat, v_ord.data->'orderChat', '[]'::jsonb);
    IF jsonb_typeof(v_chat) <> 'array' THEN v_chat := '[]'::jsonb; END IF;

    v_entry := jsonb_build_object(
        'id', 'MSG-' || floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint::text,
        'sender', v_role,
        'name', v_name,
        'text', CASE WHEN v_msg <> '' THEN v_msg ELSE '📷 Mengirim foto' END,
        'imageUrl', v_img,
        'at', now()
    );
    v_chat := v_chat || jsonb_build_array(v_entry);
    v_new_data := jsonb_set(COALESCE(v_ord.data, '{}'::jsonb), '{orderChat}', v_chat, true);

    UPDATE public.nf_online_orders
    SET order_chat = v_chat, data = v_new_data, updated_at = now()
    WHERE id = v_ord.id;

    RETURN jsonb_build_object('ok', true, 'orderId', v_ord.id, 'orderChat', v_chat);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_customer_upload_order_proof(
    p_order_id text,
    p_token text,
    p_proof_url text,
    p_payment_method text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_row public.nf_online_orders%ROWTYPE;
    v_clean_proof text := trim(COALESCE(p_proof_url, ''));
    v_pay_method text;
    v_new_data jsonb;
    v_next_st text;
BEGIN
    IF v_clean_proof = '' THEN
        RAISE EXCEPTION 'Bukti pembayaran tidak boleh kosong.';
    END IF;
    IF length(v_clean_proof) > 250000 THEN
        RAISE EXCEPTION 'Ukuran bukti pembayaran terlalu besar. Ulangi foto agar otomatis terkompresi.';
    END IF;
    IF NOT public.nf_is_safe_media_url(v_clean_proof) THEN
        RAISE EXCEPTION 'INVALID_URL: Format bukti pembayaran tidak valid.';
    END IF;

    SELECT * INTO v_row
    FROM public.nf_online_orders
    WHERE tenant_id = p_tenant_id
      AND id = trim(COALESCE(p_order_id, ''))
      AND upper(trim(COALESCE(receipt_token, data ->> 'receiptToken', ''))) = upper(trim(COALESCE(p_token, '')))
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pesanan tidak ditemukan atau token keamanan tidak valid.';
    END IF;

    v_pay_method := COALESCE(NULLIF(trim(p_payment_method), ''), v_row.payment_method, 'QRIS');
    v_next_st := CASE
        WHEN v_row.order_status IN ('Menunggu Pembayaran', 'Menunggu Konfirmasi', 'Menunggu Timbang') THEN 'Menunggu Verifikasi Bayar'
        ELSE v_row.order_status
    END;
    v_new_data := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object(
        'paymentProofUrl', v_clean_proof,
        'paymentMethod', v_pay_method,
        'paymentProofUploadedAt', now(),
        'orderStatus', v_next_st
    );

    UPDATE public.nf_online_orders
    SET payment_proof_url = v_clean_proof,
        payment_method = v_pay_method,
        order_status = v_next_st,
        status_updated_at = now(),
        data = v_new_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_row.id;

    RETURN jsonb_build_object('ok', true, 'id', v_row.id, 'orderStatus', v_next_st);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_register_push_device(
    p_token text,
    p_app_role text DEFAULT 'customer',
    p_user_email text DEFAULT '',
    p_customer_phone text DEFAULT '',
    p_platform text DEFAULT 'android',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_tok text := trim(COALESCE(p_token, ''));
    v_role text := lower(trim(COALESCE(p_app_role, 'customer')));
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_jwt_email text := public.nf_current_email();
    v_email text := '';
BEGIN
    IF length(v_tok) < 16 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'Token tidak valid.');
    END IF;

    IF v_role IN ('pos', 'staff', 'office') THEN
        IF NOT public.nf_is_active_staff_t6(p_tenant_id) THEN
            RAISE EXCEPTION 'FORBIDDEN: Registrasi perangkat internal hanya untuk staf/Owner yang terlogin.';
        END IF;
        v_email := COALESCE(NULLIF(v_jwt_email, ''), lower(trim(COALESCE(p_user_email, ''))));
    ELSE
        v_role := 'customer';
        v_email := CASE WHEN v_jwt_email <> '' THEN v_jwt_email ELSE '' END;
    END IF;

    INSERT INTO public.nf_push_devices (tenant_id, token, app_role, user_email, customer_phone, platform, updated_at)
    VALUES (p_tenant_id, v_tok, v_role, v_email, v_phone, lower(trim(COALESCE(p_platform, 'android'))), now())
    ON CONFLICT (token) DO UPDATE
    SET tenant_id = EXCLUDED.tenant_id,
        app_role = EXCLUDED.app_role,
        user_email = CASE WHEN EXCLUDED.user_email <> '' THEN EXCLUDED.user_email WHEN EXCLUDED.app_role = 'customer' THEN '' ELSE nf_push_devices.user_email END,
        customer_phone = CASE WHEN EXCLUDED.customer_phone <> '' THEN EXCLUDED.customer_phone ELSE nf_push_devices.customer_phone END,
        platform = EXCLUDED.platform,
        updated_at = now();

    RETURN jsonb_build_object('ok', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_cleanup_old_order_media(
    p_days integer DEFAULT 30,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_cutoff timestamptz := now() - make_interval(days => GREATEST(7, COALESCE(p_days, 30)));
    v_ord RECORD;
    v_urls text[] := ARRAY[]::text[];
    v_chat jsonb;
    v_new_chat jsonb;
    v_msg jsonb;
    v_data jsonb;
    v_cleaned_orders int := 0;
    v_i int;
    v_u text;
    v_d jsonb;
    v_new_dests jsonb;
BEGIN
    IF NOT public.nf_is_owner(p_tenant_id)
       AND COALESCE(auth.role(), '') <> 'service_role'
       AND current_user NOT IN ('postgres', 'service_role') THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Pembersihan media order khusus Owner.';
    END IF;

    FOR v_ord IN
        SELECT * FROM public.nf_online_orders
        WHERE tenant_id = p_tenant_id
          AND order_status IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)')
          AND COALESCE(updated_at, created_at) < v_cutoff
    LOOP
        v_data := COALESCE(v_ord.data, '{}'::jsonb);
        v_i := 0;

        FOREACH v_u IN ARRAY ARRAY[
            COALESCE(v_ord.weigh_photo_url, ''),
            COALESCE(v_ord.payment_proof_url, ''),
            COALESCE(v_ord.delivery_proof_url, ''),
            COALESCE(v_data->>'weighPhotoUrl', ''),
            COALESCE(v_data->>'paymentProofUrl', ''),
            COALESCE(v_data->>'deliveryProofUrl', ''),
            COALESCE(v_data->>'parcelPhotoUrl', '')
        ] LOOP
            IF v_u LIKE 'http%' AND v_u LIKE '%/nutrifresh-media/%' THEN
                v_urls := array_append(v_urls, v_u);
            END IF;
        END LOOP;

        v_chat := COALESCE(v_ord.order_chat, v_data->'orderChat', '[]'::jsonb);
        v_new_chat := '[]'::jsonb;
        IF jsonb_typeof(v_chat) = 'array' AND jsonb_array_length(v_chat) > 0 THEN
            FOR v_i IN 0 .. jsonb_array_length(v_chat) - 1 LOOP
                v_msg := v_chat -> v_i;
                v_u := COALESCE(v_msg->>'imageUrl', '');
                IF v_u <> '' THEN
                    IF v_u LIKE 'http%' AND v_u LIKE '%/nutrifresh-media/%' THEN
                        v_urls := array_append(v_urls, v_u);
                    END IF;
                    v_msg := v_msg || jsonb_build_object('imageUrl', '', 'imageExpired', true);
                END IF;
                v_new_chat := v_new_chat || jsonb_build_array(v_msg);
            END LOOP;
        ELSE
            v_new_chat := v_chat;
        END IF;

        IF jsonb_typeof(v_data->'destinations') = 'array' AND jsonb_array_length(v_data->'destinations') > 0 THEN
            v_new_dests := '[]'::jsonb;
            FOR v_i IN 0 .. jsonb_array_length(v_data->'destinations') - 1 LOOP
                v_d := v_data->'destinations' -> v_i;
                v_u := COALESCE(v_d->>'deliveryProofUrl', '');
                IF v_u <> '' THEN
                    IF v_u LIKE 'http%' AND v_u LIKE '%/nutrifresh-media/%' THEN
                        v_urls := array_append(v_urls, v_u);
                    END IF;
                    v_d := jsonb_set(v_d, '{deliveryProofUrl}', '""'::jsonb, true);
                END IF;
                v_new_dests := v_new_dests || jsonb_build_array(v_d);
            END LOOP;
            v_data := jsonb_set(v_data, '{destinations}', v_new_dests, true);
        END IF;

        IF COALESCE(v_ord.weigh_photo_url, '') <> ''
           OR COALESCE(v_ord.payment_proof_url, '') <> ''
           OR COALESCE(v_ord.delivery_proof_url, '') <> ''
           OR COALESCE(v_data->>'weighPhotoUrl', '') <> ''
           OR COALESCE(v_data->>'paymentProofUrl', '') <> ''
           OR COALESCE(v_data->>'deliveryProofUrl', '') <> ''
           OR COALESCE(v_data->>'parcelPhotoUrl', '') <> ''
           OR v_new_chat IS DISTINCT FROM v_chat THEN

            v_data := v_data || jsonb_build_object(
                'weighPhotoUrl', '',
                'paymentProofUrl', '',
                'deliveryProofUrl', '',
                'parcelPhotoUrl', '',
                'orderChat', v_new_chat,
                'mediaCleanedAt', now()
            );

            UPDATE public.nf_online_orders
            SET weigh_photo_url = '',
                payment_proof_url = '',
                delivery_proof_url = '',
                order_chat = v_new_chat,
                data = v_data
            WHERE id = v_ord.id;

            UPDATE public.nf_parcel_orders
            SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('parcelPhotoUrl', '', 'mediaCleanedAt', now())
            WHERE id = v_ord.id;

            v_cleaned_orders := v_cleaned_orders + 1;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'ok', true,
        'days', GREATEST(7, COALESCE(p_days, 30)),
        'cleanedOrders', v_cleaned_orders,
        'storagePaths', COALESCE((
            SELECT jsonb_agg(DISTINCT split_part(u, '/nutrifresh-media/', 2))
            FROM unnest(v_urls) AS u
            WHERE u LIKE '%/nutrifresh-media/%'
              AND split_part(u, '/nutrifresh-media/', 2) <> ''
        ), '[]'::jsonb)
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.nf_cleanup_old_order_media(integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_cleanup_old_order_media(integer, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_cleanup_old_payment_proofs(integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_cleanup_old_payment_proofs(integer, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_get_storage_maintenance_stats(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_get_storage_maintenance_stats(text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_courier_update_delivery(text, text, text, text, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_courier_update_delivery(text, text, text, text, text, text, integer) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_staff_send_order_chat(text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_staff_send_order_chat(text, text, text, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_attach_attendance_photo(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_attach_attendance_photo(text, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_staff_reset_member_pin(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_staff_reset_member_pin(text, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_get_member_details(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_get_member_details(text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_settle_member_tx(text, text, text, numeric, integer, text, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_settle_member_tx(text, text, text, numeric, integer, text, integer, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_void_member_tx(text, text, integer, integer, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_void_member_tx(text, text, integer, integer, text, text, text) TO authenticated, service_role;

-- -------------------------------------------------------------------------
-- 7. Anti Titip Absen & Multi-Cabang Koordinat Absensi
-- -------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.nf_clock_in_server(text, text, text, text, double precision, double precision, text, text, text, text);
CREATE OR REPLACE FUNCTION public.nf_clock_in_server(
    p_employee_id text,
    p_employee_name text,
    p_employee_role text,
    p_shift_name text,
    p_lat double precision,
    p_lng double precision,
    p_note text DEFAULT '-',
    p_device_id text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1',
    p_employee_pin text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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
    v_pin_hash TEXT;
    v_emp public.nf_employees%ROWTYPE;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melakukan absensi.';
    END IF;

    SELECT * INTO v_emp
    FROM public.nf_employees
    WHERE tenant_id = p_tenant_id AND id = p_employee_id AND COALESCE(status, 'Aktif') <> 'Non-Aktif'
    LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'PEGAWAI_TIDAK_AKTIF: Data karyawan tidak ditemukan atau non-aktif.';
    END IF;

    -- Anti titip absen: akun HP pribadi hanya boleh absen dirinya sendiri; perangkat terminal/Owner boleh bantu absen
    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_s2_is_hr_admin(p_tenant_id)
       AND v_caller_emp_id <> p_employee_id THEN
        IF NOT public.nf_is_caller_terminal_device(p_tenant_id) THEN
            RAISE EXCEPTION 'AKSES_DITOLAK: Anda tidak dapat mengabsenkan karyawan lain dari perangkat pribadi.';
        END IF;
        IF trim(COALESCE(p_employee_pin, '')) <> '' THEN
            SELECT pin_hash INTO v_pin_hash
            FROM public.nf_private_pins
            WHERE tenant_id = p_tenant_id AND employee_id = p_employee_id;
            IF v_pin_hash IS NULL OR extensions.crypt(trim(p_employee_pin), v_pin_hash) <> v_pin_hash THEN
                RAISE EXCEPTION 'PIN_SALAH: PIN pegawai tidak valid untuk absensi di terminal.';
            END IF;
        END IF;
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

    IF v_dist_m > v_max_radius THEN
        RAISE EXCEPTION 'DI_LUAR_RADIUS: Jarak Anda % meter (maksimal % meter dari toko).', v_dist_m, v_max_radius;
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
$$;

DROP FUNCTION IF EXISTS public.nf_clock_out_server(text, double precision, double precision, text);
CREATE OR REPLACE FUNCTION public.nf_clock_out_server(
    p_employee_id text,
    p_lat double precision,
    p_lng double precision,
    p_tenant_id text DEFAULT 'nutrifresh',
    p_employee_pin text DEFAULT '',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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
    v_pin_hash TEXT;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melakukan absensi.';
    END IF;

    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_s2_is_hr_admin(p_tenant_id)
       AND v_caller_emp_id <> p_employee_id THEN
        IF NOT public.nf_is_caller_terminal_device(p_tenant_id) THEN
            RAISE EXCEPTION 'AKSES_DITOLAK: Anda tidak dapat mengabsenkan pulang karyawan lain dari perangkat pribadi.';
        END IF;
        IF trim(COALESCE(p_employee_pin, '')) <> '' THEN
            SELECT pin_hash INTO v_pin_hash
            FROM public.nf_private_pins
            WHERE tenant_id = p_tenant_id AND employee_id = p_employee_id;
            IF v_pin_hash IS NULL OR extensions.crypt(trim(p_employee_pin), v_pin_hash) <> v_pin_hash THEN
                RAISE EXCEPTION 'PIN_SALAH: PIN pegawai tidak valid.';
            END IF;
        END IF;
    END IF;

    SELECT COALESCE(data, '{}'::jsonb) INTO v_settings
    FROM public.nf_settings
    WHERE tenant_id = p_tenant_id AND id = 'store_settings';

    v_br_cfg := COALESCE(v_settings->'branches'->p_branch_id, '{}'::jsonb);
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

    IF v_dist_m > v_max_radius THEN
        RAISE EXCEPTION 'DI_LUAR_RADIUS: Jarak Anda % meter (maksimal % meter dari toko).', v_dist_m, v_max_radius;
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
$$;

CREATE OR REPLACE FUNCTION public.nf_attach_attendance_photo(
    p_attendance_id text,
    p_kind text,
    p_photo_url text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_row public.nf_attendance%ROWTYPE;
    v_new_data jsonb;
    v_clean_url text := trim(COALESCE(p_photo_url, ''));
    v_caller_emp_id text := public.nf_s2_caller_employee_id(p_tenant_id);
BEGIN
    IF NOT public.nf_s2_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Hanya karyawan aktif atau Owner yang dapat melampirkan foto absensi.';
    END IF;
    IF v_clean_url = '' OR NOT public.nf_is_safe_media_url(v_clean_url) THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'URL foto kosong atau tidak valid.');
    END IF;

    SELECT * INTO v_row
    FROM public.nf_attendance
    WHERE tenant_id = p_tenant_id AND id = p_attendance_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'Data absensi tidak ditemukan.');
    END IF;

    IF NOT public.nf_is_owner(p_tenant_id)
       AND NOT public.nf_s2_is_hr_admin(p_tenant_id)
       AND NOT public.nf_is_caller_terminal_device(p_tenant_id)
       AND v_row.employee_id <> v_caller_emp_id THEN
        RAISE EXCEPTION 'FORBIDDEN: Tidak dapat mengubah foto absensi karyawan lain.';
    END IF;

    IF lower(COALESCE(p_kind, 'in')) = 'out' THEN
        v_new_data := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object('photoOutUrl', v_clean_url);
        UPDATE public.nf_attendance
        SET photo_out_url = v_clean_url, data = v_new_data, updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = p_attendance_id;
    ELSE
        v_new_data := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object('photoInUrl', v_clean_url);
        UPDATE public.nf_attendance
        SET photo_in_url = v_clean_url, data = v_new_data, updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = p_attendance_id;
    END IF;

    RETURN jsonb_build_object('ok', true, 'id', p_attendance_id, 'kind', lower(COALESCE(p_kind, 'in')), 'url', v_clean_url);
END;
$$;

-- -------------------------------------------------------------------------
-- 8. Validasi Harga & Voucher Order Online + PO Parsel di Server PostgreSQL
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_submit_online_order(
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb,
    p_delivery_mode text DEFAULT 'Kirim ke Rumah',
    p_address text DEFAULT '',
    p_payment_method text DEFAULT 'QRIS',
    p_voucher_code text DEFAULT '',
    p_voucher_title text DEFAULT '',
    p_estimated_total numeric DEFAULT 0,
    p_branch_id text DEFAULT 'cabang-1',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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

    -- Hitung harga setiap item langsung dari nf_inventory (anti-manipulasi harga dari klien)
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

    -- Validasi voucher dari database (jika dipakai) & cegah pemakaian voucher sama di 2 order aktif
    IF v_vch_code <> '' THEN
        SELECT * INTO v_vch
        FROM public.nf_member_vouchers mv
        WHERE mv.tenant_id = p_tenant_id
          AND upper(trim(mv.voucher_code)) = v_vch_code
          AND (mv.member_id = v_member_id OR public.nf_norm_phone(mv.member_phone) = v_phone)
        LIMIT 1;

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
    v_code := 'ORD-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDD') || '-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
    v_id := v_code;
    v_token := upper(substr(md5(random()::text || v_code || clock_timestamp()::text), 1, 6));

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
$$;

CREATE OR REPLACE FUNCTION public.nf_build_po_online_mirror(
    p_code text,
    p_token text,
    p_name text,
    p_phone text,
    p_institution text,
    p_member_id text,
    p_payment_plan text,
    p_first_date text,
    p_first_time text,
    p_total numeric,
    p_items jsonb,
    p_branch_id text,
    p_order_status text DEFAULT 'PO Menunggu Konfirmasi',
    p_payment_status text DEFAULT 'Belum Bayar',
    p_dp_amount numeric DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_dests jsonb := '[]'::jsonb;
    v_display_items jsonb := '[]'::jsonb;
    v_item jsonb;
    v_d jsonb;
    v_i int := 0;
    v_j int := 0;
    v_has_delivery boolean := false;
    v_addr_parts text[] := ARRAY[]::text[];
    v_pm text;
    v_deliv_mode text;
    v_qty int;
    v_uprice numeric;
    v_sub numeric;
    v_ptype text;
BEGIN
    IF p_items IS NOT NULL AND jsonb_typeof(p_items) = 'array' THEN
        FOR v_i IN 0 .. jsonb_array_length(p_items) - 1 LOOP
            v_item := p_items -> v_i;
            v_qty := GREATEST(1, COALESCE((v_item->>'qty')::int, 1));
            v_uprice := GREATEST(0, ROUND(COALESCE((v_item->>'unitPrice')::numeric, 0)));
            v_sub := v_qty * v_uprice;
            v_ptype := COALESCE(NULLIF(trim(v_item->>'parcelType'), ''), 'Parcel Custom');

            v_display_items := v_display_items || jsonb_build_array(jsonb_build_object(
                'id', 'POITEM-' || p_code || '-' || v_i::text,
                'name', v_ptype,
                'qty', v_qty,
                'requestedQty', v_qty,
                'unit', 'Pcs',
                'price', v_uprice,
                'subtotal', v_sub,
                'itemNote', COALESCE(v_item->>'note', ''),
                'deliveryDate', COALESCE(v_item->>'deliveryDate', p_first_date),
                'deliveryTime', COALESCE(v_item->>'deliveryTime', p_first_time),
                'deliveryMode', COALESCE(v_item->>'deliveryMode', 'Diantar')
            ));

            IF COALESCE(v_item->>'deliveryMode', 'Diantar') <> 'Diambil' THEN
                v_has_delivery := true;
                IF v_item ? 'destinations' AND jsonb_typeof(v_item->'destinations') = 'array' AND jsonb_array_length(v_item->'destinations') > 0 THEN
                    FOR v_j IN 0 .. jsonb_array_length(v_item->'destinations') - 1 LOOP
                        v_d := v_item->'destinations' -> v_j;
                        v_dests := v_dests || jsonb_build_array(jsonb_build_object(
                            'itemIdx', v_i,
                            'destIdx', v_j,
                            'parcelType', v_ptype,
                            'deliveryDate', COALESCE(v_item->>'deliveryDate', p_first_date),
                            'deliveryTime', COALESCE(v_item->>'deliveryTime', p_first_time),
                            'address', COALESCE(v_d->>'address', '-'),
                            'qty', GREATEST(1, COALESCE((v_d->>'qty')::int, v_qty)),
                            'delivered', COALESCE((v_d->>'delivered')::boolean, false),
                            'deliveredAt', v_d->>'deliveredAt',
                            'deliveredBy', COALESCE(v_d->>'deliveredBy', ''),
                            'deliveryProofUrl', COALESCE(v_d->>'deliveryProofUrl', '')
                        ));
                        v_addr_parts := array_append(v_addr_parts, GREATEST(1, COALESCE((v_d->>'qty')::int, v_qty))::text || 'x ' || COALESCE(v_d->>'address', '-'));
                    END LOOP;
                END IF;
            END IF;
        END LOOP;
    END IF;

    v_deliv_mode := CASE WHEN v_has_delivery THEN 'Kirim ke Rumah' ELSE 'Ambil di Toko' END;
    IF lower(COALESCE(p_payment_plan, '')) ~ '(ambil|cod|tunai|cash)' THEN
        v_pm := 'Cash / Tunai (COD)';
    ELSIF lower(COALESCE(p_payment_plan, '')) ~ '(transfer|qris)' THEN
        v_pm := 'QRIS / Transfer';
    ELSE
        v_pm := COALESCE(NULLIF(trim(p_payment_plan), ''), 'Konfirmasi via WA');
    END IF;

    RETURN jsonb_build_object(
        'id', p_code,
        'orderCode', p_code,
        'receiptToken', p_token,
        'branchId', COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        'isParcelOrder', true,
        'parcelOrderId', p_code,
        'customerName', p_name,
        'customerPhone', p_phone,
        'institution', COALESCE(p_institution, ''),
        'memberId', p_member_id,
        'deliveryMode', v_deliv_mode,
        'address', CASE WHEN array_length(v_addr_parts, 1) > 0 THEN array_to_string(v_addr_parts, ' | ') ELSE 'Diambil di Toko NutriFresh' END,
        'deliveryDate', p_first_date,
        'deliveryTime', p_first_time,
        'paymentMethod', v_pm,
        'paymentPlan', COALESCE(p_payment_plan, ''),
        'paymentStatus', COALESCE(p_payment_status, 'Belum Bayar'),
        'dpAmount', COALESCE(p_dp_amount, 0),
        'estimatedTotal', p_total,
        'finalTotal', GREATEST(0, p_total - COALESCE(p_dp_amount, 0)),
        'shippingFee', 0,
        'orderStatus', p_order_status,
        'items', v_display_items,
        'parcelItems', COALESCE(p_items, '[]'::jsonb),
        'destinations', v_dests,
        'orderChat', '[]'::jsonb,
        'createdAt', now()
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_submit_parcel_order(
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb,
    p_institution text DEFAULT '',
    p_note text DEFAULT '',
    p_payment_plan text DEFAULT 'Konfirmasi WA',
    p_branch_id text DEFAULT 'cabang-1',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_name text := left(trim(COALESCE(p_customer_name, '')), 100);
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_id text;
    v_code text;
    v_token text;
    v_total numeric := 0;
    v_item jsonb;
    v_clean_items jsonb := '[]'::jsonb;
    v_qty int;
    v_uprice numeric;
    v_sub numeric;
    v_first_date text := to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM-DD');
    v_first_time text := '08:00';
    v_member_id text := NULL;
    v_member_name text := NULL;
    v_payload jsonb;
    v_mirror jsonb;
BEGIN
    IF length(v_name) < 2 THEN
        RAISE EXCEPTION 'INVALID_NAME: Nama pemesan wajib diisi.';
    END IF;
    IF length(v_phone) < 10 THEN
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp aktif wajib diisi (minimal 10 digit).';
    END IF;
    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'EMPTY_ITEMS: Minimal harus ada 1 item parsel.';
    END IF;
    IF jsonb_array_length(p_items) > 50 THEN
        RAISE EXCEPTION 'TOO_MANY_ITEMS: Maksimal 50 baris item dalam 1 PO.';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        v_qty := COALESCE((v_item->>'qty')::int, 0);
        v_uprice := ROUND(COALESCE((v_item->>'unitPrice')::numeric, 0));
        IF v_qty < 1 OR v_qty > 500 THEN
            RAISE EXCEPTION 'INVALID_QTY: Jumlah parsel per baris harus antara 1 sampai 500 pcs.';
        END IF;
        IF v_uprice < 25000 OR v_uprice > 100000000 THEN
            RAISE EXCEPTION 'INVALID_PRICE: Budget satuan parsel minimal Rp 25.000.';
        END IF;
        v_sub := v_qty * v_uprice;
        v_total := v_total + v_sub;
        v_clean_items := v_clean_items || jsonb_build_array(v_item || jsonb_build_object(
            'qty', v_qty,
            'unitPrice', v_uprice,
            'subtotal', v_sub
        ));
    END LOOP;

    SELECT
        COALESCE(MIN(NULLIF(trim(elem->>'deliveryDate'), '')), v_first_date),
        COALESCE(MIN(NULLIF(trim(elem->>'deliveryTime'), '')), v_first_time)
    INTO v_first_date, v_first_time
    FROM jsonb_array_elements(v_clean_items) AS elem;

    SELECT id, name INTO v_member_id, v_member_name
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1;

    v_code := 'PO-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDD') || '-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
    v_token := upper(substr(md5(random()::text || v_code || clock_timestamp()::text), 1, 6));
    v_id := v_code;

    v_payload := jsonb_build_object(
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'branchId', COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        'customerName', v_name,
        'customerPhone', v_phone,
        'institution', trim(COALESCE(p_institution, '')),
        'memberId', v_member_id,
        'memberName', v_member_name,
        'source', 'web',
        'deliveryDate', v_first_date,
        'deliveryTime', v_first_time,
        'totalAmount', v_total,
        'dpAmount', 0,
        'paymentPlan', COALESCE(NULLIF(trim(p_payment_plan), ''), 'Konfirmasi WA'),
        'paymentStatus', 'Belum Bayar',
        'orderStatus', 'Menunggu Konfirmasi',
        'items', v_clean_items,
        'createdAt', now()
    );

    INSERT INTO public.nf_parcel_orders (
        id, tenant_id, branch_id, order_code, customer_name, customer_phone,
        delivery_date, total_amount, dp_amount, payment_status, order_status, items, data
    ) VALUES (
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        v_code, v_name, v_phone, v_first_date, v_total, 0, 'Belum Bayar', 'Menunggu Konfirmasi', v_clean_items, v_payload
    );

    v_mirror := public.nf_build_po_online_mirror(
        v_code, v_token, v_name, v_phone, trim(COALESCE(p_institution, '')), v_member_id,
        COALESCE(NULLIF(trim(p_payment_plan), ''), 'Konfirmasi WA'),
        v_first_date, v_first_time, v_total, v_clean_items,
        COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        'PO Menunggu Konfirmasi', 'Belum Bayar', 0
    );

    INSERT INTO public.nf_online_orders (
        id, tenant_id, branch_id, order_code, receipt_token,
        customer_name, customer_phone, delivery_mode, address, payment_method,
        member_id, estimated_total, final_total, shipping_fee, order_status, items, order_chat, data
    ) VALUES (
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        v_code, v_token, v_name, v_phone,
        v_mirror->>'deliveryMode', v_mirror->>'address',
        v_mirror->>'paymentMethod', v_member_id, v_total, v_total,
        0, 'PO Menunggu Konfirmasi', v_mirror->'items', '[]'::jsonb, v_mirror
    )
    ON CONFLICT (id) DO NOTHING;

    RETURN jsonb_build_object(
        'ok', true,
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'totalAmount', v_total,
        'isMember', (v_member_id IS NOT NULL)
    );
END;
$$;

-- -------------------------------------------------------------------------
-- 9. Atomic Batch Stock & Idempotent Atomic POS Checkout
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_batch_adjust_stock_atomic(
    p_items jsonb,
    p_reason text DEFAULT 'Transaksi Kasir',
    p_ref_id text DEFAULT NULL,
    p_actor text DEFAULT 'Kasir',
    p_prevent_negative boolean DEFAULT false,
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_item JSONB;
    v_results JSONB := '[]'::jsonb;
    v_res JSONB;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang boleh mengubah stok.';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb))
    LOOP
        v_res := public.nf_adjust_stock_atomic(
            p_product_id := v_item->>'product_id',
            p_delta_qty := (v_item->>'delta_qty')::numeric,
            p_new_unit_cost := CASE WHEN v_item ? 'new_unit_cost' AND v_item->>'new_unit_cost' IS NOT NULL THEN (v_item->>'new_unit_cost')::numeric ELSE NULL END,
            p_reason := COALESCE(v_item->>'reason', p_reason),
            p_ref_id := p_ref_id,
            p_actor := p_actor,
            p_prevent_negative := p_prevent_negative,
            p_tenant_id := p_tenant_id,
            p_branch_id := p_branch_id
        );
        v_results := v_results || jsonb_build_array(v_res);
    END LOOP;
    RETURN v_results;
END;
$$;

CREATE OR REPLACE FUNCTION public.nf_pos_settle_member_tx(
    p_member_phone text,
    p_member_name text,
    p_tx_id text,
    p_tx_total numeric,
    p_points_redeemed integer DEFAULT 0,
    p_voucher_id text DEFAULT '',
    p_points_earned integer DEFAULT 0,
    p_cashier text DEFAULT 'Kasir',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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
            'PTS-R-' || upper(substr(md5(random()::text || p_tx_id), 1, 9)),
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
            RAISE EXCEPTION 'VOUCHER_INVALID: Voucher sudah terpakai atau kedaluwarsa.';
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
            'PTS-E-' || upper(substr(md5(random()::text || p_tx_id), 1, 9)),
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
$$;

-- RPC Checkout POS Atomik & Idempoten (1 transaksi DB: kunci ID nota + potong stok + nota + member + reseller + linked PO/Order)
CREATE OR REPLACE FUNCTION public.nf_pos_commit_transaction(
    p_tx jsonb,
    p_deductions jsonb DEFAULT '[]',
    p_member jsonb DEFAULT NULL,
    p_linked_po_ids text[] DEFAULT ARRAY[]::text[],
    p_linked_online_id text DEFAULT '',
    p_reseller_id text DEFAULT '',
    p_prevent_negative boolean DEFAULT true,
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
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
    v_po_id text;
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

    -- Idempotency check: bila nota sudah pernah tersimpan (misal putus sinyal saat flush offline),
    -- JANGAN potong stok atau tambahkan poin lagi!
    IF EXISTS (SELECT 1 FROM public.nf_transactions WHERE tenant_id = p_tenant_id AND id = v_tx_id) THEN
        RETURN jsonb_build_object('ok', true, 'idempotent', true, 'txId', v_tx_id);
    END IF;

    -- 1. Potong stok seluruh produk & bahan secara atomik
    IF jsonb_typeof(p_deductions) = 'array' AND jsonb_array_length(p_deductions) > 0 THEN
        FOR v_d IN SELECT * FROM jsonb_array_elements(p_deductions) LOOP
            v_ded_arr := v_ded_arr || jsonb_build_array(jsonb_build_object(
                'product_id', COALESCE(v_d->>'product_id', v_d->>'productId'),
                'delta_qty', COALESCE((v_d->>'delta_qty')::numeric, (v_d->>'deltaQty')::numeric, 0),
                'reason', COALESCE(v_d->>'reason', 'Penjualan Kasir (' || v_tx_id || ')')
            ));
        END LOOP;

        PERFORM public.nf_batch_adjust_stock_atomic(
            p_items := v_ded_arr,
            p_reason := 'Penjualan Kasir (' || v_tx_id || ')',
            p_ref_id := v_tx_id,
            p_actor := v_cashier,
            p_prevent_negative := COALESCE(p_prevent_negative, true),
            p_tenant_id := p_tenant_id,
            p_branch_id := v_branch
        );
    END IF;

    -- 2. Selesaikan poin, voucher & kunjungan member (bila member dipilih)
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

    -- 3. Update statistik reseller secara atomik
    IF trim(COALESCE(p_reseller_id, '')) <> '' THEN
        UPDATE public.nf_resellers
        SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'totalOrders', COALESCE((data->>'totalOrders')::numeric, 0) + 1,
                'totalSpend', COALESCE((data->>'totalSpend')::numeric, 0) + GREATEST(0, v_total)
            ),
            updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = trim(p_reseller_id);
    END IF;

    -- 4. Simpan transaksi utama
    INSERT INTO public.nf_transactions (
        tenant_id, branch_id, id, tx_date, cashier, channel, payment_method,
        customer_name, customer_phone, total, profit, status, data, updated_at
    ) VALUES (
        p_tenant_id, v_branch, v_tx_id, v_tx_date, v_cashier, v_channel, v_pm,
        v_cname, NULLIF(v_cphone, ''), v_total, v_profit, v_status, v_tx_data, now()
    );

    -- 5. Tandai PO Parsel & Online Order tertaut selesai dalam 1 transaksi DB
    IF p_linked_po_ids IS NOT NULL AND array_length(p_linked_po_ids, 1) > 0 THEN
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
                    final_total = GREATEST(final_total, v_total),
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
        'points', v_pt_res
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.nf_clock_in_server(text, text, text, text, double precision, double precision, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_clock_in_server(text, text, text, text, double precision, double precision, text, text, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_clock_out_server(text, double precision, double precision, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_clock_out_server(text, double precision, double precision, text, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_batch_adjust_stock_atomic(jsonb, text, text, text, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_batch_adjust_stock_atomic(jsonb, text, text, text, boolean, text, text) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.nf_pos_commit_transaction(jsonb, jsonb, jsonb, text[], text, text, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_commit_transaction(jsonb, jsonb, jsonb, text[], text, text, boolean, text, text) TO authenticated, service_role;

-- -------------------------------------------------------------------------
-- 9B. Sinkronisasi Akuntansi Piutang Karyawan (Kasbon / Pinjaman vs Cicilan)
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_get_office_cash_summary(
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_tenant text := COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh');
    v_branch text := COALESCE(NULLIF(trim(p_branch_id), ''), 'ALL');
    v_main numeric := 0;
    v_reserve numeric := 0;
    v_emp_rec numeric := 0;
BEGIN
    IF NOT public.nf_is_staff(v_tenant) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat mengakses ringkasan kas.';
    END IF;

    SELECT
        COALESCE(SUM(CASE
            WHEN kind IN ('SETORAN_TOKO', 'DARI_CADANGAN', 'PELUNASAN_PIUTANG') THEN COALESCE(amount, 0)
            WHEN kind IN ('BEBAN_PERUSAHAAN', 'KE_CADANGAN', 'PIUTANG_KARYAWAN') THEN -COALESCE(amount, 0)
            ELSE 0
        END), 0),
        COALESCE(SUM(CASE
            WHEN kind = 'KE_CADANGAN' THEN COALESCE(amount, 0)
            WHEN kind = 'DARI_CADANGAN' THEN -COALESCE(amount, 0)
            ELSE 0
        END), 0),
        COALESCE(SUM(CASE
            WHEN kind = 'PIUTANG_KARYAWAN' THEN COALESCE(amount, 0)
            WHEN kind = 'PELUNASAN_PIUTANG' THEN -COALESCE(amount, 0)
            ELSE 0
        END), 0)
    INTO v_main, v_reserve, v_emp_rec
    FROM public.nf_office_cashbook
    WHERE tenant_id = v_tenant
      AND COALESCE(NULLIF(trim(data->>'status'), ''), 'active') <> 'voided'
      AND (v_branch = 'ALL' OR COALESCE(NULLIF(trim(branch_id), ''), 'cabang-1') = v_branch);

    RETURN jsonb_build_object(
        'branch_filter', v_branch,
        'main_cash', v_main,
        'reserve_cash', v_reserve,
        'employee_receivable', GREATEST(0, v_emp_rec)
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_get_office_cash_summary(text, text) TO authenticated, service_role;

-- -------------------------------------------------------------------------
-- 10. Lengkapi Trigger Push Order & Hapus Fungsi Trigger Mati / Ber-anonKey
-- -------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_enqueue_order_push_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_code text := COALESCE(NULLIF(NEW.order_code, ''), NEW.id);
    v_phone text := public.nf_norm_phone(NEW.customer_phone);
    v_total numeric := COALESCE(NEW.final_total, NEW.estimated_total, 0) + COALESCE(NEW.shipping_fee, 0);
    v_old_chat_len int := 0;
    v_new_chat_len int := 0;
    v_last_msg jsonb;
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
        VALUES (
            NEW.tenant_id,
            'pos',
            '🔔 Order Baru Masuk! #' || v_code,
            COALESCE(NEW.customer_name, 'Pelanggan') || ' • ' || COALESCE(NEW.payment_method, 'QRIS') || ' • Est. Rp ' || to_char(v_total, 'FM999,999,999'),
            NEW.id
        );
        RETURN NEW;
    END IF;

    IF COALESCE(OLD.order_status, '') IS DISTINCT FROM COALESCE(NEW.order_status, '') THEN
        IF NEW.order_status = 'Sedang Ditimbang' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '⚖️ Pesanan Sedang Ditimbang • #' || v_code, 'Kasir NutriFresh sedang memilih & menimbang buah pesanan Anda.', NEW.id);
        ELSIF NEW.order_status = 'Menunggu Pembayaran' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '⚖️ Buah Selesai Ditimbang! #' || v_code, 'Total final Rp ' || to_char(v_total, 'FM999,999,999') || '. Buka aplikasi untuk ACC / Bayar.', NEW.id);
        ELSIF NEW.order_status IN ('Disetujui — Siap Kirim', 'Disetujui — Siap Diambil') THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
            VALUES (NEW.tenant_id, 'pos', '✅ Pelanggan ACC Timbangan! #' || v_code, COALESCE(NEW.customer_name, 'Pelanggan') || ' setuju Rp ' || to_char(v_total, 'FM999,999,999') || '. Klik Serahkan ke Kurir!', NEW.id);
        ELSIF NEW.order_status = 'Menunggu Verifikasi Bayar' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
            VALUES (NEW.tenant_id, 'pos', '💳 Bukti Bayar Masuk! #' || v_code, COALESCE(NEW.customer_name, 'Pelanggan') || ' sudah upload bukti transfer. Cek & serahkan ke kurir!', NEW.id);
        ELSIF NEW.order_status = 'Siap Diambil Kurir' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
            VALUES (NEW.tenant_id, 'staff', '🛵 Paket Siap Diambil Kurir! #' || v_code, COALESCE(NEW.customer_name, 'Pelanggan') || ' • ' || COALESCE(NEW.payment_method, '') || ' Rp ' || to_char(v_total, 'FM999,999,999'), NEW.id);
        ELSIF NEW.order_status = 'Diantar Kurir' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '🛵 Pesanan Sedang Diantar! #' || v_code, 'Kurir ' || COALESCE(NULLIF(NEW.courier_name, ''), 'NutriFresh') || ' sedang menuju alamat Anda.', NEW.id);
        ELSIF NEW.order_status LIKE 'Terkirim%' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
            VALUES (NEW.tenant_id, 'pos', '📦 Kurir Selesai Antar! #' || v_code, COALESCE(NEW.courier_name, 'Kurir') || ' sudah serahkan ke ' || COALESCE(NEW.customer_name, 'Pelanggan') || '. Siap selesaikan nota!', NEW.id);
        ELSIF NEW.order_status = 'Selesai' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '🎉 Pesanan Selesai! #' || v_code, 'Terima kasih telah berbelanja di NutriFresh. Resi digital siap diunduh!', NEW.id);
        ELSIF NEW.order_status IN ('Dibatalkan', 'Dibatalkan (VOID)') THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '❌ Pesanan Dibatalkan • #' || v_code, 'Pesanan a.n ' || COALESCE(NEW.customer_name, 'Pelanggan') || ' telah dibatalkan oleh toko.', NEW.id);
        END IF;
        RETURN NEW;
    END IF;

    IF jsonb_typeof(OLD.order_chat) = 'array' THEN v_old_chat_len := jsonb_array_length(OLD.order_chat); END IF;
    IF jsonb_typeof(NEW.order_chat) = 'array' THEN v_new_chat_len := jsonb_array_length(NEW.order_chat); END IF;
    IF v_new_chat_len > v_old_chat_len THEN
        v_last_msg := NEW.order_chat -> (v_new_chat_len - 1);
        IF COALESCE(v_last_msg ->> 'sender', '') = 'customer' THEN
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, title, body, ref_id)
            VALUES (NEW.tenant_id, 'pos', '💬 Chat dari ' || COALESCE(NEW.customer_name, 'Pelanggan') || ' (#' || v_code || ')', left(COALESCE(v_last_msg ->> 'text', ''), 160), NEW.id);
        ELSE
            INSERT INTO public.nf_push_outbox (tenant_id, target_role, target_phone, title, body, ref_id)
            VALUES (NEW.tenant_id, 'customer', v_phone, '💬 Balasan NutriFresh (#' || v_code || ')', left(COALESCE(v_last_msg ->> 'text', ''), 160), NEW.id);
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

-- Set fixed search_path pada sisa fungsi SECURITY DEFINER agar nol warning
ALTER FUNCTION public.nf_attach_attendance_photo(text, text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_cleanup_old_payment_proofs(integer, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_courier_update_delivery(text, text, text, text, text, text, integer) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_customer_approve_order(text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_export_full_backup() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_get_office_cash_summary(text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_get_public_receipt(text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_get_storage_maintenance_stats(text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_log_client_error(text, text, text, text, text, jsonb) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_member_google_sync(text, text, text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_pos_get_member_details(text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_pos_void_member_tx(text, text, integer, integer, text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_staff_reset_member_pin(text, text, text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_build_member_portal_json(text, text) SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_announcement_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_hr_loan_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_hr_request_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_office_payroll_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_order_pickup_ready_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_parcel_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';
ALTER FUNCTION public.nf_enqueue_schedule_push_trg() SET search_path TO 'public', 'extensions', 'pg_catalog';

-- Hapus fungsi duplikat / mati
DROP FUNCTION IF EXISTS public.nf_enqueue_hr_kasbon_push_trg();
DROP FUNCTION IF EXISTS public.nf_trigger_send_push_webhook();
