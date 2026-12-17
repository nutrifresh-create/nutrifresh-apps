-- ============================================================================
-- NUTRIFRESH v163.0 — MIGRASI MULTI-CABANG, BUKU ALAMAT & TRANSFER STOK
-- ============================================================================
-- Aman dijalankan berkali-kali (100% Idempotent).
-- Menjaga seluruh data & stok Cabang 1 tetap utuh 100%.
-- ============================================================================

-- 1. TABEL STOK PER CABANG (nf_branch_inventory)
CREATE TABLE IF NOT EXISTS public.nf_branch_inventory (
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    branch_id text NOT NULL DEFAULT 'cabang-1',
    product_id text NOT NULL,
    stock numeric NOT NULL DEFAULT 0,
    min_stock numeric NOT NULL DEFAULT 0,
    cost numeric NOT NULL DEFAULT 0,
    price_override numeric DEFAULT NULL,
    promo_price numeric DEFAULT NULL,
    active boolean NOT NULL DEFAULT true,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, branch_id, product_id)
);

CREATE INDEX IF NOT EXISTS idx_nf_branch_inv_tenant_branch
    ON public.nf_branch_inventory (tenant_id, branch_id);
CREATE INDEX IF NOT EXISTS idx_nf_branch_inv_tenant_prod
    ON public.nf_branch_inventory (tenant_id, product_id);

-- Backfill 100% stok produk yang sudah ada sekarang ke cabang-1 (tidak menimpa jika sudah ada!)
INSERT INTO public.nf_branch_inventory (
    tenant_id, branch_id, product_id, stock, min_stock, cost, promo_price, active, data, updated_at
)
SELECT
    COALESCE(i.tenant_id, 'nutrifresh'),
    'cabang-1',
    i.id,
    COALESCE(i.stock, 0),
    COALESCE(i.min_stock, 0),
    COALESCE(i.cost, 0),
    CASE WHEN COALESCE((i.data->>'promoPrice')::numeric, 0) > 0 THEN (i.data->>'promoPrice')::numeric ELSE NULL END,
    COALESCE(i.active, true),
    jsonb_build_object(
        'id', 'cabang-1__' || i.id,
        'branchId', 'cabang-1',
        'productId', i.id,
        'stock', COALESCE(i.stock, 0),
        'minStock', COALESCE(i.min_stock, 0),
        'cost', COALESCE(i.cost, 0),
        'active', COALESCE(i.active, true)
    ),
    now()
FROM public.nf_inventory i
ON CONFLICT (tenant_id, branch_id, product_id) DO NOTHING;

-- 2. TABEL MUTASI / TRANSFER STOK ANTAR CABANG (nf_stock_transfers)
CREATE TABLE IF NOT EXISTS public.nf_stock_transfers (
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    id text NOT NULL,
    transfer_code text NOT NULL DEFAULT '',
    from_branch_id text NOT NULL DEFAULT 'cabang-1',
    to_branch_id text NOT NULL DEFAULT 'cabang-2',
    status text NOT NULL DEFAULT 'in_transit',
    items jsonb NOT NULL DEFAULT '[]'::jsonb,
    received_items jsonb NOT NULL DEFAULT '[]'::jsonb,
    note text NOT NULL DEFAULT '',
    created_by text NOT NULL DEFAULT 'Kasir',
    sent_by text NOT NULL DEFAULT '',
    received_by text NOT NULL DEFAULT '',
    sent_at timestamptz DEFAULT NULL,
    received_at timestamptz DEFAULT NULL,
    total_cost_value numeric NOT NULL DEFAULT 0,
    shrinkage_count integer NOT NULL DEFAULT 0,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, id)
);

CREATE INDEX IF NOT EXISTS idx_nf_stock_transfers_tenant_status
    ON public.nf_stock_transfers (tenant_id, status, created_at DESC);

-- 3. TAMBAH KOLOM branch_id PADA nf_push_devices (Routing Notif POS & Staff Per Cabang)
ALTER TABLE public.nf_push_devices
    ADD COLUMN IF NOT EXISTS branch_id text DEFAULT 'cabang-1';

CREATE INDEX IF NOT EXISTS idx_nf_push_devices_branch
    ON public.nf_push_devices (tenant_id, app_role, branch_id);

-- 4. RLS & GRANTS
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT SELECT ON TABLE public.nf_branch_inventory TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.nf_branch_inventory TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.nf_stock_transfers TO authenticated, service_role;

ALTER TABLE public.nf_branch_inventory ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "nf_branch_inv_read_all" ON public.nf_branch_inventory;
DROP POLICY IF EXISTS "nf_branch_inv_staff_write" ON public.nf_branch_inventory;
CREATE POLICY "nf_branch_inv_read_all"
    ON public.nf_branch_inventory FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "nf_branch_inv_staff_write"
    ON public.nf_branch_inventory FOR ALL TO authenticated
    USING (public.nf_is_staff(tenant_id))
    WITH CHECK (public.nf_is_staff(tenant_id));

ALTER TABLE public.nf_stock_transfers ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "nf_stock_transfers_staff_all" ON public.nf_stock_transfers;
CREATE POLICY "nf_stock_transfers_staff_all"
    ON public.nf_stock_transfers FOR ALL TO authenticated
    USING (public.nf_is_staff(tenant_id))
    WITH CHECK (public.nf_is_staff(tenant_id));

DO $$
BEGIN
    BEGIN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.nf_branch_inventory;
    EXCEPTION WHEN duplicate_object THEN NULL;
    END;
    BEGIN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.nf_stock_transfers;
    EXCEPTION WHEN duplicate_object THEN NULL;
    END;
END $$;

-- 5. PERBARUI nf_register_push_device AGAR MENYIMPAN branch_id
CREATE OR REPLACE FUNCTION public.nf_register_push_device(
    p_token text,
    p_app_role text DEFAULT 'customer',
    p_user_email text DEFAULT '',
    p_customer_phone text DEFAULT '',
    p_platform text DEFAULT 'android',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_tok text := trim(COALESCE(p_token, ''));
    v_role text := lower(trim(COALESCE(p_app_role, 'customer')));
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_jwt_email text := public.nf_current_email();
    v_email text := '';
    v_branch text := COALESCE(NULLIF(lower(trim(COALESCE(p_branch_id, ''))), ''), 'cabang-1');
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

    INSERT INTO public.nf_push_devices (tenant_id, token, app_role, user_email, customer_phone, platform, branch_id, updated_at)
    VALUES (p_tenant_id, v_tok, v_role, v_email, v_phone, lower(trim(COALESCE(p_platform, 'android'))), v_branch, now())
    ON CONFLICT (token) DO UPDATE
    SET tenant_id = EXCLUDED.tenant_id,
        app_role = EXCLUDED.app_role,
        user_email = CASE WHEN EXCLUDED.user_email <> '' THEN EXCLUDED.user_email WHEN EXCLUDED.app_role = 'customer' THEN '' ELSE nf_push_devices.user_email END,
        customer_phone = CASE WHEN EXCLUDED.customer_phone <> '' THEN EXCLUDED.customer_phone ELSE nf_push_devices.customer_phone END,
        platform = EXCLUDED.platform,
        branch_id = COALESCE(NULLIF(EXCLUDED.branch_id, ''), nf_push_devices.branch_id, 'cabang-1'),
        updated_at = now();

    RETURN jsonb_build_object('ok', true, 'branchId', v_branch);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_register_push_device(text, text, text, text, text, text, text) TO anon, authenticated, service_role;

-- 6. PERBARUI nf_adjust_stock_atomic AGAR ATOMIK PER CABANG (nf_branch_inventory + SINKRON nf_inventory)
CREATE OR REPLACE FUNCTION public.nf_adjust_stock_atomic(
    p_product_id text,
    p_delta_qty numeric,
    p_new_unit_cost numeric DEFAULT NULL,
    p_reason text DEFAULT 'Penyesuaian',
    p_ref_id text DEFAULT NULL,
    p_actor text DEFAULT 'Sistem',
    p_prevent_negative boolean DEFAULT false,
    p_tenant_id text DEFAULT 'nutrifresh',
    p_branch_id text DEFAULT 'cabang-1'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_branch text := COALESCE(NULLIF(lower(trim(COALESCE(p_branch_id, ''))), ''), 'cabang-1');
    v_master public.nf_inventory%ROWTYPE;
    v_bi public.nf_branch_inventory%ROWTYPE;
    v_before numeric := 0;
    v_after numeric := 0;
    v_cost_before numeric := 0;
    v_cost_after numeric := 0;
    v_delta numeric := COALESCE(p_delta_qty, 0);
    v_unit_div numeric := 1;
    v_total_stock numeric := 0;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang boleh mengubah stok.';
    END IF;

    SELECT * INTO v_master
    FROM public.nf_inventory
    WHERE tenant_id = p_tenant_id AND id = p_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Produk % tidak ditemukan.', p_product_id;
    END IF;

    INSERT INTO public.nf_branch_inventory (
        tenant_id, branch_id, product_id, stock, min_stock, cost, active, data, updated_at
    ) VALUES (
        p_tenant_id,
        v_branch,
        p_product_id,
        CASE WHEN v_branch = 'cabang-1' THEN COALESCE(v_master.stock, 0) ELSE 0 END,
        COALESCE(v_master.min_stock, 0),
        COALESCE(v_master.cost, 0),
        COALESCE(v_master.active, true),
        jsonb_build_object(
            'id', v_branch || '__' || p_product_id,
            'branchId', v_branch,
            'productId', p_product_id
        ),
        now()
    )
    ON CONFLICT (tenant_id, branch_id, product_id) DO NOTHING;

    SELECT * INTO v_bi
    FROM public.nf_branch_inventory
    WHERE tenant_id = p_tenant_id AND branch_id = v_branch AND product_id = p_product_id
    FOR UPDATE;

    v_before := COALESCE(v_bi.stock, 0);
    v_cost_before := COALESCE(NULLIF(v_bi.cost, 0), v_master.cost, 0);
    v_after := v_before + v_delta;

    IF p_prevent_negative AND v_delta < 0 AND v_after < 0 THEN
        RAISE EXCEPTION 'STOK_TIDAK_CUKUP: Stok "%" di % tersisa %, tidak cukup dikurangi %.',
            COALESCE(v_master.name, p_product_id), v_branch, v_before, abs(v_delta);
    END IF;
    IF v_after < 0 THEN
        v_after := 0;
    END IF;

    v_cost_after := v_cost_before;
    IF v_delta > 0 AND p_new_unit_cost IS NOT NULL AND p_new_unit_cost > 0 THEN
        v_unit_div := CASE WHEN lower(COALESCE(v_master.unit, 'gram')) = 'gram' THEN 1000 ELSE 1 END;
        IF v_before > 0 AND v_cost_before > 0 THEN
            v_cost_after := round(
                (((v_before / v_unit_div) * v_cost_before) + ((v_delta / v_unit_div) * p_new_unit_cost))
                / NULLIF((v_before + v_delta) / v_unit_div, 0)
            );
        ELSE
            v_cost_after := round(p_new_unit_cost);
        END IF;
    END IF;

    UPDATE public.nf_branch_inventory
    SET stock = v_after,
        cost = v_cost_after,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'id', v_branch || '__' || p_product_id,
            'branchId', v_branch,
            'productId', p_product_id,
            'stock', v_after,
            'cost', v_cost_after,
            'updatedAt', now()
        ),
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND branch_id = v_branch AND product_id = p_product_id;

    SELECT COALESCE(SUM(stock), 0) INTO v_total_stock
    FROM public.nf_branch_inventory
    WHERE tenant_id = p_tenant_id AND product_id = p_product_id;

    UPDATE public.nf_inventory
    SET stock = v_total_stock,
        cost = CASE WHEN v_branch = 'cabang-1' OR COALESCE(cost, 0) <= 0 THEN v_cost_after ELSE cost END,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'stock', v_total_stock,
            'cost', CASE WHEN v_branch = 'cabang-1' OR COALESCE(cost, 0) <= 0 THEN v_cost_after ELSE cost END
        ),
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = p_product_id;

    BEGIN
        INSERT INTO public.nf_stock_logs (
            tenant_id, branch_id, product_id, product_name, delta_qty, stock_before, stock_after,
            cost_after, reason, ref_id, actor, created_at
        ) VALUES (
            p_tenant_id, v_branch, p_product_id, COALESCE(v_master.name, p_product_id),
            v_delta, v_before, v_after, v_cost_after,
            COALESCE(p_reason, 'Penyesuaian'), p_ref_id, COALESCE(p_actor, 'Sistem'), now()
        );
    EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
    END;

    RETURN jsonb_build_object(
        'ok', true,
        'product_id', p_product_id,
        'branch_id', v_branch,
        'stock_before', v_before,
        'stock_after', v_after,
        'total_stock_all_branches', v_total_stock,
        'cost_after', v_cost_after
    );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text) TO authenticated, service_role;

-- 7. RPC BUKU ALAMAT MEMBER (SIMPAN BEBERAPA ALAMAT + PIN KOORDINAT)
CREATE OR REPLACE FUNCTION public.nf_member_save_addresses(
    p_phone text,
    p_addresses jsonb DEFAULT '[]'::jsonb,
    p_current_pin text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh'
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
    v_clean_list jsonb := '[]'::jsonb;
    v_item jsonb;
    v_def_addr text := '';
    v_def_note text := '';
    v_def_lat numeric := NULL;
    v_def_lng numeric := NULL;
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

    IF NOT (v_is_google_owner OR v_has_session OR v_pin_ok) THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Sesi member tidak valid. Silakan masuk ulang.';
    END IF;

    IF jsonb_typeof(p_addresses) = 'array' THEN
        FOR v_item IN SELECT * FROM jsonb_array_elements(p_addresses) LIMIT 12
        LOOP
            IF trim(COALESCE(v_item->>'address', '')) <> '' THEN
                v_clean_list := v_clean_list || jsonb_build_array(jsonb_build_object(
                    'id', COALESCE(NULLIF(trim(v_item->>'id'), ''), 'ADDR-' || substr(md5(random()::text), 1, 8)),
                    'label', left(COALESCE(NULLIF(trim(v_item->>'label'), ''), 'Rumah'), 40),
                    'address', left(trim(v_item->>'address'), 320),
                    'note', left(trim(COALESCE(v_item->>'note', '')), 180),
                    'lat', CASE WHEN (v_item->>'lat') ~ '^-?[0-9]+(\.[0-9]+)?$' THEN (v_item->>'lat')::numeric ELSE NULL END,
                    'lng', CASE WHEN (v_item->>'lng') ~ '^-?[0-9]+(\.[0-9]+)?$' THEN (v_item->>'lng')::numeric ELSE NULL END,
                    'isDefault', COALESCE((v_item->>'isDefault')::boolean, false)
                ));
                IF COALESCE((v_item->>'isDefault')::boolean, false) OR v_def_addr = '' THEN
                    v_def_addr := left(trim(v_item->>'address'), 320);
                    v_def_note := left(trim(COALESCE(v_item->>'note', '')), 180);
                    IF (v_item->>'lat') ~ '^-?[0-9]+(\.[0-9]+)?$' THEN v_def_lat := (v_item->>'lat')::numeric; END IF;
                    IF (v_item->>'lng') ~ '^-?[0-9]+(\.[0-9]+)?$' THEN v_def_lng := (v_item->>'lng')::numeric; END IF;
                END IF;
            END IF;
        END LOOP;
    END IF;

    v_data := COALESCE(v_m.data, '{}'::jsonb) || jsonb_build_object(
        'savedAddresses', v_clean_list,
        'address', CASE WHEN v_def_addr <> '' THEN v_def_addr ELSE COALESCE(v_m.address, '') END,
        'addressNote', CASE WHEN v_def_addr <> '' THEN v_def_note ELSE COALESCE(v_m.data->>'addressNote', '') END,
        'defaultLat', v_def_lat,
        'defaultLng', v_def_lng,
        'updatedAt', now()
    );

    UPDATE public.nf_members
    SET address = CASE WHEN v_def_addr <> '' THEN v_def_addr ELSE address END,
        data = v_data,
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_m.id;

    RETURN jsonb_build_object('ok', true, 'savedAddresses', v_clean_list);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_member_save_addresses(text, jsonb, text, text) TO anon, authenticated, service_role;

-- 8. RPC TRANSFER STOK ANTAR CABANG (KIRIM IN-TRANSIT / REQUEST / 1-KLIK OWNER)
CREATE OR REPLACE FUNCTION public.nf_create_stock_transfer(
    p_from_branch_id text,
    p_to_branch_id text,
    p_mode text DEFAULT 'send',
    p_items jsonb DEFAULT '[]'::jsonb,
    p_note text DEFAULT '',
    p_actor text DEFAULT 'Kasir',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_from text := lower(trim(COALESCE(p_from_branch_id, '')));
    v_to text := lower(trim(COALESCE(p_to_branch_id, '')));
    v_mode text := lower(trim(COALESCE(p_mode, 'send')));
    v_id text := 'TRF-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDDHH24MISS') || '-' || substr(md5(random()::text), 1, 4);
    v_code text := 'TRF-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'MMDD-HH24MI');
    v_status text;
    v_item jsonb;
    v_pid text;
    v_qty numeric;
    v_prod public.nf_inventory%ROWTYPE;
    v_bi public.nf_branch_inventory%ROWTYPE;
    v_unit_cost numeric := 0;
    v_div numeric := 1;
    v_line_val numeric := 0;
    v_total_val numeric := 0;
    v_clean_items jsonb := '[]'::jsonb;
    v_now timestamptz := now();
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat membuat transfer stok.';
    END IF;
    IF v_from = '' OR v_to = '' OR v_from = v_to THEN
        RAISE EXCEPTION 'CABANG_TIDAK_VALID: Cabang asal dan cabang tujuan harus berbeda.';
    END IF;
    IF jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'ITEM_KOSONG: Pilih minimal 1 produk untuk ditransfer.';
    END IF;

    v_status := CASE
        WHEN v_mode = 'request' THEN 'requested'
        WHEN v_mode = 'instant' THEN 'received'
        ELSE 'in_transit'
    END;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        v_pid := trim(COALESCE(v_item->>'productId', v_item->>'product_id', ''));
        v_qty := COALESCE((v_item->>'qty')::numeric, 0);
        IF v_pid = '' OR v_qty <= 0 THEN CONTINUE; END IF;

        SELECT * INTO v_prod FROM public.nf_inventory WHERE tenant_id = p_tenant_id AND id = v_pid LIMIT 1;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'NOT_FOUND: Produk % tidak ditemukan.', v_pid;
        END IF;

        SELECT * INTO v_bi FROM public.nf_branch_inventory
        WHERE tenant_id = p_tenant_id AND branch_id = v_from AND product_id = v_pid LIMIT 1;

        v_unit_cost := COALESCE(NULLIF(v_bi.cost, 0), v_prod.cost, 0);
        v_div := CASE WHEN lower(COALESCE(v_prod.unit, 'gram')) = 'gram' THEN 1000 ELSE 1 END;
        v_line_val := round((v_qty / v_div) * v_unit_cost);
        v_total_val := v_total_val + v_line_val;

        IF v_mode IN ('send', 'instant') THEN
            PERFORM public.nf_adjust_stock_atomic(
                p_product_id := v_pid,
                p_delta_qty := -v_qty,
                p_new_unit_cost := NULL,
                p_reason := 'Transfer Keluar ke ' || v_to || ' (' || v_code || ')',
                p_ref_id := v_id,
                p_actor := p_actor,
                p_prevent_negative := true,
                p_tenant_id := p_tenant_id,
                p_branch_id := v_from
            );
        END IF;

        IF v_mode = 'instant' THEN
            PERFORM public.nf_adjust_stock_atomic(
                p_product_id := v_pid,
                p_delta_qty := v_qty,
                p_new_unit_cost := CASE WHEN v_unit_cost > 0 THEN v_unit_cost ELSE NULL END,
                p_reason := 'Transfer Masuk dari ' || v_from || ' (' || v_code || ')',
                p_ref_id := v_id,
                p_actor := p_actor,
                p_prevent_negative := false,
                p_tenant_id := p_tenant_id,
                p_branch_id := v_to
            );
        END IF;

        v_clean_items := v_clean_items || jsonb_build_array(jsonb_build_object(
            'productId', v_pid,
            'name', COALESCE(v_prod.name, v_pid),
            'unit', COALESCE(v_prod.unit, 'Gram'),
            'qty', v_qty,
            'sentQty', v_qty,
            'receivedQty', CASE WHEN v_mode = 'instant' THEN v_qty ELSE NULL END,
            'unitCost', v_unit_cost,
            'lineCostValue', v_line_val
        ));
    END LOOP;

    IF jsonb_array_length(v_clean_items) = 0 THEN
        RAISE EXCEPTION 'ITEM_KOSONG: Tidak ada item valid dengan jumlah > 0.';
    END IF;

    INSERT INTO public.nf_stock_transfers (
        tenant_id, id, transfer_code, from_branch_id, to_branch_id, status,
        items, received_items, note, created_by, sent_by, received_by,
        sent_at, received_at, total_cost_value, shrinkage_count, data, created_at, updated_at
    ) VALUES (
        p_tenant_id, v_id, v_code, v_from, v_to, v_status,
        v_clean_items,
        CASE WHEN v_mode = 'instant' THEN v_clean_items ELSE '[]'::jsonb END,
        left(trim(COALESCE(p_note, '')), 260),
        COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
        CASE WHEN v_mode IN ('send', 'instant') THEN COALESCE(NULLIF(trim(p_actor), ''), 'Kasir') ELSE '' END,
        CASE WHEN v_mode = 'instant' THEN COALESCE(NULLIF(trim(p_actor), ''), 'Owner') ELSE '' END,
        CASE WHEN v_mode IN ('send', 'instant') THEN v_now ELSE NULL END,
        CASE WHEN v_mode = 'instant' THEN v_now ELSE NULL END,
        v_total_val,
        0,
        jsonb_build_object(
            'id', v_id, 'transferCode', v_code,
            'fromBranchId', v_from, 'toBranchId', v_to,
            'status', v_status, 'mode', v_mode,
            'items', v_clean_items,
            'receivedItems', CASE WHEN v_mode = 'instant' THEN v_clean_items ELSE '[]'::jsonb END,
            'note', left(trim(COALESCE(p_note, '')), 260),
            'createdBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
            'totalCostValue', v_total_val,
            'createdAt', v_now, 'updatedAt', v_now
        ),
        v_now, v_now
    );

    RETURN jsonb_build_object(
        'ok', true, 'id', v_id, 'transferCode', v_code, 'status', v_status,
        'fromBranchId', v_from, 'toBranchId', v_to,
        'itemCount', jsonb_array_length(v_clean_items), 'totalCostValue', v_total_val
    );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_create_stock_transfer(text, text, text, jsonb, text, text, text) TO authenticated, service_role;

-- 9. RPC SETUJUI & KIRIM REQUEST TRANSFER STOK
CREATE OR REPLACE FUNCTION public.nf_dispatch_requested_transfer(
    p_transfer_id text,
    p_actor text DEFAULT 'Kasir',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_trf public.nf_stock_transfers%ROWTYPE;
    v_item jsonb;
    v_now timestamptz := now();
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar.';
    END IF;
    SELECT * INTO v_trf FROM public.nf_stock_transfers
    WHERE tenant_id = p_tenant_id AND id = p_transfer_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Transfer tidak ditemukan.'; END IF;
    IF v_trf.status <> 'requested' THEN
        RAISE EXCEPTION 'STATUS_INVALID: Transfer sudah berstatus %.', v_trf.status;
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_trf.items, '[]'::jsonb))
    LOOP
        PERFORM public.nf_adjust_stock_atomic(
            p_product_id := v_item->>'productId',
            p_delta_qty := -COALESCE((v_item->>'qty')::numeric, 0),
            p_new_unit_cost := NULL,
            p_reason := 'Transfer Keluar ke ' || v_trf.to_branch_id || ' (' || v_trf.transfer_code || ')',
            p_ref_id := v_trf.id,
            p_actor := p_actor,
            p_prevent_negative := true,
            p_tenant_id := p_tenant_id,
            p_branch_id := v_trf.from_branch_id
        );
    END LOOP;

    UPDATE public.nf_stock_transfers
    SET status = 'in_transit',
        sent_by = COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
        sent_at = v_now,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'status', 'in_transit', 'sentBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'), 'sentAt', v_now, 'updatedAt', v_now
        ),
        updated_at = v_now
    WHERE tenant_id = p_tenant_id AND id = v_trf.id;

    RETURN jsonb_build_object('ok', true, 'id', v_trf.id, 'status', 'in_transit');
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_dispatch_requested_transfer(text, text, text) TO authenticated, service_role;

-- 10. RPC TERIMA & TIMBANG ULANG TRANSFER STOK (OTOMATIS CATAT SUSUT JALAN KE nf_waste_logs!)
CREATE OR REPLACE FUNCTION public.nf_receive_stock_transfer(
    p_transfer_id text,
    p_received_items jsonb DEFAULT '[]'::jsonb,
    p_note text DEFAULT '',
    p_actor text DEFAULT 'Kasir',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_trf public.nf_stock_transfers%ROWTYPE;
    v_item jsonb;
    v_rec jsonb;
    v_pid text;
    v_sent_qty numeric;
    v_recv_qty numeric;
    v_diff numeric;
    v_unit_cost numeric;
    v_div numeric;
    v_shrink_cnt int := 0;
    v_final_items jsonb := '[]'::jsonb;
    v_now timestamptz := now();
    v_waste_id text;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat menerima transfer stok.';
    END IF;

    SELECT * INTO v_trf FROM public.nf_stock_transfers
    WHERE tenant_id = p_tenant_id AND id = p_transfer_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Data transfer tidak ditemukan.'; END IF;
    IF v_trf.status <> 'in_transit' THEN
        RAISE EXCEPTION 'STATUS_INVALID: Transfer ini berstatus "%" (bukan Dalam Perjalanan).', v_trf.status;
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_trf.items, '[]'::jsonb))
    LOOP
        v_pid := v_item->>'productId';
        v_sent_qty := COALESCE((v_item->>'sentQty')::numeric, (v_item->>'qty')::numeric, 0);
        v_unit_cost := COALESCE((v_item->>'unitCost')::numeric, 0);
        v_recv_qty := v_sent_qty;

        IF jsonb_typeof(p_received_items) = 'array' THEN
            SELECT r INTO v_rec
            FROM jsonb_array_elements(p_received_items) r
            WHERE COALESCE(r->>'productId', r->>'product_id') = v_pid
            LIMIT 1;
            IF v_rec IS NOT NULL AND (v_rec->>'receivedQty') IS NOT NULL THEN
                v_recv_qty := GREATEST(0, (v_rec->>'receivedQty')::numeric);
            END IF;
        END IF;

        IF v_recv_qty > 0 THEN
            PERFORM public.nf_adjust_stock_atomic(
                p_product_id := v_pid,
                p_delta_qty := v_recv_qty,
                p_new_unit_cost := CASE WHEN v_unit_cost > 0 THEN v_unit_cost ELSE NULL END,
                p_reason := 'Transfer Masuk dari ' || v_trf.from_branch_id || ' (' || v_trf.transfer_code || ')',
                p_ref_id := v_trf.id,
                p_actor := p_actor,
                p_prevent_negative := false,
                p_tenant_id := p_tenant_id,
                p_branch_id := v_trf.to_branch_id
            );
        END IF;

        v_diff := v_sent_qty - v_recv_qty;
        IF v_diff > 0 THEN
            v_shrink_cnt := v_shrink_cnt + 1;
            v_div := CASE WHEN lower(COALESCE(v_item->>'unit', 'gram')) = 'gram' THEN 1000 ELSE 1 END;
            v_waste_id := 'WST-TRF-' || substr(md5(v_trf.id || ':' || v_pid), 1, 10);
            BEGIN
                INSERT INTO public.nf_waste_logs (
                    tenant_id, branch_id, id, waste_date, product_id, product_name, qty, unit, loss_value, reason, data, updated_at
                ) VALUES (
                    p_tenant_id, v_trf.to_branch_id, v_waste_id, v_now,
                    v_pid, COALESCE(v_item->>'name', v_pid), v_diff, COALESCE(v_item->>'unit', 'Gram'),
                    round((v_diff / v_div) * v_unit_cost),
                    'Susut Transfer ' || v_trf.transfer_code || ' (' || v_trf.from_branch_id || ' -> ' || v_trf.to_branch_id || ')',
                    jsonb_build_object(
                        'id', v_waste_id, 'branchId', v_trf.to_branch_id,
                        'date', v_now, 'productId', v_pid, 'productName', COALESCE(v_item->>'name', v_pid),
                        'qty', v_diff, 'unit', COALESCE(v_item->>'unit', 'Gram'),
                        'lossValue', round((v_diff / v_div) * v_unit_cost),
                        'reason', 'Susut Transfer ' || v_trf.transfer_code,
                        'actor', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir')
                    ),
                    v_now
                ) ON CONFLICT DO NOTHING;
            EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
            END;
        END IF;

        v_final_items := v_final_items || jsonb_build_array(
            v_item || jsonb_build_object('receivedQty', v_recv_qty, 'shrinkageQty', GREATEST(0, v_diff))
        );
    END LOOP;

    UPDATE public.nf_stock_transfers
    SET status = 'received',
        received_items = v_final_items,
        received_by = COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
        received_at = v_now,
        shrinkage_count = v_shrink_cnt,
        note = CASE WHEN trim(COALESCE(p_note, '')) <> '' THEN left(trim(note || ' | Terima: ' || trim(p_note)), 300) ELSE note END,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'status', 'received',
            'receivedItems', v_final_items,
            'receivedBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'),
            'receivedAt', v_now,
            'shrinkageCount', v_shrink_cnt,
            'updatedAt', v_now
        ),
        updated_at = v_now
    WHERE tenant_id = p_tenant_id AND id = v_trf.id;

    RETURN jsonb_build_object('ok', true, 'id', v_trf.id, 'status', 'received', 'shrinkageCount', v_shrink_cnt);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_receive_stock_transfer(text, jsonb, text, text, text) TO authenticated, service_role;

-- 11. RPC BATALKAN TRANSFER STOK (OTOMATIS KEMBALIKAN STOK BILA SUDAH IN-TRANSIT)
CREATE OR REPLACE FUNCTION public.nf_cancel_stock_transfer(
    p_transfer_id text,
    p_reason text DEFAULT 'Dibatalkan',
    p_actor text DEFAULT 'Kasir',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_trf public.nf_stock_transfers%ROWTYPE;
    v_item jsonb;
    v_now timestamptz := now();
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar.';
    END IF;
    SELECT * INTO v_trf FROM public.nf_stock_transfers
    WHERE tenant_id = p_tenant_id AND id = p_transfer_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Transfer tidak ditemukan.'; END IF;
    IF v_trf.status NOT IN ('requested', 'in_transit') THEN
        RAISE EXCEPTION 'STATUS_INVALID: Transfer sudah % dan tidak bisa dibatalkan.', v_trf.status;
    END IF;

    IF v_trf.status = 'in_transit' THEN
        FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_trf.items, '[]'::jsonb))
        LOOP
            PERFORM public.nf_adjust_stock_atomic(
                p_product_id := v_item->>'productId',
                p_delta_qty := COALESCE((v_item->>'sentQty')::numeric, (v_item->>'qty')::numeric, 0),
                p_new_unit_cost := NULL,
                p_reason := 'Batal Transfer (' || v_trf.transfer_code || ')',
                p_ref_id := v_trf.id,
                p_actor := p_actor,
                p_prevent_negative := false,
                p_tenant_id := p_tenant_id,
                p_branch_id := v_trf.from_branch_id
            );
        END LOOP;
    END IF;

    UPDATE public.nf_stock_transfers
    SET status = 'cancelled',
        note = left(trim(note || ' | Batal: ' || COALESCE(NULLIF(trim(p_reason), ''), 'Dibatalkan')), 300),
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'status', 'cancelled', 'cancelledBy', COALESCE(NULLIF(trim(p_actor), ''), 'Kasir'), 'updatedAt', v_now
        ),
        updated_at = v_now
    WHERE tenant_id = p_tenant_id AND id = v_trf.id;

    RETURN jsonb_build_object('ok', true, 'id', v_trf.id, 'status', 'cancelled');
END;
$function$;

GRANT EXECUTE ON FUNCTION public.nf_cancel_stock_transfer(text, text, text, text) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';

SELECT 'Migrasi NutriFresh v163.0 (Multi-Cabang + Buku Alamat + Transfer Stok) BERHASIL!' AS status;
