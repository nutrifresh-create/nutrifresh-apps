-- ============================================================================
-- NUTRIFRESH v167.1 — BUAH POTONG, THINWALL, SET KERANJANG PARSEL,
--                     FIX URL FOTO, BERSIHKAN DUPLIKAT & NAIKKAN STOK BARANG SAJA
-- ============================================================================
-- 100% AMAN UNTUK STOK & STATUS BUAH:
--   * Buah yang sebelumnya NON-AKTIF tetap NON-AKTIF (TIDAK diaktifkan).
--   * Stok semua buah TIDAK diubah / TIDAK ditambahkan.
--   * Penambahan stok otomatis HANYA berlaku untuk BARANG (📦 Bahan & Perlengkapan)
--     agar siap dipakai merakit parsel, jus & buah potong.
-- ============================================================================

DO $$
DECLARE
    v_has_branch_col boolean;
    v_has_branch_inv boolean;
    v_row jsonb;
    v_id text;
    v_name text;
    v_cat text;
    v_unit text;
    v_price numeric;
    v_cost numeric;
    v_stock numeric;
    v_min_stock numeric;
    v_barcode text;
    v_img text;
    v_bundle_qty integer;
    v_bundle_price numeric;
    v_parent_key text;
    v_is_tier boolean;
    v_is_supply boolean;
    v_is_parcel boolean;
    v_existing_id text;
    v_existing_active boolean;
    v_existing_data jsonb;
    v_merged_data jsonb;
    v_dup_rec record;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'nf_inventory' AND column_name = 'branch_id'
    ) INTO v_has_branch_col;

    SELECT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'nf_branch_inventory'
    ) INTO v_has_branch_inv;

    -- ========================================================================
    -- 1. UPDATE FOTO 8 BUAH BARU (HANYA UBAH URL FOTO — TIDAK UBAH ACTIVE / STOK!)
    -- ========================================================================
    FOR v_row IN SELECT * FROM jsonb_array_elements('[
        {"id": "PRD-MWIQ2SDP-JBMB", "name": "Apel Candy",        "img": "https://nutrifresh.my.id/assets/catalog/apel-candy.jpg?v=167"},
        {"id": "NF-JERUK-DECOPON",  "name": "Jeruk Decopon",     "img": "https://nutrifresh.my.id/assets/catalog/jeruk-decopon.jpg?v=167"},
        {"id": "PRD-MWIQ2W54-9KDY", "name": "Jeruk Wokam",       "img": "https://nutrifresh.my.id/assets/catalog/jeruk-wokam.jpg?v=167"},
        {"id": "PRD-MWIQ2T00-UAJZ", "name": "Beet Root",         "img": "https://nutrifresh.my.id/assets/catalog/beet-root.jpg?v=167"},
        {"id": "PRD-MWIQ2VYG-TQYD", "name": "Jeruk Siemadu",     "img": "https://nutrifresh.my.id/assets/catalog/jeruk-siemadu.jpg?v=167"},
        {"id": "NF-MANGGIS",        "name": "Manggis",           "img": "https://nutrifresh.my.id/assets/catalog/manggis.jpg?v=167"},
        {"id": "PRD-MWIQ2YZW-VOT8", "name": "Melon Honey Globe", "img": "https://nutrifresh.my.id/assets/catalog/melon-honey-globe.jpg?v=167"},
        {"id": "PRD-MWIQ317M-X5G1", "name": "Rambutan Stek",     "img": "https://nutrifresh.my.id/assets/catalog/rambutan-stek.jpg?v=167"}
    ]'::jsonb) LOOP
        UPDATE public.nf_inventory
        SET img_url = v_row->>'img',
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('img', v_row->>'img', 'imgUrl', v_row->>'img'),
            updated_at = now()
        WHERE tenant_id = 'nutrifresh'
          AND (
              id = v_row->>'id'
              OR lower(trim(COALESCE(name, data->>'name', ''))) = lower(trim(v_row->>'name'))
          );
    END LOOP;

    -- ========================================================================
    -- 2. NONAKTIFKAN DURIAN LOKAL LAMA AGAR TIDAK DOBEL
    -- ========================================================================
    UPDATE public.nf_inventory
    SET active = false,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', false),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh'
      AND id IN ('NF-DURIAN-LOKAL-BAWAH', 'NF-DURIAN-LOKAL-ATAS');

    IF v_has_branch_inv THEN
        UPDATE public.nf_branch_inventory
        SET active = false,
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', false),
            updated_at = now()
        WHERE tenant_id = 'nutrifresh'
          AND product_id IN ('NF-DURIAN-LOKAL-BAWAH', 'NF-DURIAN-LOKAL-ATAS');
    END IF;

    -- ========================================================================
    -- 3. UPSERT 7 DURIAN + 3 BUAH POTONG + 2 THINWALL + 6 SET KERANJANG PARSEL
    --    + 3 INDUK PARSEL + 14 SKU TIER HARGA PARSEL
    --    * BUAH eksisting: pertahankan status active & stok aslinya!
    --    * BUAH baru: stok awal 0 (tidak menambah stok buah palsu).
    --    * BARANG (Bahan & Perlengkapan): aktif & stok siap merakit (200-500).
    -- ========================================================================
    FOR v_row IN SELECT * FROM jsonb_array_elements('[
        {"id": "NF-DURIAN-MUSANGKING",  "name": "Durian Musangking",  "category": "Buah Impor", "unit": "Gram",  "price": 190000, "cost": 146000, "stock": 0, "minStock": 2000, "barcode": "20005", "img": "https://nutrifresh.my.id/assets/catalog/durian-musangking.jpg?v=167", "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-BAWOR",       "name": "Durian Bawor",       "category": "Buah Lokal", "unit": "Gram",  "price": 100000, "cost": 76000,  "stock": 0, "minStock": 2000, "barcode": "10006", "img": "https://nutrifresh.my.id/assets/catalog/durian-bawor.jpg?v=167",      "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-DURI-HITAM",  "name": "Durian Duri Hitam",  "category": "Buah Impor", "unit": "Gram",  "price": 220000, "cost": 169000, "stock": 0, "minStock": 2000, "barcode": "20055", "img": "https://nutrifresh.my.id/assets/catalog/durian-duri-hitam.jpg?v=167", "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-LOKAL-25K",   "name": "Durian Lokal 25rb",  "category": "Buah Lokal", "unit": "Butir", "price": 25000,  "cost": 19000,  "stock": 0, "minStock": 5,    "barcode": "10071", "img": "https://nutrifresh.my.id/assets/catalog/durian-lokal.jpg?v=167",      "bundleQty": 5, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-30K",   "name": "Durian Lokal 30rb",  "category": "Buah Lokal", "unit": "Butir", "price": 30000,  "cost": 23000,  "stock": 0, "minStock": 5,    "barcode": "10072", "img": "https://nutrifresh.my.id/assets/catalog/durian-lokal.jpg?v=167",      "bundleQty": 4, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-40K",   "name": "Durian Lokal 40rb",  "category": "Buah Lokal", "unit": "Butir", "price": 40000,  "cost": 30000,  "stock": 0, "minStock": 5,    "barcode": "10073", "img": "https://nutrifresh.my.id/assets/catalog/durian-lokal.jpg?v=167",      "bundleQty": 3, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-50K",   "name": "Durian Lokal 50rb",  "category": "Buah Lokal", "unit": "Butir", "price": 50000,  "cost": 38000,  "stock": 0, "minStock": 5,    "barcode": "10074", "img": "https://nutrifresh.my.id/assets/catalog/durian-lokal.jpg?v=167",      "bundleQty": 2, "bundlePrice": 100000},

        {"id": "NF-BUAH-POTONG-10K",    "name": "Buah Potong",        "category": "Buah Potong / Pack", "unit": "Pcs", "price": 10000, "cost": 7000,  "stock": 0, "minStock": 5, "barcode": "30001", "img": "https://nutrifresh.my.id/assets/catalog/buah-potong-10k.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-BUAH-POTONG-15K",    "name": "Paket Buah Potong",  "category": "Buah Potong / Pack", "unit": "Pcs", "price": 15000, "cost": 10500, "stock": 0, "minStock": 5, "barcode": "30002", "img": "https://nutrifresh.my.id/assets/catalog/paket-buah-potong-15k.jpg?v=167", "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-BUAH-POTONG-17K",    "name": "Buah Potong Mix",    "category": "Buah Potong / Pack", "unit": "Pcs", "price": 17000, "cost": 12000, "stock": 0, "minStock": 5, "barcode": "30003", "img": "https://nutrifresh.my.id/assets/catalog/buah-potong-mix-17k.jpg?v=167",   "bundleQty": 0, "bundlePrice": 0},

        {"id": "BHN-THINWALL-3K",       "name": "Thinwall 3rb",       "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 3000, "cost": 2000, "stock": 500, "minStock": 20, "barcode": "60011", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-THINWALL-5K",       "name": "Thinwall 5rb",       "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 5000, "cost": 3500, "stock": 500, "minStock": 20, "barcode": "60012", "img": "", "bundleQty": 0, "bundlePrice": 0},

        {"id": "BHN-PARCEL-SET-15K",    "name": "Keranjang + Bunga & Wrap 15rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 15000, "stock": 200, "minStock": 5, "barcode": "60101", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-PARCEL-SET-20K",    "name": "Keranjang + Bunga & Wrap 20rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 20000, "stock": 200, "minStock": 5, "barcode": "60102", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-PARCEL-SET-25K",    "name": "Keranjang + Bunga & Wrap 25rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 25000, "stock": 200, "minStock": 5, "barcode": "60103", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-PARCEL-SET-30K",    "name": "Keranjang + Bunga & Wrap 30rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 30000, "stock": 200, "minStock": 5, "barcode": "60104", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-PARCEL-SET-35K",    "name": "Keranjang + Bunga & Wrap 35rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 35000, "stock": 200, "minStock": 5, "barcode": "60105", "img": "", "bundleQty": 0, "bundlePrice": 0},
        {"id": "BHN-PARCEL-SET-40K",    "name": "Keranjang + Bunga & Wrap 40rb", "category": "📦 Bahan & Perlengkapan", "unit": "Pcs", "price": 0, "cost": 40000, "stock": 200, "minStock": 5, "barcode": "60106", "img": "", "bundleQty": 0, "bundlePrice": 0},

        {"id": "NF-PARCEL-PIRINGAN",      "name": "Parcel Piringan",      "category": "Parsel & Gift", "unit": "Pcs", "price": 50000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40002", "img": "https://nutrifresh.my.id/assets/catalog/parcel-piringan.jpg?v=167",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-KERANJANG",     "name": "Parcel Keranjang",     "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40001", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-BOX",           "name": "Parcel Box",           "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40003", "img": "https://nutrifresh.my.id/assets/catalog/parcel-box.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Box"},

        {"id": "NF-PARCEL-PIRINGAN-50K",   "name": "Parcel Piringan 50rb",   "category": "Parsel & Gift", "unit": "Pcs", "price": 50000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40101", "img": "https://nutrifresh.my.id/assets/catalog/parcel-piringan.jpg?v=167",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-PIRINGAN-75K",   "name": "Parcel Piringan 75rb",   "category": "Parsel & Gift", "unit": "Pcs", "price": 75000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40102", "img": "https://nutrifresh.my.id/assets/catalog/parcel-piringan.jpg?v=167",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-PIRINGAN-100K",  "name": "Parcel Piringan 100rb",  "category": "Parsel & Gift", "unit": "Pcs", "price": 100000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40103", "img": "https://nutrifresh.my.id/assets/catalog/parcel-piringan.jpg?v=167",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},

        {"id": "NF-PARCEL-KERANJANG-120K", "name": "Parcel Keranjang 120rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40201", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-150K", "name": "Parcel Keranjang 150rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 150000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40202", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-200K", "name": "Parcel Keranjang 200rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 200000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40203", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-250K", "name": "Parcel Keranjang 250rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 250000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40204", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-300K", "name": "Parcel Keranjang 300rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 300000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40205", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-350K", "name": "Parcel Keranjang 350rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 350000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40206", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-400K", "name": "Parcel Keranjang 400rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 400000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40207", "img": "https://nutrifresh.my.id/assets/catalog/parcel-keranjang.jpg?v=167", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},

        {"id": "NF-PARCEL-BOX-120K",       "name": "Parcel Box 120rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40301", "img": "https://nutrifresh.my.id/assets/catalog/parcel-box.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-150K",       "name": "Parcel Box 150rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 150000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40302", "img": "https://nutrifresh.my.id/assets/catalog/parcel-box.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-200K",       "name": "Parcel Box 200rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 200000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40303", "img": "https://nutrifresh.my.id/assets/catalog/parcel-box.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-250K",       "name": "Parcel Box 250rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 250000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40304", "img": "https://nutrifresh.my.id/assets/catalog/parcel-box.jpg?v=167",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"}
    ]'::jsonb) LOOP
        v_id := v_row->>'id';
        v_name := v_row->>'name';
        v_cat := v_row->>'category';
        v_unit := v_row->>'unit';
        v_price := COALESCE((v_row->>'price')::numeric, 0);
        v_cost := COALESCE((v_row->>'cost')::numeric, 0);
        v_stock := COALESCE((v_row->>'stock')::numeric, 0);
        v_min_stock := COALESCE((v_row->>'minStock')::numeric, 0);
        v_barcode := v_row->>'barcode';
        v_img := COALESCE(v_row->>'img', '');
        v_bundle_qty := COALESCE((v_row->>'bundleQty')::integer, 0);
        v_bundle_price := COALESCE((v_row->>'bundlePrice')::numeric, 0);
        v_parent_key := COALESCE(v_row->>'parcelParentKey', '');
        v_is_tier := COALESCE((v_row->>'parcelTierVariant')::boolean, false);
        v_is_supply := (lower(v_cat) LIKE '%bahan%' OR lower(v_cat) LIKE '%perlengkapan%');
        v_is_parcel := (lower(v_cat) LIKE '%parsel%' OR lower(v_cat) LIKE '%parcel%');

        v_existing_id := NULL;
        v_existing_active := true;
        v_existing_data := '{}'::jsonb;

        SELECT id, COALESCE(active, true), COALESCE(data, '{}'::jsonb)
        INTO v_existing_id, v_existing_active, v_existing_data
        FROM public.nf_inventory
        WHERE tenant_id = 'nutrifresh'
          AND (
              id = v_id
              OR lower(trim(COALESCE(name, data->>'name', ''))) = lower(trim(v_name))
          )
        ORDER BY (id = v_id) DESC
        LIMIT 1;

        IF v_existing_id IS NOT NULL THEN
            -- PENTING: Untuk buah eksisting, JANGAN aktifkan paksa bila sebelumnya non-aktif & JANGAN ubah stoknya!
            v_merged_data := v_existing_data || jsonb_build_object(
                'id', v_existing_id,
                'name', v_name,
                'category', v_cat,
                'unit', v_unit,
                'price', v_price,
                'cost', CASE WHEN v_cost > 0 THEN v_cost ELSE COALESCE((v_existing_data->>'cost')::numeric, 0) END,
                'bundleQty', v_bundle_qty,
                'bundlePrice', v_bundle_price,
                'active', CASE WHEN v_is_supply OR v_is_parcel THEN true ELSE v_existing_active END
            );
            IF v_img <> '' THEN
                v_merged_data := v_merged_data || jsonb_build_object('img', v_img, 'imgUrl', v_img);
            END IF;
            IF v_parent_key <> '' THEN
                v_merged_data := v_merged_data || jsonb_build_object(
                    'parcelParentKey', v_parent_key,
                    'parcelTierVariant', v_is_tier
                );
            END IF;

            UPDATE public.nf_inventory
            SET name = v_name,
                category = v_cat,
                unit = v_unit,
                price = v_price,
                cost = CASE WHEN v_cost > 0 THEN v_cost ELSE cost END,
                img_url = CASE WHEN v_img <> '' THEN v_img ELSE img_url END,
                active = CASE WHEN v_is_supply OR v_is_parcel THEN true ELSE v_existing_active END,
                data = v_merged_data,
                updated_at = now()
            WHERE tenant_id = 'nutrifresh' AND id = v_existing_id;

            IF v_has_branch_inv AND (v_is_supply OR v_is_parcel) THEN
                INSERT INTO public.nf_branch_inventory (
                    tenant_id, branch_id, product_id, stock, min_stock, cost, active, data, updated_at
                ) VALUES (
                    'nutrifresh', 'cabang-1', v_existing_id, v_stock, v_min_stock, v_cost, true,
                    jsonb_build_object('id', 'cabang-1__' || v_existing_id, 'branchId', 'cabang-1', 'productId', v_existing_id, 'stock', v_stock, 'active', true),
                    now()
                )
                ON CONFLICT (tenant_id, branch_id, product_id) DO UPDATE
                SET active = true,
                    cost = CASE WHEN v_cost > 0 THEN v_cost ELSE nf_branch_inventory.cost END,
                    updated_at = now();
            END IF;
        ELSE
            v_merged_data := jsonb_build_object(
                'id', v_id,
                'name', v_name,
                'category', v_cat,
                'unit', v_unit,
                'price', v_price,
                'cost', v_cost,
                'stock', v_stock,
                'minStock', v_min_stock,
                'barcode', v_barcode,
                'img', v_img,
                'imgUrl', v_img,
                'bundleQty', v_bundle_qty,
                'bundlePrice', v_bundle_price,
                'active', true
            );
            IF v_parent_key <> '' THEN
                v_merged_data := v_merged_data || jsonb_build_object(
                    'parcelParentKey', v_parent_key,
                    'parcelTierVariant', v_is_tier
                );
            END IF;

            IF v_has_branch_col THEN
                INSERT INTO public.nf_inventory (
                    tenant_id, branch_id, id, name, category, unit, barcode,
                    price, cost, stock, min_stock, active, img_url, data, updated_at
                ) VALUES (
                    'nutrifresh', 'cabang-1', v_id, v_name, v_cat, v_unit, v_barcode,
                    v_price, v_cost, v_stock, v_min_stock, true, NULLIF(v_img, ''), v_merged_data, now()
                ) ON CONFLICT (tenant_id, id) DO NOTHING;
            ELSE
                INSERT INTO public.nf_inventory (
                    tenant_id, id, name, category, unit, barcode,
                    price, cost, stock, min_stock, active, img_url, data, updated_at
                ) VALUES (
                    'nutrifresh', v_id, v_name, v_cat, v_unit, v_barcode,
                    v_price, v_cost, v_stock, v_min_stock, true, NULLIF(v_img, ''), v_merged_data, now()
                ) ON CONFLICT (tenant_id, id) DO NOTHING;
            END IF;

            IF v_has_branch_inv THEN
                INSERT INTO public.nf_branch_inventory (
                    tenant_id, branch_id, product_id, stock, min_stock, cost, active, data, updated_at
                ) VALUES (
                    'nutrifresh', 'cabang-1', v_id, v_stock, v_min_stock, v_cost, true,
                    jsonb_build_object('id', 'cabang-1__' || v_id, 'branchId', 'cabang-1', 'productId', v_id, 'stock', v_stock, 'active', true),
                    now()
                ) ON CONFLICT (tenant_id, branch_id, product_id) DO NOTHING;
            END IF;
        END IF;
    END LOOP;

    -- ========================================================================
    -- 4. NORMALISASI PATH FOTO RELATIF `assets/catalog/...` -> URL PENUH
    --    (Hanya mengubah img_url, TIDAK menyentuh active atau stock!)
    -- ========================================================================
    UPDATE public.nf_inventory
    SET img_url = 'https://nutrifresh.my.id/' || ltrim(img_url, '/'),
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'img', 'https://nutrifresh.my.id/' || ltrim(img_url, '/'),
            'imgUrl', 'https://nutrifresh.my.id/' || ltrim(img_url, '/')
        ),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh'
      AND img_url IS NOT NULL
      AND (img_url LIKE 'assets/%' OR img_url LIKE '/assets/%');

    -- ========================================================================
    -- 5. BERSIHKAN DUPLIKAT PRODUK / BAHAN AKTIF SECARA OTOMATIS (SOFT-DISABLE)
    --    Hanya memeriksa yang active = true; item non-aktif tidak disentuh!
    -- ========================================================================
    FOR v_dup_rec IN (
        WITH normalized AS (
            SELECT
                id,
                name,
                stock,
                img_url,
                updated_at,
                regexp_replace(
                    regexp_replace(
                        regexp_replace(
                            lower(trim(COALESCE(name, ''))),
                            'parsel', 'parcel', 'g'
                        ),
                        '([0-9]+)\s*k\b', '\1rb', 'g'
                    ),
                    '[^a-z0-9]+', '', 'g'
                ) AS norm_key
            FROM public.nf_inventory
            WHERE tenant_id = 'nutrifresh'
              AND active = true
        ),
        ranked AS (
            SELECT
                id,
                ROW_NUMBER() OVER (
                    PARTITION BY norm_key
                    ORDER BY
                        (id LIKE 'NF-%' OR id LIKE 'BHN-%') DESC,
                        (img_url IS NOT NULL AND img_url LIKE 'https://nutrifresh.my.id/%') DESC,
                        (img_url IS NOT NULL AND img_url NOT LIKE '%placehold%') DESC,
                        COALESCE(stock, 0) DESC,
                        updated_at DESC
                ) AS rn
            FROM normalized
            WHERE norm_key <> ''
        )
        SELECT id FROM ranked WHERE rn > 1
    ) LOOP
        UPDATE public.nf_inventory
        SET active = false,
            data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', false),
            updated_at = now()
        WHERE tenant_id = 'nutrifresh' AND id = v_dup_rec.id;

        IF v_has_branch_inv THEN
            UPDATE public.nf_branch_inventory
            SET active = false,
                data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', false),
                updated_at = now()
            WHERE tenant_id = 'nutrifresh' AND product_id = v_dup_rec.id;
        END IF;
    END LOOP;

    -- ========================================================================
    -- 6. NAIKKAN STOK KOSONG (<= 0) KHUSUS BARANG (📦 BAHAN & PERLENGKAPAN) SAJA!
    --    Stok BUAH (aktif maupun non-aktif) 100% TIDAK DISENTUH.
    -- ========================================================================
    UPDATE public.nf_inventory
    SET stock = CASE
            WHEN lower(COALESCE(unit, '')) IN ('gram', 'ml') THEN 100000
            ELSE 500
        END,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'stock', CASE
                WHEN lower(COALESCE(unit, '')) IN ('gram', 'ml') THEN 100000
                ELSE 500
            END
        ),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh'
      AND active = true
      AND COALESCE(stock, 0) <= 0
      AND (
          lower(COALESCE(category, '')) LIKE '%bahan%'
          OR lower(COALESCE(category, '')) LIKE '%perlengkapan%'
      );

    IF v_has_branch_inv THEN
        -- Sinkronkan stok kosong KHUSUS Bahan & Perlengkapan ke cabang-1 (BUKAN buah!)
        INSERT INTO public.nf_branch_inventory (
            tenant_id, branch_id, product_id, stock, min_stock, cost, active, data, updated_at
        )
        SELECT
            'nutrifresh', 'cabang-1', i.id, COALESCE(i.stock, 0), COALESCE(i.min_stock, 0), COALESCE(i.cost, 0), true,
            jsonb_build_object('id', 'cabang-1__' || i.id, 'branchId', 'cabang-1', 'productId', i.id, 'stock', COALESCE(i.stock, 0), 'active', true),
            now()
        FROM public.nf_inventory i
        WHERE i.tenant_id = 'nutrifresh'
          AND i.active = true
          AND (
              lower(COALESCE(i.category, '')) LIKE '%bahan%'
              OR lower(COALESCE(i.category, '')) LIKE '%perlengkapan%'
          )
        ON CONFLICT (tenant_id, branch_id, product_id) DO UPDATE
        SET stock = CASE
                WHEN COALESCE(nf_branch_inventory.stock, 0) <= 0 AND EXCLUDED.stock > 0 THEN EXCLUDED.stock
                ELSE nf_branch_inventory.stock
            END,
            active = true,
            data = COALESCE(nf_branch_inventory.data, '{}'::jsonb) || jsonb_build_object(
                'stock', CASE
                    WHEN COALESCE(nf_branch_inventory.stock, 0) <= 0 AND EXCLUDED.stock > 0 THEN EXCLUDED.stock
                    ELSE nf_branch_inventory.stock
                END,
                'active', true
            ),
            updated_at = now();
    END IF;
END $$;

NOTIFY pgrst, 'reload schema';

-- Ringkasan hasil pengecekan setelah migrasi:
SELECT
    COUNT(*) FILTER (WHERE active = true) AS total_produk_aktif,
    COUNT(*) FILTER (WHERE active = false) AS total_produk_nonaktif_tetap_aman,
    COUNT(*) FILTER (WHERE active = true AND (lower(COALESCE(category,'')) LIKE '%bahan%' OR lower(COALESCE(category,'')) LIKE '%perlengkapan%')) AS total_barang_bahan,
    COUNT(*) FILTER (WHERE active = true AND (lower(COALESCE(category,'')) LIKE '%bahan%' OR lower(COALESCE(category,'')) LIKE '%perlengkapan%') AND COALESCE(stock,0) <= 0) AS sisa_barang_bahan_kosong,
    COUNT(*) FILTER (WHERE active = true AND lower(COALESCE(category,'')) NOT LIKE '%bahan%' AND lower(COALESCE(category,'')) NOT LIKE '%perlengkapan%' AND (img_url IS NULL OR trim(img_url) = '' OR img_url LIKE '%placehold%')) AS sisa_buah_tanpa_foto
FROM public.nf_inventory
WHERE tenant_id = 'nutrifresh';
