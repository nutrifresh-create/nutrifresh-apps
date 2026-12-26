-- Migration v169.0: Total Audit Security Hardening, RLS Lockdown & Atomic RPC Fixes
-- Covers:
--  1. nf_stock_logs: Enable RLS + revoke TRUNCATE/TRIGGER/REFERENCES from anon/authenticated
--  2. nf_inventory & nf_branch_inventory: Block anon HPP (cost) leak while keeping nf_inventory_public working
--  3. nf_order_reviews: Drop public WA-leaking SELECT policy; enforce server-derived product_names in nf_submit_order_review
--  4. nf_attendance: Block direct client INSERT/UPDATE bypass; restrict SELECT to own rows or HR/Owner
--  5. nf_settings: Allow per-branch active_shift_state__% + allow HR admin updates on store_settings
--  6. Revoke anon/PUBLIC execute on 3 SECURITY DEFINER stock-transfer RPCs
--  7. Fix nf_member_login_pin: ALWAYS record failed PIN attempt (close brute-force bypass when p_soft_error=false)
--  8. Fix nf_get_stock_card: Query nf_stock_logs (+ legacy nf_stock_movements) so POS Stock Card shows live movements
--  9. Fix nf_customer_cancel_order: Block cancel during 'Sedang Ditimbang'; allow 'PO Menunggu Konfirmasi' + sync nf_parcel_orders
-- 10. Fix nf_submit_online_order: Reject supplies/0-price, apply branch price_override/promo_price, check stock, fail loudly on invalid promo + per-phone promo limit
-- 11. Fix nf_submit_parcel_order: Upgrade receiptToken to 16-char CSPRNG + sanitize client item JSON
-- 12. Fix nf_clock_in_server & nf_clock_out_server: Parse branches JSON array cleanly (Branch 2+ geofence) + match 'siang' shift (Magang Siang)
-- 13. Fix nf_get_office_cash_summary: Include 'KELUAR'/'PRIVE'/'PRIVE_OWNER' (fixes Prive bridge) & 'KULAKAN_STOK' cash outflow without P&L double-count
-- 14. Fix nf_pos_commit_transaction: Prevent double-counting shippingFee on nf_online_orders.final_total + skip synthetic PO-/ONGKIR- deductions
-- 15. Add atomic RPCs: nf_pos_void_transaction_atomic & nf_pos_settle_piutang_atomic & nf_get_public_store_settings

BEGIN;

-- ============================================================================
-- 1. nf_stock_logs: Enable RLS & Revoke Dangerous Privileges (Advisor 0013)
-- ============================================================================
REVOKE TRUNCATE, TRIGGER, REFERENCES, DELETE, UPDATE ON public.nf_stock_logs FROM anon, authenticated;
REVOKE INSERT, SELECT ON public.nf_stock_logs FROM anon;

ALTER TABLE public.nf_stock_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS stock_logs_staff_select ON public.nf_stock_logs;
CREATE POLICY stock_logs_staff_select ON public.nf_stock_logs
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

DROP POLICY IF EXISTS stock_logs_owner_all ON public.nf_stock_logs;
CREATE POLICY stock_logs_owner_all ON public.nf_stock_logs
    FOR ALL TO authenticated
    USING ((SELECT public.nf_is_owner(tenant_id)))
    WITH CHECK ((SELECT public.nf_is_owner(tenant_id)));

-- ============================================================================
-- 2. nf_inventory & nf_branch_inventory: Stop Public HPP (cost) Leak
-- ============================================================================
-- Ensure nf_inventory_public strips sensitive fields (cost, juiceRecipe) and is readable by anon/authenticated
CREATE OR REPLACE VIEW public.nf_inventory_public AS
SELECT
    id,
    tenant_id,
    branch_id,
    name,
    category,
    unit,
    barcode,
    price,
    stock,
    min_stock,
    active,
    img_url,
    ((COALESCE(data, '{}'::jsonb) - 'cost'::text) - 'juiceRecipe'::text) AS data,
    updated_at
FROM public.nf_inventory
WHERE active IS DISTINCT FROM false
  AND COALESCE(category, '') NOT ILIKE '%Bahan & Perlengkapan%';

GRANT SELECT ON public.nf_inventory_public TO anon, authenticated;

-- Restrict base nf_inventory table to authenticated staff ONLY (eliminates anon HPP dump!)
DROP POLICY IF EXISTS inv_public_select ON public.nf_inventory;
CREATE POLICY inv_staff_select ON public.nf_inventory
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

-- Column-level restriction on nf_branch_inventory for anon: NEVER expose cost or raw data JSONB
REVOKE SELECT ON public.nf_branch_inventory FROM anon;
GRANT SELECT (tenant_id, branch_id, product_id, stock, min_stock, price_override, promo_price, active, updated_at)
    ON public.nf_branch_inventory TO anon;

-- ============================================================================
-- 3. nf_order_reviews: Close Public Customer WA Number Leak & Server-Derive Products
-- ============================================================================
DROP POLICY IF EXISTS nf_order_reviews_public_read ON public.nf_order_reviews;
CREATE POLICY nf_order_reviews_staff_read ON public.nf_order_reviews
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

CREATE OR REPLACE FUNCTION public.nf_submit_order_review(
    p_order_code text,
    p_receipt_token text,
    p_rating integer,
    p_tags text[] DEFAULT '{}'::text[],
    p_comment text DEFAULT ''::text,
    p_product_names text[] DEFAULT '{}'::text[],
    p_reviewer_name text DEFAULT 'Pelanggan'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_code text := trim(COALESCE(p_order_code, ''));
    v_tok text := upper(trim(COALESCE(p_receipt_token, '')));
    v_rating integer := LEAST(GREATEST(COALESCE(p_rating, 5), 1), 5);
    v_comment text := left(trim(COALESCE(p_comment, '')), 500);
    v_reviewer text := left(COALESCE(NULLIF(trim(p_reviewer_name), ''), 'Pelanggan'), 80);
    v_tags text[] := COALESCE(p_tags, '{}'::text[]);
    v_prods text[] := '{}'::text[];
    v_row public.nf_online_orders%ROWTYPE;
    v_member public.nf_members%ROWTYPE;
    v_rev_id text;
    v_bonus integer := 0;
    v_before numeric := 0;
    v_after numeric := 0;
    v_lid text;
BEGIN
    IF v_code = '' OR v_tok = '' THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Kode pesanan dan token keamanan wajib diisi.');
    END IF;

    SELECT * INTO v_row
    FROM public.nf_online_orders o
    WHERE o.tenant_id = p_tenant_id
      AND (upper(o.order_code) = upper(v_code) OR upper(o.id) = upper(v_code))
      AND upper(trim(COALESCE(o.receipt_token, o.data->>'receiptToken', ''))) = v_tok
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Pesanan tidak ditemukan atau token keamanan tidak valid.');
    END IF;

    IF COALESCE(v_row.order_status, '') <> 'Selesai' THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Ulasan hanya dapat dikirim setelah pesanan selesai.');
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.nf_order_reviews r
        WHERE r.tenant_id = p_tenant_id
          AND upper(r.order_code) = upper(COALESCE(NULLIF(v_row.order_code, ''), v_row.id))
    ) THEN
        RETURN jsonb_build_object('ok', true, 'already_submitted', true, 'bonus_points', 0);
    END IF;

    -- Security fix: Derive product_names strictly from actual purchased items on the order!
    IF v_row.items IS NOT NULL AND jsonb_typeof(v_row.items) = 'array' THEN
        SELECT COALESCE(array_agg(DISTINCT left(trim(elem->>'name'), 100)), '{}'::text[])
        INTO v_prods
        FROM jsonb_array_elements(v_row.items) elem
        WHERE trim(COALESCE(elem->>'name', '')) <> '';
    END IF;
    IF array_length(v_prods, 1) IS NULL THEN
        v_prods := '{}'::text[];
    ELSIF array_length(v_prods, 1) > 30 THEN
        v_prods := v_prods[1:30];
    END IF;

    IF array_length(v_tags, 1) > 10 THEN
        v_tags := v_tags[1:10];
    END IF;

    v_rev_id := 'REV-' || upper(encode(extensions.gen_random_bytes(5), 'hex'));

    IF COALESCE(v_row.member_id, '') <> '' AND to_regclass('public.nf_members') IS NOT NULL THEN
        SELECT * INTO v_member
        FROM public.nf_members m
        WHERE m.tenant_id = p_tenant_id AND m.id = v_row.member_id
        LIMIT 1
        FOR UPDATE;

        IF FOUND THEN
            v_bonus := 5;
            v_before := COALESCE(v_member.points, 0);
            v_after := v_before + v_bonus;

            UPDATE public.nf_members
            SET points = v_after,
                data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('points', v_after),
                updated_at = now()
            WHERE id = v_member.id AND tenant_id = p_tenant_id;

            IF to_regclass('public.nf_point_ledger') IS NOT NULL THEN
                v_lid := 'PTS-REV-' || upper(encode(extensions.gen_random_bytes(4), 'hex'));
                INSERT INTO public.nf_point_ledger (
                    id, tenant_id, member_id, member_phone, delta_points,
                    balance_before, balance_after, entry_type, ref_id, note, actor
                ) VALUES (
                    v_lid, p_tenant_id, v_member.id, COALESCE(v_member.phone, ''), v_bonus,
                    v_before, v_after, 'review_bonus',
                    COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
                    'Bonus ulasan pesanan ' || COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
                    v_reviewer
                );
            END IF;
        END IF;
    END IF;

    INSERT INTO public.nf_order_reviews (
        id, tenant_id, order_code, rating, tags, comment,
        product_names, reviewer_name, member_id, bonus_points
    ) VALUES (
        v_rev_id, p_tenant_id, COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
        v_rating, v_tags, v_comment,
        v_prods, v_reviewer, v_row.member_id, v_bonus
    );

    RETURN jsonb_build_object(
        'ok', true,
        'review_id', v_rev_id,
        'bonus_points', v_bonus
    );
END;
$function$;

-- ============================================================================
-- 4. nf_attendance RLS: Prevent Direct GPS Bypass & Cross-Employee Privacy Leak
-- ============================================================================
DROP POLICY IF EXISTS att_staff_sel ON public.nf_attendance;
DROP POLICY IF EXISTS att_staff_ins ON public.nf_attendance;
DROP POLICY IF EXISTS att_staff_upd ON public.nf_attendance;
DROP POLICY IF EXISTS att_owner_hr_ins ON public.nf_attendance;
DROP POLICY IF EXISTS att_owner_hr_upd ON public.nf_attendance;

CREATE POLICY att_staff_sel ON public.nf_attendance
    FOR SELECT TO authenticated
    USING (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_s2_is_hr_admin(tenant_id))
        OR employee_id = (SELECT public.nf_s2_caller_employee_id(tenant_id))
    );

-- Regular staff MUST clock in/out via nf_clock_in_server / nf_clock_out_server (SECURITY DEFINER).
-- Only Owner or HR Admin can manually insert/edit attendance corrections.
CREATE POLICY att_owner_hr_ins ON public.nf_attendance
    FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_s2_is_hr_admin(tenant_id))
    );

CREATE POLICY att_owner_hr_upd ON public.nf_attendance
    FOR UPDATE TO authenticated
    USING (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_s2_is_hr_admin(tenant_id))
    )
    WITH CHECK (
        (SELECT public.nf_is_owner(tenant_id))
        OR (SELECT public.nf_s2_is_hr_admin(tenant_id))
    );

-- ============================================================================
-- 5. nf_settings: Per-Branch Active Shift State & HR Settings Permission
-- ============================================================================
DROP POLICY IF EXISTS set_staff_operational ON public.nf_settings;
CREATE POLICY set_staff_operational ON public.nf_settings
    FOR ALL TO authenticated
    USING (
        (SELECT public.nf_is_staff(tenant_id))
        AND (id = 'active_shift_state' OR id LIKE 'active_shift_state__%')
    )
    WITH CHECK (
        (SELECT public.nf_is_staff(tenant_id))
        AND (id = 'active_shift_state' OR id LIKE 'active_shift_state__%')
    );

DROP POLICY IF EXISTS set_hr_store_settings ON public.nf_settings;
CREATE POLICY set_hr_store_settings ON public.nf_settings
    FOR UPDATE TO authenticated
    USING (
        (SELECT public.nf_s2_is_hr_admin(tenant_id))
        AND id = 'store_settings'
    )
    WITH CHECK (
        (SELECT public.nf_s2_is_hr_admin(tenant_id))
        AND id = 'store_settings'
    );

-- Sanitized public store settings RPC (omits ownerEmail, customRoles, shift/HR internals)
CREATE OR REPLACE FUNCTION public.nf_get_public_store_settings(
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
    SELECT COALESCE(
        (data
            - 'ownerEmail'
            - 'customRoles'
            - 'shift1Start'
            - 'shift1End'
            - 'shift2Start'
            - 'shift2End'
            - 'lateToleranceMinutes'
            - 'storeRadiusMeters'
            - 'memberWaTemplate'
        ),
        '{}'::jsonb
    )
    FROM public.nf_settings
    WHERE tenant_id = COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh')
      AND id = 'store_settings'
    LIMIT 1;
$function$;
GRANT EXECUTE ON FUNCTION public.nf_get_public_store_settings(text) TO anon, authenticated;

-- ============================================================================
-- 6. Revoke anon/PUBLIC execute on Stock Transfer SECURITY DEFINER RPCs
-- ============================================================================
REVOKE EXECUTE ON FUNCTION public.nf_create_stock_transfer(text, text, text, jsonb, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_create_stock_transfer(text, text, text, jsonb, text, text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_cancel_stock_transfer(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_cancel_stock_transfer(text, text, text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_receive_stock_transfer(text, jsonb, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_receive_stock_transfer(text, jsonb, text, text, text) TO authenticated;

-- ============================================================================
-- 7. Fix nf_member_login_pin: NEVER Skip Rate-Limit Recording (Closes Brute-Force!)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_member_login_pin(
    p_phone text,
    p_pin text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_soft_error boolean DEFAULT true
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
        RETURN jsonb_build_object('ok', false, 'error', 'INVALID_PHONE: Nomor WhatsApp tidak valid.');
    END IF;

    v_lock_key := 'mem:' || COALESCE(NULLIF(trim(p_tenant_id), ''), 'nutrifresh') || ':' || v_phone;
    v_locked := public.nf_check_pin_lock(v_lock_key);
    IF v_locked IS NOT NULL THEN
        RETURN jsonb_build_object('ok', false, 'error', 'PIN_LOCKED: Terlalu banyak percobaan PIN salah. Tunggu 15 menit.');
    END IF;

    SELECT * INTO v_m
    FROM public.nf_members
    WHERE tenant_id = p_tenant_id AND (phone = v_phone OR id = v_phone)
    LIMIT 1;

    IF NOT FOUND THEN
        -- Record failed lookup too to deter phone enumeration/brute-force
        PERFORM public.nf_record_pin_result(v_lock_key, false);
        RETURN jsonb_build_object('ok', false, 'error', 'NOT_FOUND: Nomor WhatsApp belum terdaftar. Silakan pilih tab Daftar Baru.');
    END IF;

    IF v_m.pin_hash IS NULL OR v_m.pin_hash = '' THEN
        RETURN jsonb_build_object('ok', false, 'error', 'NO_PIN_SET: Nomor WA Anda sudah punya data di kasir, namun belum membuat PIN 6 digit. Silakan pilih tab Daftar Baru memakai nomor ini untuk membuat PIN (poin lama Anda tetap aman!).');
    END IF;

    IF extensions.crypt(v_pin, v_m.pin_hash) <> v_m.pin_hash THEN
        -- ALWAYS record failed attempt & return soft JSON so transaction commits the lockout counter!
        PERFORM public.nf_record_pin_result(v_lock_key, false);
        RETURN jsonb_build_object('ok', false, 'error', 'WRONG_PIN: PIN 6 digit salah. Coba lagi atau klik Lupa PIN.');
    END IF;

    PERFORM public.nf_record_pin_result(v_lock_key, true);
    v_res := public.nf_build_member_portal_json(v_m.id, p_tenant_id);
    v_tok := public.nf_issue_member_session(v_m.id, p_tenant_id);
    RETURN v_res || jsonb_build_object('sessionToken', v_tok);
END;
$function$;

-- ============================================================================
-- 8. Fix nf_get_stock_card: Query Live nf_stock_logs (+ Legacy nf_stock_movements)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_get_stock_card(
    p_product_id text,
    p_limit integer DEFAULT 100,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_rows JSONB;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melihat Kartu Stok.';
    END IF;

    SELECT COALESCE(jsonb_agg(row_obj ORDER BY created_at DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT created_at, row_obj FROM (
            SELECT
                l.created_at,
                jsonb_build_object(
                    'id', l.id::text,
                    'created_at', l.created_at,
                    'branch_id', COALESCE(l.branch_id, 'cabang-1'),
                    'product_id', l.product_id,
                    'product_name', l.product_name,
                    'stock_before', l.stock_before,
                    'delta_qty', l.delta_qty,
                    'stock_after', l.stock_after,
                    'unit_cost_before', COALESCE(l.cost_after, 0),
                    'unit_cost_after', COALESCE(l.cost_after, 0),
                    'reason', l.reason,
                    'ref_id', l.ref_id,
                    'actor', l.actor
                ) AS row_obj
            FROM public.nf_stock_logs l
            WHERE l.tenant_id = p_tenant_id AND l.product_id = p_product_id
            UNION ALL
            SELECT
                m.created_at,
                jsonb_build_object(
                    'id', 'LEG-' || m.id::text,
                    'created_at', m.created_at,
                    'branch_id', 'cabang-1',
                    'product_id', m.product_id,
                    'product_name', m.product_name,
                    'stock_before', m.stock_before,
                    'delta_qty', m.delta_qty,
                    'stock_after', m.stock_after,
                    'unit_cost_before', m.unit_cost_before,
                    'unit_cost_after', m.unit_cost_after,
                    'reason', m.reason,
                    'ref_id', m.ref_id,
                    'actor', m.actor
                ) AS row_obj
            FROM public.nf_stock_movements m
            WHERE m.tenant_id = p_tenant_id AND m.product_id = p_product_id
        ) combined
        ORDER BY created_at DESC
        LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 100), 300))
    ) sub;

    RETURN v_rows;
END;
$function$;

-- ============================================================================
-- 9. Fix nf_customer_cancel_order: Block 'Sedang Ditimbang', Allow New PO Cancel
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_customer_cancel_order(
    p_order_id text,
    p_receipt_token text,
    p_reason text DEFAULT 'Dibatalkan oleh pelanggan'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_oid text := trim(COALESCE(p_order_id, ''));
    v_tok text := upper(trim(COALESCE(p_receipt_token, '')));
    v_reason text := left(COALESCE(NULLIF(trim(p_reason), ''), 'Dibatalkan oleh pelanggan'), 240);
    v_row public.nf_online_orders%ROWTYPE;
    v_chat jsonb;
    v_msg jsonb;
    v_new_data jsonb;
    v_vch_code text;
    v_st text;
BEGIN
    IF v_oid = '' OR v_tok = '' THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Identitas pesanan atau token keamanan tidak lengkap.');
    END IF;

    SELECT * INTO v_row
    FROM public.nf_online_orders o
    WHERE o.tenant_id = p_tenant_id
      AND (o.id = v_oid OR o.order_code = v_oid)
      AND upper(trim(COALESCE(o.receipt_token, o.data->>'receiptToken', ''))) = v_tok
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Pesanan tidak ditemukan atau token keamanan tidak valid.');
    END IF;

    v_st := lower(trim(COALESCE(v_row.order_status, v_row.data->>'orderStatus', '')));
    IF v_st NOT IN ('menunggu timbang', 'menunggu konfirmasi', 'po menunggu konfirmasi') THEN
        RETURN jsonb_build_object(
            'ok', false,
            'error', 'Pesanan berstatus "' || COALESCE(v_row.order_status, '-') || '" tidak dapat dibatalkan sendiri karena sudah ditimbang/diproses. Hubungi WhatsApp toko.'
        );
    END IF;

    v_chat := COALESCE(v_row.order_chat, v_row.data->'orderChat', '[]'::jsonb);
    IF jsonb_typeof(v_chat) <> 'array' THEN v_chat := '[]'::jsonb; END IF;

    v_msg := jsonb_build_object(
        'id', 'MSG-' || floor(extract(epoch from clock_timestamp()) * 1000)::text,
        'sender', 'customer',
        'name', COALESCE(v_row.customer_name, 'Pelanggan'),
        'text', 'Pesanan dibatalkan oleh pelanggan. Alasan: ' || v_reason,
        'at', now()
    );
    v_chat := v_chat || jsonb_build_array(v_msg);

    v_new_data := COALESCE(v_row.data, '{}'::jsonb) || jsonb_build_object(
        'orderStatus', 'Dibatalkan',
        'voidReason', v_reason,
        'cancelledBy', 'customer',
        'cancelledAt', now(),
        'orderChat', v_chat
    );

    UPDATE public.nf_online_orders
    SET order_status = 'Dibatalkan',
        order_chat = v_chat,
        status_updated_at = now(),
        data = v_new_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_row.id;

    -- Keep nf_parcel_orders in sync if this is a PO Parcel order
    IF v_row.id LIKE 'PO-%' THEN
        UPDATE public.nf_parcel_orders
        SET order_status = 'Dibatalkan',
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'orderStatus', 'Dibatalkan',
                'voidReason', v_reason,
                'cancelledBy', 'customer',
                'cancelledAt', now()
            ),
            updated_at = now()
        WHERE tenant_id = p_tenant_id AND id = v_row.id;
    END IF;

    v_vch_code := upper(trim(COALESCE(v_row.voucher_code, v_row.data->>'voucherCode', '')));
    IF v_vch_code <> '' AND COALESCE(v_row.data->>'voucherSource', '') = 'promo_code' THEN
        UPDATE public.nf_promo_codes
        SET used_count = GREATEST(0, COALESCE(used_count, 0) - 1),
            updated_at = now()
        WHERE tenant_id = p_tenant_id
          AND upper(code) = v_vch_code;
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'id', v_row.id,
        'orderCode', COALESCE(NULLIF(v_row.order_code, ''), v_row.id),
        'orderStatus', 'Dibatalkan'
    );
END;
$function$;

-- ============================================================================
-- 10. Fix nf_submit_online_order: Exclude Supplies, Use Branch Pricing, Check Stock & Strict Promo
-- ============================================================================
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
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_idem text := left(trim(COALESCE(p_idempotency_key, '')), 120);
    v_idem_scoped text := '';
    v_cached jsonb;
    v_res jsonb;
    v_name text := left(trim(COALESCE(p_customer_name, '')), 100);
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_branch text := COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1');
    v_id text;
    v_code text;
    v_token text;
    v_member_id text := NULL;
    v_member_name text := NULL;
    v_item jsonb;
    v_prod public.nf_inventory%ROWTYPE;
    v_br public.nf_branch_inventory%ROWTYPE;
    v_has_br boolean := false;
    v_eff_stock numeric;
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
    v_vch_source text := '';
    v_vch_disc numeric := 0;
    v_vch public.nf_member_vouchers%ROWTYPE;
    v_promo public.nf_promo_codes%ROWTYPE;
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

    IF v_idem <> '' THEN
        v_idem_scoped := v_phone || ':' || v_idem;
        PERFORM pg_advisory_xact_lock(hashtext(p_tenant_id || ':idem:online_order:' || v_idem_scoped));
        SELECT response INTO v_cached
        FROM public.nf_idempotency_keys
        WHERE tenant_id = p_tenant_id AND scope = 'online_order' AND idem_key = v_idem_scoped;
        IF FOUND THEN
            RETURN v_cached || jsonb_build_object('idempotent', true);
        END IF;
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

        IF COALESCE(v_prod.category, '') ILIKE '%Bahan & Perlengkapan%' THEN
            RAISE EXCEPTION 'PRODUCT_NOT_FOR_SALE: "%" adalah bahan internal toko dan tidak dapat dipesan online.', v_prod.name;
        END IF;

        -- Merge branch-specific availability, stock, promo_price & price_override
        v_has_br := false;
        SELECT * INTO v_br
        FROM public.nf_branch_inventory bi
        WHERE bi.tenant_id = p_tenant_id
          AND lower(bi.branch_id) = lower(v_branch)
          AND bi.product_id = v_prod.id
        LIMIT 1;
        IF FOUND THEN
            v_has_br := true;
            IF v_br.active IS FALSE THEN
                RAISE EXCEPTION 'PRODUCT_UNAVAILABLE: Produk "%" sedang tidak tersedia di cabang ini.', v_prod.name;
            END IF;
        END IF;

        v_eff_stock := CASE WHEN v_has_br AND v_br.stock IS NOT NULL THEN v_br.stock ELSE COALESCE(v_prod.stock, 0) END;
        IF v_eff_stock <= 0 THEN
            RAISE EXCEPTION 'OUT_OF_STOCK: Stok "%" sedang habis di cabang ini.', v_prod.name;
        END IF;

        v_qty := ROUND(COALESCE((v_item->>'qty')::numeric, 0));
        IF v_qty <= 0 OR v_qty > 500000 THEN
            RAISE EXCEPTION 'INVALID_QTY: Jumlah untuk % tidak valid.', v_prod.name;
        END IF;

        v_unit := COALESCE(NULLIF(trim(v_prod.unit), ''), 'Gram');
        v_divisor := CASE WHEN v_unit IN ('Gram', 'ml') THEN 1000.0 ELSE 1.0 END;
        v_uprice := GREATEST(0, CASE
            WHEN v_has_br AND COALESCE(v_br.promo_price, 0) > 0 THEN v_br.promo_price
            WHEN v_has_br AND COALESCE(v_br.price_override, 0) > 0 THEN v_br.price_override
            ELSE COALESCE(v_prod.price, 0)
        END);

        IF v_uprice <= 0 AND COALESCE((v_prod.data->>'isDynamicPrice')::boolean, false) = false THEN
            RAISE EXCEPTION 'PRODUCT_NOT_FOR_SALE: Harga produk "%" belum diatur untuk pesanan online.', v_prod.name;
        END IF;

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
            v_vch_source := 'member_voucher';
            v_vch_title := COALESCE(NULLIF(v_vch.title, ''), v_vch_title);
            IF v_vch.reward_type = 'voucher_rp' THEN
                v_vch_disc := LEAST(v_gross, GREATEST(0, COALESCE(v_vch.discount_rp, 0)));
            END IF;
        ELSE
            SELECT * INTO v_promo
            FROM public.nf_promo_codes pc
            WHERE pc.tenant_id = p_tenant_id
              AND upper(pc.code) = v_vch_code
            LIMIT 1
            FOR UPDATE;

            IF FOUND AND COALESCE(v_promo.active, false) = true
               AND (v_promo.expires_at IS NULL OR v_promo.expires_at >= now())
               AND (COALESCE(v_promo.max_uses, 0) = 0 OR COALESCE(v_promo.used_count, 0) < v_promo.max_uses)
               AND v_gross >= COALESCE(v_promo.min_spend, 0)
               AND NOT EXISTS (
                   SELECT 1 FROM public.nf_online_orders o
                   WHERE o.tenant_id = p_tenant_id
                     AND public.nf_norm_phone(o.customer_phone) = v_phone
                     AND upper(trim(COALESCE(o.voucher_code, ''))) = v_vch_code
                     AND o.order_status NOT IN ('Dibatalkan', 'Dibatalkan (VOID)')
               ) THEN
                v_vch_id := v_promo.id;
                v_vch_source := 'promo_code';
                v_vch_title := COALESCE(NULLIF(v_promo.title, ''), v_vch_title);
                v_vch_disc := LEAST(v_gross, GREATEST(0, COALESCE(v_promo.discount_rp, 0)));

                UPDATE public.nf_promo_codes
                SET used_count = COALESCE(used_count, 0) + 1,
                    updated_at = now()
                WHERE id = v_promo.id;
            ELSE
                RAISE EXCEPTION 'INVALID_PROMO: Kode voucher/promo "%" tidak valid, sudah digunakan, kedaluwarsa, kuota habis, atau belum memenuhi minimum belanja.', v_vch_code;
            END IF;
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
        'branchId', v_branch,
        'customerName', v_name,
        'customerPhone', v_phone,
        'memberId', v_member_id,
        'memberName', v_member_name,
        'deliveryMode', COALESCE(NULLIF(trim(p_delivery_mode), ''), 'Kirim ke Rumah'),
        'address', left(trim(COALESCE(p_address, '')), 300),
        'paymentMethod', COALESCE(NULLIF(trim(p_payment_method), ''), 'QRIS'),
        'voucherId', v_vch_id,
        'voucherSource', v_vch_source,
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
        v_id, p_tenant_id, v_branch,
        v_code, v_token, v_name, v_phone,
        COALESCE(NULLIF(trim(p_delivery_mode), ''), 'Kirim ke Rumah'),
        left(trim(COALESCE(p_address, '')), 300),
        COALESCE(NULLIF(trim(p_payment_method), ''), 'QRIS'),
        v_vch_code, v_vch_title,
        v_member_id, v_est, v_est, 'Menunggu Timbang', v_clean_items, v_payload
    );

    v_res := jsonb_build_object(
        'ok', true,
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'estimatedTotal', v_est,
        'voucherCode', v_vch_code,
        'voucherDiscountRp', v_vch_disc,
        'isMember', (v_member_id IS NOT NULL)
    );
    IF v_idem_scoped <> '' THEN
        DELETE FROM public.nf_idempotency_keys WHERE created_at < now() - interval '30 days';
        INSERT INTO public.nf_idempotency_keys (tenant_id, scope, idem_key, response)
        VALUES (p_tenant_id, 'online_order', v_idem_scoped, v_res)
        ON CONFLICT (tenant_id, scope, idem_key) DO NOTHING;
    END IF;
    RETURN v_res;
END;
$function$;

-- ============================================================================
-- 11. Fix nf_submit_parcel_order: 16-char CSPRNG Receipt Token & Sanitized Items
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_submit_parcel_order(
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb,
    p_institution text DEFAULT ''::text,
    p_note text DEFAULT ''::text,
    p_payment_plan text DEFAULT 'Konfirmasi WA'::text,
    p_branch_id text DEFAULT 'cabang-1'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_idem text := left(trim(COALESCE(p_idempotency_key, '')), 120);
    v_idem_scoped text := '';
    v_cached jsonb;
    v_res jsonb;
    v_name text := left(trim(COALESCE(p_customer_name, '')), 100);
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_inst text := left(trim(COALESCE(p_institution, '')), 140);
    v_note text := left(trim(COALESCE(p_note, '')), 500);
    v_branch text := COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1');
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

    IF v_idem <> '' THEN
        v_idem_scoped := v_phone || ':' || v_idem;
        PERFORM pg_advisory_xact_lock(hashtext(p_tenant_id || ':idem:parcel_order:' || v_idem_scoped));
        SELECT response INTO v_cached
        FROM public.nf_idempotency_keys
        WHERE tenant_id = p_tenant_id AND scope = 'parcel_order' AND idem_key = v_idem_scoped;
        IF FOUND THEN
            RETURN v_cached || jsonb_build_object('idempotent', true);
        END IF;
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
        v_clean_items := v_clean_items || jsonb_build_array(jsonb_build_object(
            'parcelType', left(COALESCE(v_item->>'parcelType', 'Keranjang'), 60),
            'fruitMode', left(COALESCE(v_item->>'fruitMode', 'Pilihan Toko'), 60),
            'fruits', COALESCE(v_item->'fruits', '[]'::jsonb),
            'deliveryMode', left(COALESCE(v_item->>'deliveryMode', 'Kirim ke Alamat'), 60),
            'deliveryDate', left(COALESCE(v_item->>'deliveryDate', v_first_date), 20),
            'deliveryTime', left(COALESCE(v_item->>'deliveryTime', v_first_time), 20),
            'address', left(COALESCE(v_item->>'address', ''), 300),
            'cardMessage', left(COALESCE(v_item->>'cardMessage', ''), 240),
            'note', left(COALESCE(v_item->>'note', ''), 240),
            'destinations', COALESCE(v_item->'destinations', '[]'::jsonb),
            'lat', v_item->'lat',
            'lng', v_item->'lng',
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

    -- Security fix: CSPRNG 16-char receipt token & 6-hex code (matching regular orders)
    v_code := 'PO-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDD') || '-' || upper(encode(extensions.gen_random_bytes(3), 'hex'));
    v_token := upper(encode(extensions.gen_random_bytes(8), 'hex'));
    v_id := v_code;

    v_payload := jsonb_build_object(
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'branchId', v_branch,
        'customerName', v_name,
        'customerPhone', v_phone,
        'institution', v_inst,
        'note', v_note,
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
        institution, member_id, source, delivery_date, delivery_time,
        total_amount, dp_amount, payment_status, order_status, items, data
    ) VALUES (
        v_id, p_tenant_id, v_branch,
        v_code, v_name, v_phone,
        v_inst, v_member_id, 'web', v_first_date, v_first_time,
        v_total, 0, 'Belum Bayar', 'Menunggu Konfirmasi', v_clean_items, v_payload
    );

    v_mirror := public.nf_build_po_online_mirror(
        v_code, v_token, v_name, v_phone, v_inst, v_member_id,
        COALESCE(NULLIF(trim(p_payment_plan), ''), 'Konfirmasi WA'),
        v_first_date, v_first_time, v_total, v_clean_items,
        v_branch, 'PO Menunggu Konfirmasi', 'Belum Bayar', 0
    );
    IF v_note <> '' THEN
        v_mirror := v_mirror || jsonb_build_object('note', v_note);
    END IF;

    INSERT INTO public.nf_online_orders (
        id, tenant_id, branch_id, order_code, receipt_token,
        customer_name, customer_phone, delivery_mode, address, payment_method,
        member_id, estimated_total, final_total, shipping_fee, order_status, items, order_chat, data
    ) VALUES (
        v_id, p_tenant_id, v_branch,
        v_code, v_token, v_name, v_phone,
        v_mirror->>'deliveryMode', v_mirror->>'address',
        v_mirror->>'paymentMethod', v_member_id, v_total, v_total,
        0, 'PO Menunggu Konfirmasi', v_mirror->'items', '[]'::jsonb, v_mirror
    )
    ON CONFLICT (id) DO NOTHING;

    v_res := jsonb_build_object(
        'ok', true,
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'totalAmount', v_total,
        'isMember', (v_member_id IS NOT NULL)
    );
    IF v_idem_scoped <> '' THEN
        DELETE FROM public.nf_idempotency_keys WHERE created_at < now() - interval '30 days';
        INSERT INTO public.nf_idempotency_keys (tenant_id, scope, idem_key, response)
        VALUES (p_tenant_id, 'parcel_order', v_idem_scoped, v_res)
        ON CONFLICT (tenant_id, scope, idem_key) DO NOTHING;
    END IF;
    RETURN v_res;
END;
$function$;

-- ============================================================================
-- 12. Fix nf_clock_in_server & nf_clock_out_server: JSON Array Branches + Magang Siang
-- ============================================================================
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
    v_br_cfg JSONB := '{}'::jsonb;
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
    v_branch TEXT := COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1');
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

    -- Fix: branches is stored as a JSON ARRAY in store_settings (support both array & legacy object!)
    IF jsonb_typeof(v_settings->'branches') = 'array' THEN
        SELECT elem INTO v_br_cfg
        FROM jsonb_array_elements(v_settings->'branches') elem
        WHERE lower(COALESCE(elem->>'id', '')) = lower(v_branch)
        LIMIT 1;
    ELSIF jsonb_typeof(v_settings->'branches') = 'object' THEN
        v_br_cfg := v_settings->'branches'->v_branch;
    END IF;
    v_br_cfg := COALESCE(v_br_cfg, '{}'::jsonb);

    v_store_lat := COALESCE(NULLIF(v_br_cfg->>'storeLat', '')::double precision, NULLIF(v_br_cfg->>'lat', '')::double precision, NULLIF(v_settings->>'storeLat', '')::double precision, -7.705366);
    v_store_lng := COALESCE(NULLIF(v_br_cfg->>'storeLng', '')::double precision, NULLIF(v_br_cfg->>'lng', '')::double precision, NULLIF(v_settings->>'storeLng', '')::double precision, 109.014959);
    v_max_radius := COALESCE(NULLIF(v_br_cfg->>'storeRadiusMeters', '')::integer, NULLIF(v_settings->>'storeRadiusMeters', '')::integer, 50);
    v_late_tol := COALESCE(NULLIF(v_settings->>'lateToleranceMinutes', '')::integer, 10);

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

    -- Fix: Include 'siang' so 'Magang Siang' / 'Shift Siang' compares against shift2Start (not shift1Start 07:00!)
    v_shift_start_str := CASE
        WHEN p_shift_name ILIKE '%2%' OR p_shift_name ILIKE '%sore%' OR p_shift_name ILIKE '%siang%'
            THEN COALESCE(NULLIF(v_settings->>'shift2Start', ''), '14:00')
        ELSE COALESCE(NULLIF(v_settings->>'shift1Start', ''), '07:00')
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
        p_tenant_id, v_branch, v_att_id, v_date_str, p_employee_id, v_record->>'employeeName',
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
    v_br_cfg JSONB := '{}'::jsonb;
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
    v_branch TEXT;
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

    v_branch := COALESCE(NULLIF(v_row.branch_id, ''), 'cabang-1');
    IF jsonb_typeof(v_settings->'branches') = 'array' THEN
        SELECT elem INTO v_br_cfg
        FROM jsonb_array_elements(v_settings->'branches') elem
        WHERE lower(COALESCE(elem->>'id', '')) = lower(v_branch)
        LIMIT 1;
    ELSIF jsonb_typeof(v_settings->'branches') = 'object' THEN
        v_br_cfg := v_settings->'branches'->v_branch;
    END IF;
    v_br_cfg := COALESCE(v_br_cfg, '{}'::jsonb);

    v_store_lat := COALESCE(NULLIF(v_br_cfg->>'storeLat', '')::double precision, NULLIF(v_br_cfg->>'lat', '')::double precision, NULLIF(v_settings->>'storeLat', '')::double precision, -7.705366);
    v_store_lng := COALESCE(NULLIF(v_br_cfg->>'storeLng', '')::double precision, NULLIF(v_br_cfg->>'lng', '')::double precision, NULLIF(v_settings->>'storeLng', '')::double precision, 109.014959);
    v_max_radius := COALESCE(NULLIF(v_br_cfg->>'storeRadiusMeters', '')::integer, NULLIF(v_settings->>'storeRadiusMeters', '')::integer, 50);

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

-- ============================================================================
-- 13. Fix nf_get_office_cash_summary: Include Prive ('KELUAR') & 'KULAKAN_STOK'
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_get_office_cash_summary(
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT NULL::text
)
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
                WHEN kind IN ('SETORAN_TOKO', 'DARI_CADANGAN', 'PELUNASAN_PIUTANG', 'MASUK', 'MODAL_TAMBAHAN') THEN COALESCE(amount, 0)
                WHEN kind IN ('BEBAN_PERUSAHAAN', 'KE_CADANGAN', 'PIUTANG_KARYAWAN', 'KELUAR', 'PRIVE', 'PRIVE_OWNER', 'KULAKAN_STOK', 'PELUNASAN_HUTANG') THEN -COALESCE(amount, 0)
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

-- ============================================================================
-- 14. Fix nf_pos_commit_transaction: Skip Synthetic PO/ONGKIR & Prevent Double Shipping
-- ============================================================================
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
    v_pid text;
    v_ship_in_tx numeric := 0;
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

    -- Filter out synthetic PO-/POITEM-/ONGKIR- items so PO Parcel & shipping settlement never fails stock deduction!
    IF jsonb_typeof(p_deductions) = 'array' AND jsonb_array_length(p_deductions) > 0 THEN
        FOR v_d IN SELECT * FROM jsonb_array_elements(p_deductions) LOOP
            v_pid := trim(COALESCE(v_d->>'product_id', v_d->>'productId', ''));
            IF v_pid = '' OR v_pid LIKE 'PO-%' OR v_pid LIKE 'POITEM-%' OR v_pid LIKE 'ONGKIR-%' THEN
                CONTINUE;
            END IF;
            v_ded_arr := v_ded_arr || jsonb_build_array(jsonb_build_object(
                'product_id', v_pid,
                'delta_qty', COALESCE((v_d->>'delta_qty')::numeric, (v_d->>'deltaQty')::numeric, 0),
                'reason', COALESCE(v_d->>'reason', 'Penjualan Kasir (' || v_tx_id || ')')
            ));
        END LOOP;

        IF jsonb_array_length(v_ded_arr) > 0 THEN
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
        -- Fix: Exclude ONGKIR-* line items from final_total so grandTotal (= finalTotal + shippingFee) is NEVER double-counted!
        IF jsonb_typeof(v_tx_data->'items') = 'array' THEN
            SELECT COALESCE(SUM(COALESCE((it->>'subtotal')::numeric, 0)), 0)
            INTO v_ship_in_tx
            FROM jsonb_array_elements(v_tx_data->'items') it
            WHERE COALESCE(it->>'productId', it->>'id', '') LIKE 'ONGKIR-%';
        END IF;

        UPDATE public.nf_online_orders
        SET order_status = 'Selesai',
            linked_tx_id = v_tx_id,
            final_total = GREATEST(0, v_total - v_ship_in_tx),
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
                'orderStatus', 'Selesai',
                'linkedTxId', v_tx_id,
                'finalTotal', GREATEST(0, v_total - v_ship_in_tx)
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

-- ============================================================================
-- 15. Atomic POS RPCs: nf_pos_void_transaction_atomic & nf_pos_settle_piutang_atomic
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_pos_void_transaction_atomic(
    p_tx_id text,
    p_reason text,
    p_actor text DEFAULT 'Kasir'::text,
    p_restore_stock boolean DEFAULT true,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_tx public.nf_transactions%ROWTYPE;
    v_items jsonb;
    v_it jsonb;
    v_pid text;
    v_qty numeric;
    v_restore_arr jsonb := '[]'::jsonb;
    v_new_data jsonb;
    v_branch text;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat membatalkan transaksi.';
    END IF;

    SELECT * INTO v_tx
    FROM public.nf_transactions
    WHERE tenant_id = p_tenant_id AND id = trim(COALESCE(p_tx_id, ''))
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Transaksi tidak ditemukan.';
    END IF;

    IF lower(COALESCE(v_tx.status, v_tx.data->>'status', '')) IN ('void', 'cancelled', 'dibatalkan') THEN
        RETURN jsonb_build_object('ok', true, 'already_voided', true, 'txId', v_tx.id);
    END IF;

    v_branch := COALESCE(NULLIF(v_tx.branch_id, ''), 'cabang-1');
    v_items := COALESCE(v_tx.data->'items', '[]'::jsonb);

    IF p_restore_stock AND jsonb_typeof(v_items) = 'array' THEN
        FOR v_it IN SELECT * FROM jsonb_array_elements(v_items) LOOP
            v_pid := trim(COALESCE(v_it->>'productId', v_it->>'id', ''));
            v_qty := COALESCE((v_it->>'qty')::numeric, 0);
            IF v_pid = '' OR v_qty <= 0 OR v_pid LIKE 'PO-%' OR v_pid LIKE 'POITEM-%' OR v_pid LIKE 'ONGKIR-%' THEN
                CONTINUE;
            END IF;
            v_restore_arr := v_restore_arr || jsonb_build_array(jsonb_build_object(
                'product_id', v_pid,
                'delta_qty', v_qty,
                'reason', 'VOID Nota (' || v_tx.id || '): ' || left(COALESCE(NULLIF(trim(p_reason), ''), 'Pembatalan'), 80)
            ));
        END LOOP;

        IF jsonb_array_length(v_restore_arr) > 0 THEN
            PERFORM public.nf_batch_adjust_stock_atomic(
                p_items := v_restore_arr,
                p_reason := 'VOID Nota (' || v_tx.id || ')',
                p_ref_id := 'VOID-' || v_tx.id,
                p_actor := COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
                p_prevent_negative := false,
                p_tenant_id := p_tenant_id,
                p_branch_id := v_branch
            );
        END IF;
    END IF;

    v_new_data := COALESCE(v_tx.data, '{}'::jsonb) || jsonb_build_object(
        'status', 'void',
        'voidReason', left(COALESCE(NULLIF(trim(p_reason), ''), 'Dibatalkan kasir'), 240),
        'voidedBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
        'voidedAt', now()
    );

    UPDATE public.nf_transactions
    SET status = 'void',
        data = v_new_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_tx.id;

    -- Cascade VOID linked ongkir_maxim expense if any
    UPDATE public.nf_expenses
    SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('status', 'void', 'voidReason', 'Auto-VOID bersama nota ' || v_tx.id),
        updated_at = now()
    WHERE tenant_id = p_tenant_id
      AND COALESCE(data->>'linkedTxId', '') = v_tx.id
      AND COALESCE(data->>'status', 'active') <> 'void';

    RETURN jsonb_build_object('ok', true, 'already_voided', false, 'txId', v_tx.id);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.nf_pos_void_transaction_atomic(text, text, text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_void_transaction_atomic(text, text, text, boolean, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.nf_pos_settle_piutang_atomic(
    p_tx_id text,
    p_method text DEFAULT 'Tunai'::text,
    p_shift_id text DEFAULT ''::text,
    p_actor text DEFAULT 'Kasir'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_tx public.nf_transactions%ROWTYPE;
    v_new_data jsonb;
    v_method text := COALESCE(NULLIF(trim(p_method), ''), 'Tunai');
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melunasi piutang.';
    END IF;

    SELECT * INTO v_tx
    FROM public.nf_transactions
    WHERE tenant_id = p_tenant_id AND id = trim(COALESCE(p_tx_id, ''))
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Transaksi piutang tidak ditemukan.';
    END IF;

    IF lower(COALESCE(v_tx.data->>'piutangStatus', '')) = 'lunas' THEN
        RETURN jsonb_build_object('ok', true, 'already_paid', true, 'txId', v_tx.id);
    END IF;

    v_new_data := COALESCE(v_tx.data, '{}'::jsonb) || jsonb_build_object(
        'piutangStatus', 'lunas',
        'piutangPaidMethod', v_method,
        'piutangPaidAt', now(),
        'piutangPaidBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
        'piutangPaidShiftId', trim(COALESCE(p_shift_id, ''))
    );

    UPDATE public.nf_transactions
    SET data = v_new_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_tx.id;

    RETURN jsonb_build_object('ok', true, 'already_paid', false, 'txId', v_tx.id, 'method', v_method);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.nf_pos_settle_piutang_atomic(text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_settle_piutang_atomic(text, text, text, text, text) TO authenticated;

COMMIT;
