-- Migration v170.3: Verified Member Email OTP RPC + emailVerified flag in portal JSON
-- Ensures member emails can only gain `emailVerified: true` after real Supabase Auth Email OTP verification.

BEGIN;

-- 1. Update nf_build_member_portal_json to include emailVerified flag
CREATE OR REPLACE FUNCTION public.nf_build_member_portal_json(
    p_member_id text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_m record;
    v_vouchers jsonb;
    v_ledger jsonb;
    v_rewards jsonb;
    v_settings jsonb;
BEGIN
    SELECT * INTO v_m
    FROM public.nf_members
    WHERE id = p_member_id AND tenant_id = p_tenant_id
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    UPDATE public.nf_member_vouchers
    SET status = 'expired', updated_at = now()
    WHERE tenant_id = p_tenant_id
      AND member_phone = COALESCE(v_m.phone, '')
      AND status = 'active'
      AND expires_at IS NOT NULL
      AND expires_at < now();

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id,
        'voucherCode', voucher_code,
        'rewardId', reward_id,
        'title', title,
        'rewardType', reward_type,
        'discountRp', discount_rp,
        'productId', product_id,
        'productName', product_name,
        'minSpend', min_spend,
        'pointsSpent', points_spent,
        'status', status,
        'expiresAt', expires_at,
        'usedAt', used_at,
        'createdAt', created_at
    ) ORDER BY CASE WHEN status = 'active' THEN 0 ELSE 1 END, created_at DESC), '[]'::jsonb)
    INTO v_vouchers
    FROM public.nf_member_vouchers
    WHERE tenant_id = p_tenant_id
      AND (member_id = v_m.id OR (COALESCE(v_m.phone, '') <> '' AND member_phone = v_m.phone));

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id,
        'deltaPoints', delta_points,
        'balanceBefore', balance_before,
        'balanceAfter', balance_after,
        'entryType', entry_type,
        'refId', ref_id,
        'note', note,
        'createdAt', created_at
    ) ORDER BY created_at DESC), '[]'::jsonb)
    INTO v_ledger
    FROM (
        SELECT * FROM public.nf_point_ledger
        WHERE tenant_id = p_tenant_id
          AND (member_id = v_m.id OR (COALESCE(v_m.phone, '') <> '' AND member_phone = v_m.phone))
        ORDER BY created_at DESC
        LIMIT 50
    ) sub_l;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id,
        'title', title,
        'description', description,
        'rewardType', reward_type,
        'pointsCost', points_cost,
        'discountRp', discount_rp,
        'productId', product_id,
        'productName', product_name,
        'minSpend', min_spend,
        'validDays', valid_days,
        'active', active
    ) ORDER BY points_cost ASC, title ASC), '[]'::jsonb)
    INTO v_rewards
    FROM public.nf_point_rewards
    WHERE tenant_id = p_tenant_id AND active = true;

    SELECT COALESCE(data, '{}'::jsonb) INTO v_settings
    FROM public.nf_settings
    WHERE id = 'store_settings'
    LIMIT 1;

    RETURN jsonb_build_object(
        'member', jsonb_build_object(
            'id', v_m.id,
            'phone', COALESCE(v_m.phone, ''),
            'memberCode', COALESCE(NULLIF(v_m.member_code, ''), 'MEM-' || COALESCE(NULLIF(v_m.phone, ''), v_m.id)),
            'name', COALESCE(v_m.name, 'Member NutriFresh'),
            'email', COALESCE(v_m.email, ''),
            'emailVerified', COALESCE((v_m.data ->> 'emailVerified')::boolean, false),
            'address', COALESCE(v_m.address, v_m.data ->> 'address', ''),
            'addressNote', COALESCE(v_m.address_note, v_m.data ->> 'addressNote', ''),
            'birthDate', COALESCE(v_m.data ->> 'birthDate', ''),
            'salutation', COALESCE(v_m.data ->> 'salutation', ''),
            'waVerified', COALESCE((v_m.data ->> 'waVerified')::boolean, false),
            'savedAddresses', COALESCE(v_m.data -> 'savedAddresses', '[]'::jsonb),
            'points', COALESCE(v_m.points, 0),
            'visits', COALESCE(v_m.visits, 0),
            'totalSpend', COALESCE(v_m.total_spend, 0),
            'tier', COALESCE(NULLIF(v_m.tier, ''), public.nf_calc_member_tier(COALESCE(v_m.total_spend, 0))),
            'hasPin', (v_m.pin_hash IS NOT NULL AND v_m.pin_hash <> ''),
            'joined', COALESCE(v_m.data ->> 'joined', v_m.created_at::text, v_m.updated_at::text, now()::text)
        ),
        'vouchers', v_vouchers,
        'ledger', v_ledger,
        'rewards', v_rewards,
        'pointConfig', jsonb_build_object(
            'enabled', COALESCE((v_settings ->> 'pointsEnabled')::boolean, true),
            'rpPerPoint', COALESCE((v_settings ->> 'pointsRpPerPoint')::integer, 1000),
            'redeemUnitPoints', COALESCE((v_settings ->> 'pointsRedeemUnit')::integer, 50),
            'redeemUnitRp', COALESCE((v_settings ->> 'pointsRedeemRp')::integer, 1000),
            'maxRedeemPercent', COALESCE((v_settings ->> 'pointsMaxRedeemPercent')::integer, 50)
        )
    );
END;
$function$;

-- 2. Cryptographically Verified Email Binding RPC (requires active Supabase Auth Email OTP JWT + member session)
CREATE OR REPLACE FUNCTION public.nf_member_verify_and_set_email(
    p_phone text,
    p_session_token text DEFAULT ''::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_phone text := public.nf_norm_phone(p_phone);
    v_auth_email text := lower(trim(COALESCE(public.nf_current_email(), '')));
    v_tok text := trim(COALESCE(p_session_token, ''));
    v_m record;
    v_ses_ok boolean := false;
    v_same_owner boolean := false;
    v_data jsonb;
BEGIN
    IF v_auth_email = '' OR v_auth_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RAISE EXCEPTION 'UNAUTHORIZED_EMAIL: Verifikasi kode OTP email diperlukan terlebih dahulu.';
    END IF;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id
      AND (
          (v_phone <> '' AND (phone = v_phone OR id = v_phone))
          OR lower(trim(COALESCE(email, ''))) = v_auth_email
      )
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Data member tidak ditemukan.';
    END IF;

    IF v_tok <> '' THEN
        IF left(v_tok, 4) <> 'SES:' THEN
            v_tok := 'SES:' || v_tok;
        END IF;
        v_ses_ok := public.nf_verify_member_session(v_m.id, v_tok, p_tenant_id);
    END IF;
    v_same_owner := (lower(trim(COALESCE(v_m.email, ''))) = v_auth_email);

    IF NOT (v_ses_ok OR v_same_owner) THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Sesi member tidak valid. Silakan masuk ulang lalu coba lagi.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.nf_members m
        WHERE m.tenant_id = p_tenant_id
          AND lower(trim(COALESCE(m.email, ''))) = v_auth_email
          AND m.id <> v_m.id
    ) THEN
        RAISE EXCEPTION 'EMAIL_IN_USE: Email ini sudah tertaut ke akun member lain.';
    END IF;

    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object(
        'email', v_auth_email,
        'emailVerified', true,
        'emailVerifiedAt', now()::text
    );

    UPDATE public.nf_members
    SET email = v_auth_email,
        data = v_data,
        updated_at = now()
    WHERE id = v_m.id;

    RETURN public.nf_build_member_portal_json(v_m.id, p_tenant_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_member_verify_and_set_email(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_member_verify_and_set_email(text, text, text) TO authenticated, service_role;

COMMIT;
