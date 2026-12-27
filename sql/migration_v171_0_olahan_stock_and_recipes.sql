-- Migration v171.0: Wadah Olahan (Buah Kematangan) + Auto-Prioritas (Olahan -> Display) + Resep 14 Jus Standar Staff
-- 1. Tambah kolom `olahan_stock` di `nf_branch_inventory` & `nf_inventory` (tanpa menambah SKU duplikat!)
-- 2. Upgrade `nf_adjust_stock_atomic` & `nf_batch_adjust_stock_atomic` mendukung `source_mode = 'olahan_first'` & `'olahan_only'`
-- 3. Buat RPC atomik `nf_move_to_olahan` untuk memindahkan buah kematangan dari Rak Display -> Wadah Olahan (+ opsional buang busuk)
-- 4. Isi resep standar 14 menu Jus aktif (130 gr buah + 1 Cup Jus 16oz + 25 gr Gula + 150 gr Es Batu + 15 ml SKM)
--    dan metadata default Thinwall (Rp 2.000) pada 3 menu Buah Potong aktif.

BEGIN;

-- ============================================================================
-- 1. Tambah Kolom olahan_stock pada nf_branch_inventory & nf_inventory
-- ============================================================================
ALTER TABLE public.nf_branch_inventory
    ADD COLUMN IF NOT EXISTS olahan_stock numeric NOT NULL DEFAULT 0;

ALTER TABLE public.nf_inventory
    ADD COLUMN IF NOT EXISTS olahan_stock numeric NOT NULL DEFAULT 0;

-- ============================================================================
-- 2. Upgrade nf_adjust_stock_atomic mendukung p_source_mode ('display' | 'olahan_first' | 'olahan_only')
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_adjust_stock_atomic(
    p_product_id text,
    p_delta_qty numeric,
    p_new_unit_cost numeric DEFAULT NULL::numeric,
    p_reason text DEFAULT 'Penyesuaian'::text,
    p_ref_id text DEFAULT NULL::text,
    p_actor text DEFAULT 'Sistem'::text,
    p_prevent_negative boolean DEFAULT false,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text,
    p_source_mode text DEFAULT 'display'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_branch text := COALESCE(NULLIF(lower(trim(COALESCE(p_branch_id, ''))), ''), 'cabang-1');
    v_mode text := COALESCE(NULLIF(lower(trim(COALESCE(p_source_mode, ''))), ''), 'display');
    v_master public.nf_inventory%ROWTYPE;
    v_bi public.nf_branch_inventory%ROWTYPE;
    v_before numeric := 0;
    v_after numeric := 0;
    v_olahan_before numeric := 0;
    v_olahan_after numeric := 0;
    v_need numeric := 0;
    v_from_olahan numeric := 0;
    v_from_display numeric := 0;
    v_cost_before numeric := 0;
    v_cost_after numeric := 0;
    v_delta numeric := COALESCE(p_delta_qty, 0);
    v_unit_div numeric := 1;
    v_total_stock numeric := 0;
    v_total_olahan numeric := 0;
    v_log_reason text := COALESCE(p_reason, 'Penyesuaian');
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
        tenant_id, branch_id, product_id, stock, olahan_stock, min_stock, cost, active, data, updated_at
    ) VALUES (
        p_tenant_id,
        v_branch,
        p_product_id,
        CASE WHEN v_branch = 'cabang-1' THEN COALESCE(v_master.stock, 0) ELSE 0 END,
        CASE WHEN v_branch = 'cabang-1' THEN COALESCE(v_master.olahan_stock, 0) ELSE 0 END,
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
    v_olahan_before := COALESCE(v_bi.olahan_stock, 0);
    v_cost_before := COALESCE(NULLIF(v_bi.cost, 0), v_master.cost, 0);

    IF v_mode = 'olahan_only' THEN
        v_after := v_before;
        v_olahan_after := GREATEST(0, v_olahan_before + v_delta);
        v_log_reason := v_log_reason || ' [Wadah Olahan]';
    ELSIF v_mode = 'olahan_first' AND v_delta < 0 THEN
        v_need := abs(v_delta);
        v_from_olahan := LEAST(GREATEST(v_olahan_before, 0), v_need);
        v_from_display := v_need - v_from_olahan;
        v_olahan_after := v_olahan_before - v_from_olahan;
        v_after := v_before - v_from_display;
        IF p_prevent_negative AND v_after < 0 THEN
            RAISE EXCEPTION 'STOK_TIDAK_CUKUP: Stok "%" di % (Olahan % + Display %) tidak cukup dikurangi %.',
                COALESCE(v_master.name, p_product_id), v_branch, v_olahan_before, v_before, v_need;
        END IF;
        IF v_from_olahan > 0 AND v_from_display > 0 THEN
            v_log_reason := v_log_reason || format(' [Olahan -%s, Display -%s]', round(v_from_olahan, 2), round(v_from_display, 2));
        ELSIF v_from_olahan > 0 THEN
            v_log_reason := v_log_reason || format(' [Dari Olahan -%s]', round(v_from_olahan, 2));
        END IF;
    ELSE
        v_olahan_after := v_olahan_before;
        v_after := v_before + v_delta;
        IF p_prevent_negative AND v_delta < 0 AND v_after < 0 THEN
            RAISE EXCEPTION 'STOK_TIDAK_CUKUP: Stok "%" di % tersisa %, tidak cukup dikurangi %.',
                COALESCE(v_master.name, p_product_id), v_branch, v_before, abs(v_delta);
        END IF;
    END IF;

    -- Hitung modal HPP: jika stok display sebelum restock <= 0, langsung pakai harga modal baru
    v_cost_after := v_cost_before;
    IF v_mode = 'display' AND v_delta > 0 AND p_new_unit_cost IS NOT NULL AND p_new_unit_cost > 0 THEN
        v_unit_div := CASE WHEN lower(COALESCE(v_master.unit, 'gram')) = 'gram' THEN 1000 ELSE 1 END;
        IF v_before > 0 AND v_cost_before > 0 AND v_after > 0 THEN
            v_cost_after := round(
                (((v_before / v_unit_div) * v_cost_before) + ((v_delta / v_unit_div) * p_new_unit_cost))
                / NULLIF(v_after / v_unit_div, 0)
            );
        ELSE
            v_cost_after := round(p_new_unit_cost);
        END IF;
    END IF;

    UPDATE public.nf_branch_inventory
    SET stock = v_after,
        olahan_stock = v_olahan_after,
        cost = v_cost_after,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'id', v_branch || '__' || p_product_id,
            'branchId', v_branch,
            'productId', p_product_id,
            'stock', v_after,
            'olahanStock', v_olahan_after,
            'cost', v_cost_after,
            'updatedAt', now()
        ),
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND branch_id = v_branch AND product_id = p_product_id;

    SELECT COALESCE(SUM(stock), 0), COALESCE(SUM(olahan_stock), 0)
    INTO v_total_stock, v_total_olahan
    FROM public.nf_branch_inventory
    WHERE tenant_id = p_tenant_id AND product_id = p_product_id;

    UPDATE public.nf_inventory
    SET stock = v_total_stock,
        olahan_stock = v_total_olahan,
        cost = CASE WHEN v_branch = 'cabang-1' OR COALESCE(cost, 0) <= 0 THEN v_cost_after ELSE cost END,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'stock', v_total_stock,
            'olahanStock', v_total_olahan,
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
            v_log_reason, p_ref_id, COALESCE(p_actor, 'Sistem'), now()
        );
    EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
    END;

    RETURN jsonb_build_object(
        'ok', true,
        'product_id', p_product_id,
        'branch_id', v_branch,
        'stock_before', v_before,
        'stock_after', v_after,
        'olahan_before', v_olahan_before,
        'olahan_after', v_olahan_after,
        'from_olahan', v_from_olahan,
        'from_display', v_from_display,
        'total_stock_all_branches', v_total_stock,
        'total_olahan_all_branches', v_total_olahan,
        'cost_after', v_cost_after
    );
END;
$function$;

-- Hapus overload lama 9-parameter agar tidak bentrok dengan default parameter baru
DROP FUNCTION IF EXISTS public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text);
GRANT EXECUTE ON FUNCTION public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text, text) TO authenticated, service_role;

-- ============================================================================
-- 3. Upgrade nf_batch_adjust_stock_atomic meneruskan source_mode
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_batch_adjust_stock_atomic(
    p_items jsonb,
    p_reason text DEFAULT 'Transaksi Kasir'::text,
    p_ref_id text DEFAULT NULL::text,
    p_actor text DEFAULT 'Kasir'::text,
    p_prevent_negative boolean DEFAULT false,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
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
            p_branch_id := p_branch_id,
            p_source_mode := COALESCE(v_item->>'source_mode', 'display')
        );
        v_results := v_results || jsonb_build_array(v_res);
    END LOOP;
    RETURN v_results;
END;
$function$;

-- ============================================================================
-- 4. RPC Atomik Sortir Buah Kematangan (Display -> Wadah Olahan + opsional Busuk)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.nf_move_to_olahan(
    p_product_id text,
    p_olahan_qty numeric,
    p_waste_qty numeric DEFAULT 0,
    p_reason text DEFAULT 'Sortir Buah Kematangan ke Wadah Olahan'::text,
    p_ref_id text DEFAULT NULL::text,
    p_actor text DEFAULT 'Staff'::text,
    p_branch_id text DEFAULT 'cabang-1'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_branch text := COALESCE(NULLIF(lower(trim(COALESCE(p_branch_id, ''))), ''), 'cabang-1');
    v_olah numeric := GREATEST(COALESCE(p_olahan_qty, 0), 0);
    v_waste numeric := GREATEST(COALESCE(p_waste_qty, 0), 0);
    v_total_deduct numeric := v_olah + v_waste;
    v_res_disp jsonb;
    v_res_olah jsonb;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang boleh menyortir stok.';
    END IF;
    IF v_total_deduct <= 0 THEN
        RAISE EXCEPTION 'INVALID_QTY: Masukkan jumlah buah yang dipindah ke olahan atau dibuang.';
    END IF;

    v_res_disp := public.nf_adjust_stock_atomic(
        p_product_id := p_product_id,
        p_delta_qty := -v_total_deduct,
        p_reason := COALESCE(NULLIF(trim(p_reason), ''), 'Sortir ke Wadah Olahan'),
        p_ref_id := p_ref_id,
        p_actor := p_actor,
        p_prevent_negative := false,
        p_tenant_id := p_tenant_id,
        p_branch_id := v_branch,
        p_source_mode := 'display'
    );

    IF v_olah > 0 THEN
        v_res_olah := public.nf_adjust_stock_atomic(
            p_product_id := p_product_id,
            p_delta_qty := v_olah,
            p_reason := COALESCE(NULLIF(trim(p_reason), ''), 'Masuk Wadah Olahan'),
            p_ref_id := p_ref_id,
            p_actor := p_actor,
            p_prevent_negative := false,
            p_tenant_id := p_tenant_id,
            p_branch_id := v_branch,
            p_source_mode := 'olahan_only'
        );
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'product_id', p_product_id,
        'branch_id', v_branch,
        'moved_to_olahan', v_olah,
        'waste_qty', v_waste,
        'stock_after', COALESCE((v_res_olah ->> 'stock_after')::numeric, (v_res_disp ->> 'stock_after')::numeric, 0),
        'olahan_after', COALESCE((v_res_olah ->> 'olahan_after')::numeric, (v_res_disp ->> 'olahan_after')::numeric, 0)
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_move_to_olahan(text, numeric, numeric, text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_move_to_olahan(text, numeric, numeric, text, text, text, text, text) TO authenticated, service_role;

-- ============================================================================
-- 5. Aktifkan Susu (Bahan Jus) & Isi Resep Standar 14 Menu Jus (130gr buah + Cup 16oz + Gula + Es + SKM)
-- ============================================================================
UPDATE public.nf_inventory
SET active = true,
    data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', true),
    updated_at = now()
WHERE tenant_id = 'nutrifresh' AND id = 'PRD-MWIQ3423-VMO8';

UPDATE public.nf_branch_inventory
SET active = true, updated_at = now()
WHERE tenant_id = 'nutrifresh' AND product_id = 'PRD-MWIQ3423-VMO8';

DO $$
DECLARE
    v_base jsonb := jsonb_build_array(
        jsonb_build_object('id', 'PRD-MWIQ34QN-L1P4', 'name', 'Cup Jus', 'unit', 'Pcs', 'qty', 1, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ34DB-30W2', 'name', 'Gula Pasir (Bahan Jus)', 'unit', 'Gram', 'qty', 25, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ34JV-60SM', 'name', 'Es Batu', 'unit', 'Gram', 'qty', 150, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ3423-VMO8', 'name', 'Susu (Bahan Jus)', 'unit', 'ml', 'qty', 15, 'category', '📦 Bahan & Perlengkapan')
    );
    v_map jsonb := jsonb_build_array(
        jsonb_build_object('jid', 'buah-4',               'fid', 'PRD-MWIQ2RB9-QBHI', 'fname', 'Alpukat',                     'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-APEL',          'fid', 'PRD-MWIQ2SK1-SOQQ', 'fname', 'Apel Fuji',                   'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-BUAH-NAGA',     'fid', 'PRD-MWIQ2T25-494Q', 'fname', 'Buah Naga',                   'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-JERUK',         'fid', 'PRD-MWIQ2VYG-TQYD', 'fname', 'Jeruk Siemadu',               'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-KIWI-HIJAU',    'fid', 'NF-KIWI-GREEN',     'fname', 'Kiwi Green',                  'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-KIWI-ZESPRI',   'fid', 'NF-KIWI-GREEN',     'fname', 'Kiwi Green',                  'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-LEMON',         'fid', 'PRD-MWNB8R8N-GRLP', 'fname', 'Lemon',                       'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'PRD-MWSMDVJW-2E96',    'fid', 'NF-MANGGA-MANALAGI-B', 'fname', 'Mangga Manalagi (Grade B)','funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-MELON',         'fid', 'PRD-MWIQ2YZW-VOT8', 'fname', 'Melon Honey Globe',           'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-NANAS',         'fid', 'NF-NANAS-KELUD',    'fname', 'Nanas Kelud (Free Kupas)',    'funit', 'Pcs',  'fqty', 0.25),
        jsonb_build_object('jid', 'NF-JUS-PEAR',          'fid', 'PRD-MWIQ3093-83AA', 'fname', 'Pear Century',                'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-PISANG',        'fid', 'PRD-MWIQ311J-1AA0', 'fname', 'Pisang Cavendish',            'funit', 'Gram', 'fqty', 130),
        jsonb_build_object('jid', 'NF-JUS-SEMANGKA',      'fid', 'PRD-MWIQ31RV-7KQU', 'fname', 'Semangka Merah',              'funit', 'Gram', 'fqty', 130)
    );
    v_row jsonb;
    v_rec jsonb;
BEGIN
    FOR v_row IN SELECT * FROM jsonb_array_elements(v_map)
    LOOP
        v_rec := jsonb_build_array(
            jsonb_build_object(
                'id', v_row->>'fid',
                'name', v_row->>'fname',
                'unit', v_row->>'funit',
                'qty', (v_row->>'fqty')::numeric,
                'category', 'Buah'
            )
        ) || v_base;

        UPDATE public.nf_inventory
        SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('juiceRecipe', v_rec),
            updated_at = now()
        WHERE tenant_id = 'nutrifresh' AND id = v_row->>'jid';
    END LOOP;

    -- Jus Strawberry: isi bahan dasar dulu (buah strawberry aktif bisa ditambahkan saat stok tersedia)
    UPDATE public.nf_inventory
    SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('juiceRecipe', v_base),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh' AND id = 'NF-JUS-STRAWBERRY';

    -- Set default Thinwall metadata pada 3 menu Buah Potong aktif (Rumus staff: Harga - Thinwall Rp2.000/1.000 = Nilai Buah)
    UPDATE public.nf_inventory
    SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'cutFruitThinwallId', 'BHN-THINWALL-3K',
            'cutFruitThinwallFee', CASE WHEN id = 'NF-BUAH-POTONG-10K' THEN 1000 ELSE 2000 END,
            'cutFruitType', CASE WHEN id = 'NF-BUAH-POTONG-17K' THEN 'mix' ELSE 'single' END
        ),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh'
      AND id IN ('NF-BUAH-POTONG-10K', 'NF-BUAH-POTONG-15K', 'NF-BUAH-POTONG-17K');
END $$;

COMMIT;
