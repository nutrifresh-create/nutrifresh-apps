-- ============================================================================
-- NUTRIFRESH v166.0 — FOTO 8 BUAH BARU + 7 VARIAN DURIAN + 14 SKU HARGA PARSEL
-- ============================================================================
-- Aman dijalankan berkali-kali (100% Idempotent).
-- TIDAK menghapus data transaksi lama, stok buah lama, ataupun pesanan aktif.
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
    v_existing_id text;
    v_existing_data jsonb;
    v_merged_data jsonb;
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
    -- 1. UPDATE FOTO 8 BUAH YANG SEBELUMNYA BELUM BERFOTO (NULL / PLACEHOLD)
    -- ========================================================================
    FOR v_row IN SELECT * FROM jsonb_array_elements('[
        {"id": "PRD-MWIQ2SDP-JBMB", "name": "Apel Candy",        "img": "assets/catalog/apel-candy.jpg"},
        {"id": "NF-JERUK-DECOPON",  "name": "Jeruk Decopon",     "img": "assets/catalog/jeruk-decopon.jpg"},
        {"id": "PRD-MWIQ2W54-9KDY", "name": "Jeruk Wokam",       "img": "assets/catalog/jeruk-wokam.jpg"},
        {"id": "PRD-MWIQ2T00-UAJZ", "name": "Beet Root",         "img": "assets/catalog/beet-root.jpg"},
        {"id": "PRD-MWIQ2VYG-TQYD", "name": "Jeruk Siemadu",     "img": "assets/catalog/jeruk-siemadu.jpg"},
        {"id": "NF-MANGGIS",        "name": "Manggis",           "img": "assets/catalog/manggis.jpg"},
        {"id": "PRD-MWIQ2YZW-VOT8", "name": "Melon Honey Globe", "img": "assets/catalog/melon-honey-globe.jpg"},
        {"id": "PRD-MWIQ317M-X5G1", "name": "Rambutan Stek",     "img": "assets/catalog/rambutan-stek.jpg"}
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
    -- 2. NONAKTIFKAN VARIAN DURIAN LOKAL LAMA AGAR TIDAK DOBEL (RIWAYAT AMAN)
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
    -- 3. UPSERT 7 VARIAN DURIAN RESMI + 3 KARTU INDUK PARSEL + 14 SKU TIER PARSEL
    -- ========================================================================
    FOR v_row IN SELECT * FROM jsonb_array_elements('[
        {"id": "NF-DURIAN-MUSANGKING",  "name": "Durian Musangking",  "category": "Buah Impor", "unit": "Gram",  "price": 190000, "cost": 146000, "stock": 1000000, "minStock": 2000, "barcode": "20005", "img": "assets/catalog/durian-musangking.jpg", "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-BAWOR",       "name": "Durian Bawor",       "category": "Buah Lokal", "unit": "Gram",  "price": 100000, "cost": 76000,  "stock": 1000000, "minStock": 2000, "barcode": "10006", "img": "assets/catalog/durian-bawor.jpg",      "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-DURI-HITAM",  "name": "Durian Duri Hitam",  "category": "Buah Impor", "unit": "Gram",  "price": 220000, "cost": 169000, "stock": 1000000, "minStock": 2000, "barcode": "20055", "img": "assets/catalog/durian-duri-hitam.jpg", "bundleQty": 0, "bundlePrice": 0},
        {"id": "NF-DURIAN-LOKAL-25K",   "name": "Durian Lokal 25rb",  "category": "Buah Lokal", "unit": "Butir", "price": 25000,  "cost": 19000,  "stock": 100,     "minStock": 5,    "barcode": "10071", "img": "assets/catalog/durian-lokal.jpg",      "bundleQty": 5, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-30K",   "name": "Durian Lokal 30rb",  "category": "Buah Lokal", "unit": "Butir", "price": 30000,  "cost": 23000,  "stock": 100,     "minStock": 5,    "barcode": "10072", "img": "assets/catalog/durian-lokal.jpg",      "bundleQty": 4, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-40K",   "name": "Durian Lokal 40rb",  "category": "Buah Lokal", "unit": "Butir", "price": 40000,  "cost": 30000,  "stock": 100,     "minStock": 5,    "barcode": "10073", "img": "assets/catalog/durian-lokal.jpg",      "bundleQty": 3, "bundlePrice": 100000},
        {"id": "NF-DURIAN-LOKAL-50K",   "name": "Durian Lokal 50rb",  "category": "Buah Lokal", "unit": "Butir", "price": 50000,  "cost": 38000,  "stock": 100,     "minStock": 5,    "barcode": "10074", "img": "assets/catalog/durian-lokal.jpg",      "bundleQty": 2, "bundlePrice": 100000},

        {"id": "NF-PARCEL-PIRINGAN",      "name": "Parcel Piringan",      "category": "Parsel & Gift", "unit": "Pcs", "price": 50000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40002", "img": "assets/catalog/parcel-piringan.jpg",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-KERANJANG",     "name": "Parcel Keranjang",     "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40001", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-BOX",           "name": "Parcel Box",           "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40003", "img": "assets/catalog/parcel-box.jpg",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": false, "parcelParentKey": "Parcel Box"},

        {"id": "NF-PARCEL-PIRINGAN-50K",   "name": "Parcel Piringan 50rb",   "category": "Parsel & Gift", "unit": "Pcs", "price": 50000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40101", "img": "assets/catalog/parcel-piringan.jpg",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-PIRINGAN-75K",   "name": "Parcel Piringan 75rb",   "category": "Parsel & Gift", "unit": "Pcs", "price": 75000,  "cost": 0, "stock": 0, "minStock": 0, "barcode": "40102", "img": "assets/catalog/parcel-piringan.jpg",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},
        {"id": "NF-PARCEL-PIRINGAN-100K",  "name": "Parcel Piringan 100rb",  "category": "Parsel & Gift", "unit": "Pcs", "price": 100000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40103", "img": "assets/catalog/parcel-piringan.jpg",  "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Piringan"},

        {"id": "NF-PARCEL-KERANJANG-120K", "name": "Parcel Keranjang 120rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40201", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-150K", "name": "Parcel Keranjang 150rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 150000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40202", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-200K", "name": "Parcel Keranjang 200rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 200000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40203", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-250K", "name": "Parcel Keranjang 250rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 250000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40204", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-300K", "name": "Parcel Keranjang 300rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 300000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40205", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-350K", "name": "Parcel Keranjang 350rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 350000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40206", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},
        {"id": "NF-PARCEL-KERANJANG-400K", "name": "Parcel Keranjang 400rb", "category": "Parsel & Gift", "unit": "Pcs", "price": 400000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40207", "img": "assets/catalog/parcel-keranjang.jpg", "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Keranjang"},

        {"id": "NF-PARCEL-BOX-120K",       "name": "Parcel Box 120rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 120000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40301", "img": "assets/catalog/parcel-box.jpg",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-150K",       "name": "Parcel Box 150rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 150000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40302", "img": "assets/catalog/parcel-box.jpg",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-200K",       "name": "Parcel Box 200rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 200000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40303", "img": "assets/catalog/parcel-box.jpg",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"},
        {"id": "NF-PARCEL-BOX-250K",       "name": "Parcel Box 250rb",       "category": "Parsel & Gift", "unit": "Pcs", "price": 250000, "cost": 0, "stock": 0, "minStock": 0, "barcode": "40304", "img": "assets/catalog/parcel-box.jpg",       "bundleQty": 0, "bundlePrice": 0, "parcelTierVariant": true, "parcelParentKey": "Parcel Box"}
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
        v_img := v_row->>'img';
        v_bundle_qty := COALESCE((v_row->>'bundleQty')::integer, 0);
        v_bundle_price := COALESCE((v_row->>'bundlePrice')::numeric, 0);
        v_parent_key := COALESCE(v_row->>'parcelParentKey', '');
        v_is_tier := COALESCE((v_row->>'parcelTierVariant')::boolean, false);

        v_existing_id := NULL;
        v_existing_data := '{}'::jsonb;

        SELECT id, COALESCE(data, '{}'::jsonb)
        INTO v_existing_id, v_existing_data
        FROM public.nf_inventory
        WHERE tenant_id = 'nutrifresh'
          AND (
              id = v_id
              OR lower(trim(COALESCE(name, data->>'name', ''))) = lower(trim(v_name))
          )
        ORDER BY (id = v_id) DESC
        LIMIT 1;

        IF v_existing_id IS NOT NULL THEN
            v_merged_data := v_existing_data || jsonb_build_object(
                'id', v_existing_id,
                'name', v_name,
                'category', v_cat,
                'unit', v_unit,
                'price', v_price,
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

            UPDATE public.nf_inventory
            SET name = v_name,
                category = v_cat,
                unit = v_unit,
                price = v_price,
                cost = CASE WHEN COALESCE(cost, 0) <= 0 AND v_cost > 0 THEN v_cost ELSE cost END,
                img_url = v_img,
                active = true,
                data = v_merged_data,
                updated_at = now()
            WHERE tenant_id = 'nutrifresh' AND id = v_existing_id;

            IF v_has_branch_inv THEN
                INSERT INTO public.nf_branch_inventory (
                    tenant_id, branch_id, product_id, stock, min_stock, cost, active, data, updated_at
                ) VALUES (
                    'nutrifresh', 'cabang-1', v_existing_id, v_stock, v_min_stock, v_cost, true,
                    jsonb_build_object('id', 'cabang-1__' || v_existing_id, 'branchId', 'cabang-1', 'productId', v_existing_id, 'stock', v_stock, 'active', true),
                    now()
                )
                ON CONFLICT (tenant_id, branch_id, product_id) DO UPDATE
                SET active = true, updated_at = now();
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
                    v_price, v_cost, v_stock, v_min_stock, true, v_img, v_merged_data, now()
                ) ON CONFLICT (tenant_id, id) DO NOTHING;
            ELSE
                INSERT INTO public.nf_inventory (
                    tenant_id, id, name, category, unit, barcode,
                    price, cost, stock, min_stock, active, img_url, data, updated_at
                ) VALUES (
                    'nutrifresh', v_id, v_name, v_cat, v_unit, v_barcode,
                    v_price, v_cost, v_stock, v_min_stock, true, v_img, v_merged_data, now()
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
END $$;

NOTIFY pgrst, 'reload schema';

SELECT 'Update NutriFresh v166.0 (8 Foto Buah + 7 Durian + 14 SKU Parsel) BERHASIL!' AS status;
