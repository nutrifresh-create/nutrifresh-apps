-- Migration v170.0: Reverse WhatsApp Verification (Meta Cloud API) & Strict Indo Phone Validation
-- 1. Strict Indonesian mobile phone validator (blocks fake repeated/sequential numbers)
-- 2. Harden nf_member_register_pin (enforce valid phone + enforce WA verification when waVerifyEnabled=true)
-- 3. Private nf_wa_verifications table (RLS enabled, zero anon/authenticated access)
-- 4. Service-role-only RPCs: nf_wa_hash_pin & nf_wa_complete_verification (register / claim member / reset PIN)

BEGIN;

-- ============================================================================
-- 1. Strict Indonesian Mobile Number Validator
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_is_valid_indo_phone(p_raw text)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v text := public.nf_norm_phone(p_raw);
    local_part text;
BEGIN
    IF v IS NULL OR v = '' THEN
        RETURN false;
    END IF;
    -- Format internasional HP Indonesia: 628[1-9] + 7..11 digit (total 11..15 digit = 08xx 10..14 digit)
    IF v !~ '^628[1-9][0-9]{7,11}$' THEN
        RETURN false;
    END IF;
    local_part := substr(v, 3); -- mulai dari 8...
    -- Tolak 7 atau lebih digit sama berurutan (mis. 08111111111, 08888888888, 08000000000)
    IF local_part ~ '([0-9])\1{6,}' THEN
        RETURN false;
    END IF;
    -- Tolak pola angka berurutan palsu (mis. 081234567890, 08987654321)
    IF local_part LIKE '%12345678%'
       OR local_part LIKE '%23456789%'
       OR local_part LIKE '%87654321%'
       OR local_part LIKE '%98765432%'
       OR local_part LIKE '%01234567%' THEN
        RETURN false;
    END IF;
    RETURN true;
END;
$$;

GRANT EXECUTE ON FUNCTION public.nf_is_valid_indo_phone(text) TO anon, authenticated, service_role;

-- ============================================================================
-- 2. Harden nf_member_register_pin (Phone Filter + Server-Side WA Verify Gate)
-- ============================================================================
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
    v_settings jsonb;
    v_wa_verify_on boolean := false;
    v_wa_bot text := '';
    v_existing record;
    v_hash text;
    v_code text;
    v_data jsonb;
    v_res jsonb;
    v_tok text;
BEGIN
    IF NOT public.nf_is_valid_indo_phone(p_phone) THEN
        RAISE EXCEPTION 'INVALID_PHONE: Nomor WhatsApp tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).';
    END IF;
    IF length(v_name) < 2 THEN
        RAISE EXCEPTION 'INVALID_NAME: Nama lengkap wajib diisi.';
    END IF;
    IF v_pin !~ '^[0-9]{6}$' THEN
        RAISE EXCEPTION 'INVALID_PIN: PIN harus tepat 6 digit angka (contoh: 123456).';
    END IF;

    -- Server-side gate: saat Reverse WA Verification aktif di store_settings,
    -- pendaftaran langsung tanpa verifikasi WhatsApp ditolak bahkan jika API dipanggil manual.
    SELECT data INTO v_settings
    FROM public.nf_settings
    WHERE tenant_id = p_tenant_id AND id = 'store_settings'
    LIMIT 1;

    v_wa_verify_on := COALESCE((v_settings ->> 'waVerifyEnabled')::boolean, false);
    v_wa_bot := public.nf_norm_phone(COALESCE(v_settings ->> 'waVerifyBotPhone', ''));
    IF v_wa_verify_on AND length(v_wa_bot) >= 10 THEN
        RAISE EXCEPTION 'WA_VERIFY_REQUIRED: Pendaftaran wajib melalui verifikasi WhatsApp agar nomor Anda terkonfirmasi aktif.';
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

-- ============================================================================
-- 3. Private Table: public.nf_wa_verifications (RLS Enabled, ZERO Public Access)
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.nf_wa_verifications (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    purpose text NOT NULL CHECK (purpose IN ('register', 'reset_pin')),
    phone text NOT NULL,
    code text NOT NULL UNIQUE,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    poll_secret_hash text NOT NULL,
    status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'consumed', 'mismatch', 'expired')),
    verified_from_phone text,
    member_result jsonb,
    session_token text,
    expires_at timestamptz NOT NULL DEFAULT (now() + interval '10 minutes'),
    verified_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_nf_wa_verif_phone_created
    ON public.nf_wa_verifications (tenant_id, phone, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_nf_wa_verif_code_pending
    ON public.nf_wa_verifications (code)
    WHERE status = 'pending';

ALTER TABLE public.nf_wa_verifications ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- 4. Service-Role-Only Helper: Bcrypt PIN Hasher (Matches nf_member_login_pin)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_wa_hash_pin(p_pin text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role text := COALESCE(current_setting('request.jwt.claim.role', true), '');
BEGIN
    IF v_role <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin', 'service_role') THEN
        RAISE EXCEPTION 'FORBIDDEN: service_role required.';
    END IF;
    IF trim(COALESCE(p_pin, '')) !~ '^[0-9]{6}$' THEN
        RAISE EXCEPTION 'INVALID_PIN: PIN harus tepat 6 digit angka.';
    END IF;
    RETURN extensions.crypt(trim(p_pin), extensions.gen_salt('bf'));
END;
$$;

-- ============================================================================
-- 5. Service-Role-Only Atomic Completion RPC (Called by Meta Webhook Only!)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_wa_complete_verification(
    p_code text,
    p_sender_phone text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role text := COALESCE(current_setting('request.jwt.claim.role', true), '');
    v_code text := upper(trim(COALESCE(p_code, '')));
    v_sender text := public.nf_norm_phone(p_sender_phone);
    v_rec public.nf_wa_verifications%ROWTYPE;
    v_existing public.nf_members%ROWTYPE;
    v_pin_hash text;
    v_name text;
    v_email text;
    v_address text;
    v_address_note text;
    v_member_code text;
    v_member_id text;
    v_data jsonb;
    v_res jsonb;
    v_tok text;
BEGIN
    IF v_role <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin', 'service_role') THEN
        RAISE EXCEPTION 'FORBIDDEN: Hanya webhook WhatsApp server yang diizinkan menyelesaikan verifikasi.';
    END IF;

    IF v_code = '' OR length(v_sender) < 10 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'invalid_input');
    END IF;

    SELECT * INTO v_rec
    FROM public.nf_wa_verifications
    WHERE code = v_code
      AND tenant_id = COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh')
      AND status = 'pending'
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'not_found');
    END IF;

    IF v_rec.expires_at < now() THEN
        UPDATE public.nf_wa_verifications
        SET status = 'expired'
        WHERE id = v_rec.id;
        RETURN jsonb_build_object('ok', false, 'reason', 'expired');
    END IF;

    -- Wajib cocok 100% dengan nomor WhatsApp ASLI pengirim dari server Meta!
    IF v_sender <> v_rec.phone THEN
        UPDATE public.nf_wa_verifications
        SET status = 'mismatch',
            verified_from_phone = v_sender
        WHERE id = v_rec.id;
        RETURN jsonb_build_object(
            'ok', false,
            'reason', 'phone_mismatch',
            'expected_phone', v_rec.phone,
            'sender_phone', v_sender
        );
    END IF;

    v_pin_hash := COALESCE(v_rec.payload ->> 'pin_hash', '');
    IF v_pin_hash = '' THEN
        UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
        RETURN jsonb_build_object('ok', false, 'reason', 'missing_pin');
    END IF;

    IF v_rec.purpose = 'register' THEN
        v_name := trim(COALESCE(v_rec.payload ->> 'name', 'Pelanggan'));
        v_email := lower(trim(COALESCE(v_rec.payload ->> 'email', '')));
        v_address := trim(COALESCE(v_rec.payload ->> 'address', ''));
        v_address_note := trim(COALESCE(v_rec.payload ->> 'address_note', ''));
        v_member_code := 'MEM-' || v_rec.phone;

        IF v_email <> '' AND EXISTS (
            SELECT 1 FROM public.nf_members m
            WHERE m.tenant_id = v_rec.tenant_id
              AND lower(trim(COALESCE(m.email, ''))) = v_email
              AND m.phone <> v_rec.phone
              AND m.id <> v_rec.phone
        ) THEN
            v_email := '';
        END IF;

        SELECT * INTO v_existing
        FROM public.nf_members
        WHERE tenant_id = v_rec.tenant_id AND (phone = v_rec.phone OR id = v_rec.phone)
        LIMIT 1
        FOR UPDATE;

        IF FOUND THEN
            IF v_existing.pin_hash IS NOT NULL AND v_existing.pin_hash <> '' THEN
                UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
                RETURN jsonb_build_object('ok', false, 'reason', 'already_registered');
            END IF;

            v_member_id := v_existing.id;
            v_data := COALESCE(v_existing.data, '{}'::jsonb) || jsonb_build_object(
                'id', v_existing.id,
                'phone', v_rec.phone,
                'name', v_name,
                'address', COALESCE(NULLIF(v_address, ''), v_existing.address, ''),
                'addressNote', COALESCE(NULLIF(v_address_note, ''), v_existing.address_note, ''),
                'email', COALESCE(NULLIF(v_email, ''), v_existing.email, ''),
                'memberCode', v_member_code,
                'tier', public.nf_calc_member_tier(COALESCE(v_existing.total_spend, 0)),
                'waVerified', true,
                'waVerifiedAt', now()::text
            );

            UPDATE public.nf_members
            SET phone = v_rec.phone,
                name = v_name,
                email = COALESCE(NULLIF(v_email, ''), email),
                address = COALESCE(NULLIF(v_address, ''), address),
                address_note = COALESCE(NULLIF(v_address_note, ''), address_note),
                member_code = v_member_code,
                pin_hash = v_pin_hash,
                pin_updated_at = now(),
                tier = public.nf_calc_member_tier(COALESCE(total_spend, 0)),
                data = v_data,
                updated_at = now()
            WHERE id = v_existing.id;
        ELSE
            v_member_id := v_rec.phone;
            v_data := jsonb_build_object(
                'id', v_rec.phone,
                'phone', v_rec.phone,
                'name', v_name,
                'address', v_address,
                'addressNote', v_address_note,
                'email', v_email,
                'memberCode', v_member_code,
                'points', 0,
                'visits', 0,
                'totalSpend', 0,
                'tier', 'Fresh',
                'joined', now()::text,
                'waVerified', true,
                'waVerifiedAt', now()::text
            );

            INSERT INTO public.nf_members (
                id, tenant_id, phone, email, name, address, address_note, member_code,
                pin_hash, pin_updated_at, points, visits, total_spend, tier, is_active, data, updated_at
            ) VALUES (
                v_rec.phone, v_rec.tenant_id, v_rec.phone, v_email, v_name, v_address, v_address_note,
                v_member_code, v_pin_hash, now(), 0, 0, 0, 'Fresh', true, v_data, now()
            );
        END IF;

        v_res := public.nf_build_member_portal_json(v_member_id, v_rec.tenant_id);
        v_tok := public.nf_issue_member_session(v_member_id, v_rec.tenant_id);

    ELSIF v_rec.purpose = 'reset_pin' THEN
        SELECT * INTO v_existing
        FROM public.nf_members
        WHERE tenant_id = v_rec.tenant_id AND (phone = v_rec.phone OR id = v_rec.phone)
        LIMIT 1
        FOR UPDATE;

        IF NOT FOUND THEN
            UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
            RETURN jsonb_build_object('ok', false, 'reason', 'member_not_found');
        END IF;

        v_member_id := v_existing.id;
        v_name := COALESCE(NULLIF(v_existing.name, ''), 'Pelanggan');
        v_data := COALESCE(v_existing.data, '{}'::jsonb) || jsonb_build_object(
            'waVerified', true,
            'waVerifiedAt', now()::text
        );

        UPDATE public.nf_members
        SET pin_hash = v_pin_hash,
            pin_updated_at = now(),
            data = v_data,
            updated_at = now()
        WHERE id = v_existing.id;

        -- Reset penghitung gagal PIN bila ada agar pengguna bisa langsung masuk.
        BEGIN
            DELETE FROM public.nf_member_login_attempts
            WHERE tenant_id = v_rec.tenant_id AND phone = v_rec.phone;
        EXCEPTION WHEN undefined_table THEN
            NULL;
        END;

        v_res := public.nf_build_member_portal_json(v_member_id, v_rec.tenant_id);
        v_tok := public.nf_issue_member_session(v_member_id, v_rec.tenant_id);
    ELSE
        RETURN jsonb_build_object('ok', false, 'reason', 'unknown_purpose');
    END IF;

    UPDATE public.nf_wa_verifications
    SET status = 'verified',
        verified_from_phone = v_sender,
        verified_at = now(),
        member_result = v_res,
        session_token = v_tok
    WHERE id = v_rec.id;

    RETURN jsonb_build_object(
        'ok', true,
        'purpose', v_rec.purpose,
        'member_name', v_name,
        'phone', v_rec.phone
    );
END;
$$;

COMMIT;
