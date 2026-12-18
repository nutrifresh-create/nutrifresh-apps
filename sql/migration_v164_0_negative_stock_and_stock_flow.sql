-- ============================================================================
-- NUTRIFRESH v164.0 — DUKUNGAN STOK MINUS SEMENTARA (BARANG BARU TURUN)
-- & RPC LAPORAN PERGERAKAN BUAH KELUAR-MASUK (SEMUA PRODUK)
-- Aman dijalankan berulang kali (idempotent).
-- ============================================================================

-- 1. Pastikan tabel nf_stock_logs & indeks periode tersedia untuk laporan keluar-masuk
CREATE TABLE IF NOT EXISTS public.nf_stock_logs (
    id bigserial PRIMARY KEY,
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    branch_id text NOT NULL DEFAULT 'cabang-1',
    product_id text NOT NULL,
    product_name text DEFAULT '',
    delta_qty numeric NOT NULL DEFAULT 0,
    stock_before numeric NOT NULL DEFAULT 0,
    stock_after numeric NOT NULL DEFAULT 0,
    cost_after numeric DEFAULT 0,
    reason text DEFAULT 'Penyesuaian',
    ref_id text,
    actor text DEFAULT 'Sistem',
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_nf_stock_logs_tenant_created
    ON public.nf_stock_logs (tenant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_nf_stock_logs_tenant_prod_created
    ON public.nf_stock_logs (tenant_id, product_id, created_at DESC);

-- 2. Perbarui nf_adjust_stock_atomic:
--    Jika p_prevent_negative = false (mode kasir jual stok minus / barang baru turun),
--    JANGAN dipaksa menjadi 0! Simpan angka minus sebenarnya agar saat kulak masuk,
--    saldo stok otomatis terpotong melunasi minus (mis. -20 Kg + 50 Kg = +30 Kg).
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

    -- Hitung modal HPP: jika stok sebelum restock <= 0 (kosong atau minus), langsung pakai harga modal baru
    v_cost_after := v_cost_before;
    IF v_delta > 0 AND p_new_unit_cost IS NOT NULL AND p_new_unit_cost > 0 THEN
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

-- 3. RPC Laporan Buah Keluar-Masuk (Seluruh Produk + Filter Periode & Cabang)
CREATE OR REPLACE FUNCTION public.nf_get_stock_movements_report(
    p_start timestamptz DEFAULT NULL,
    p_end timestamptz DEFAULT NULL,
    p_branch_id text DEFAULT '',
    p_product_id text DEFAULT '',
    p_limit integer DEFAULT 600,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_branch text := NULLIF(lower(trim(COALESCE(p_branch_id, ''))), '');
    v_prod text := NULLIF(trim(COALESCE(p_product_id, '')), '');
    v_lim int := LEAST(GREATEST(COALESCE(p_limit, 600), 1), 1500);
    v_rows jsonb := '[]'::jsonb;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melihat laporan keluar-masuk buah.';
    END IF;

    IF to_regclass('public.nf_stock_logs') IS NULL THEN
        RETURN jsonb_build_object('ok', true, 'rows', '[]'::jsonb);
    END IF;

    SELECT COALESCE(jsonb_agg(row_data), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT jsonb_build_object(
            'id', s.id,
            'branch_id', COALESCE(s.branch_id, 'cabang-1'),
            'product_id', s.product_id,
            'product_name', COALESCE(NULLIF(s.product_name, ''), inv.name, s.product_id),
            'unit', COALESCE(inv.unit, 'Gram'),
            'category', COALESCE(inv.category, 'Buah Lokal'),
            'delta_qty', COALESCE(s.delta_qty, 0),
            'stock_before', COALESCE(s.stock_before, 0),
            'stock_after', COALESCE(s.stock_after, 0),
            'cost_after', COALESCE(s.cost_after, 0),
            'reason', COALESCE(s.reason, '-'),
            'ref_id', COALESCE(s.ref_id, ''),
            'actor', COALESCE(s.actor, 'Sistem'),
            'created_at', s.created_at
        ) AS row_data
        FROM public.nf_stock_logs s
        LEFT JOIN public.nf_inventory inv
          ON inv.tenant_id = s.tenant_id AND inv.id = s.product_id
        WHERE s.tenant_id = p_tenant_id
          AND (p_start IS NULL OR s.created_at >= p_start)
          AND (p_end IS NULL OR s.created_at <= p_end)
          AND (v_branch IS NULL OR lower(COALESCE(s.branch_id, 'cabang-1')) = v_branch)
          AND (v_prod IS NULL OR s.product_id = v_prod)
        ORDER BY s.created_at DESC
        LIMIT v_lim
    ) q;

    RETURN jsonb_build_object('ok', true, 'rows', COALESCE(v_rows, '[]'::jsonb));
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.nf_get_stock_movements_report(timestamptz, timestamptz, text, text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_get_stock_movements_report(timestamptz, timestamptz, text, text, integer, text) TO authenticated, service_role;
