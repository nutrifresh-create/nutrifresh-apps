-- Migration v170.1: Fix service_role grants on nf_wa_verifications + Member Full Profile & Verified Phone Change
-- 1. Explicitly GRANT SELECT, INSERT, UPDATE, DELETE on public.nf_wa_verifications to service_role (fixes permission denied in Edge Function!)
-- 2. Upgrade nf_wa_complete_verification to also support verified phone change / verification (payload.action_type = 'change_phone')
-- 3. Add public.nf_member_update_profile_v2 supporting email add/edit, birth_date, salutation, address & PIN

BEGIN;

-- ============================================================================
-- 1. Fix Missing service_role Grants on nf_wa_verifications & Helper RPCs
-- ============================================================================
GRANT SELECT, INSERT, UPDATE, DELETE ON public.nf_wa_verifications TO service_role;
GRANT EXECUTE ON FUNCTION public.nf_wa_hash_pin(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.nf_wa_complete_verification(text, text, text) TO service_role;

-- ============================================================================
-- 2. Upgrade nf_wa_complete_verification to support Verified Phone Change / Self-Verify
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
    v_action_type text;
    v_old_member_id text;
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

    v_action_type := COALESCE(v_rec.payload ->> 'action_type', v_rec.purpose);

    -- Mode khusus: Ganti Nomor WA atau Verifikasi Nomor WA akun member yang sudah login
    IF v_action_type = 'change_phone' THEN
        v_old_member_id := trim(COALESCE(v_rec.payload ->> 'member_id', ''));
        IF v_old_member_id = '' THEN
            UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
            RETURN jsonb_build_object('ok', false, 'reason', 'member_not_found');
        END IF;

        SELECT * INTO v_existing
        FROM public.nf_members
        WHERE tenant_id = v_rec.tenant_id AND id = v_old_member_id
        LIMIT 1
        FOR UPDATE;

        IF NOT FOUND THEN
            UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
            RETURN jsonb_build_object('ok', false, 'reason', 'member_not_found');
        END IF;

        -- Pastikan nomor WA baru tidak sedang dipakai oleh member lain!
        IF EXISTS (
            SELECT 1 FROM public.nf_members m
            WHERE m.tenant_id = v_rec.tenant_id
              AND (m.phone = v_rec.phone OR m.id = v_rec.phone)
              AND m.id <> v_existing.id
        ) THEN
            UPDATE public.nf_wa_verifications SET status = 'expired' WHERE id = v_rec.id;
            RETURN jsonb_build_object('ok', false, 'reason', 'phone_in_use');
        END IF;

        v_member_id := v_existing.id;
        v_name := COALESCE(NULLIF(v_existing.name, ''), 'Pelanggan');
        v_member_code := 'MEM-' || v_rec.phone;
        v_data := COALESCE(v_existing.data, '{}'::jsonb) || jsonb_build_object(
            'phone', v_rec.phone,
            'memberCode', v_member_code,
            'waVerified', true,
            'waVerifiedAt', now()::text
        );

        UPDATE public.nf_members
        SET phone = v_rec.phone,
            member_code = v_member_code,
            data = v_data,
            updated_at = now()
        WHERE id = v_existing.id;

        v_res := public.nf_build_member_portal_json(v_member_id, v_rec.tenant_id);
        v_tok := public.nf_issue_member_session(v_member_id, v_rec.tenant_id);

        UPDATE public.nf_wa_verifications
        SET status = 'verified',
            verified_from_phone = v_sender,
            verified_at = now(),
            member_result = v_res,
            session_token = v_tok
        WHERE id = v_rec.id;

        RETURN jsonb_build_object(
            'ok', true,
            'purpose', 'change_phone',
            'member_name', v_name,
            'phone', v_rec.phone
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

GRANT EXECUTE ON FUNCTION public.nf_wa_complete_verification(text, text, text) TO service_role;

-- ============================================================================
-- 3. Full Member Profile Update RPC v2 (Email Add/Edit, Birth Date, Salutation, Address, PIN)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_member_update_profile_v2(
    p_phone text,
    p_name text,
    p_address text DEFAULT ''::text,
    p_address_note text DEFAULT ''::text,
    p_email text DEFAULT NULL::text,
    p_birth_date text DEFAULT NULL::text,
    p_salutation text DEFAULT NULL::text,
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
    v_auth_email text := public.nf_current_email();
    v_auth text := trim(COALESCE(p_current_pin, ''));
    v_m record;
    v_is_google_owner boolean := false;
    v_has_session boolean := false;
    v_pin_ok boolean := false;
    v_new_hash text;
    v_next_email text;
    v_next_birth text;
    v_next_salutation text;
    v_data jsonb;
BEGIN
    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id
      AND (
          (v_phone <> '' AND (phone = v_phone OR id = v_phone))
          OR (v_auth_email <> '' AND lower(trim(COALESCE(email, ''))) = v_auth_email)
      )
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Data member tidak ditemukan.';
    END IF;

    v_is_google_owner := (v_auth_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_auth_email);
    IF left(v_auth, 4) = 'SES:' THEN
        v_has_session := public.nf_verify_member_session(v_m.id, v_auth, p_tenant_id);
    ELSIF v_auth <> '' AND v_m.pin_hash IS NOT NULL THEN
        v_pin_ok := (extensions.crypt(v_auth, v_m.pin_hash) = v_m.pin_hash);
    END IF;

    IF trim(COALESCE(p_new_pin, '')) <> '' THEN
        IF NOT (v_is_google_owner OR v_pin_ok OR (v_has_session AND (v_m.pin_hash IS NULL OR v_m.pin_hash = ''))) THEN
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

    -- Validasi & update Email Pemulihan bila p_email dikirim (tidak NULL)
    IF p_email IS NOT NULL THEN
        v_next_email := lower(trim(p_email));
        IF v_next_email <> '' THEN
            IF v_next_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
                RAISE EXCEPTION 'INVALID_EMAIL: Format alamat email tidak valid.';
            END IF;
            IF EXISTS (
                SELECT 1 FROM public.nf_members m
                WHERE m.tenant_id = p_tenant_id
                  AND lower(trim(COALESCE(m.email, ''))) = v_next_email
                  AND m.id <> v_m.id
            ) THEN
                RAISE EXCEPTION 'EMAIL_IN_USE: Email ini sudah tertaut ke akun member lain.';
            END IF;
        END IF;
    ELSE
        v_next_email := COALESCE(v_m.email, '');
    END IF;

    -- Tanggal Lahir (opsional, format YYYY-MM-DD)
    IF p_birth_date IS NOT NULL THEN
        v_next_birth := trim(p_birth_date);
        IF v_next_birth <> '' AND v_next_birth !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'INVALID_DATE: Format tanggal lahir tidak valid.';
        END IF;
    ELSE
        v_next_birth := COALESCE(v_m.data ->> 'birthDate', '');
    END IF;

    -- Sapaan (Kak / Ibu / Bapak)
    IF p_salutation IS NOT NULL THEN
        v_next_salutation := left(trim(p_salutation), 20);
    ELSE
        v_next_salutation := COALESCE(v_m.data ->> 'salutation', '');
    END IF;

    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object(
        'name', COALESCE(NULLIF(trim(p_name), ''), v_m.name),
        'email', v_next_email,
        'address', trim(COALESCE(p_address, '')),
        'addressNote', trim(COALESCE(p_address_note, '')),
        'birthDate', v_next_birth,
        'salutation', v_next_salutation
    );

    UPDATE public.nf_members
    SET name = COALESCE(NULLIF(trim(p_name), ''), name),
        email = v_next_email,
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

GRANT EXECUTE ON FUNCTION public.nf_member_update_profile_v2(text, text, text, text, text, text, text, text, text, text) TO anon, authenticated, service_role;

COMMIT;
