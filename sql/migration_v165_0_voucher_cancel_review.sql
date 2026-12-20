-- ============================================================================
-- NUTRIFRESH v165.0 — KODE VOUCHER PROMO MANUAL, BATAL PESANAN MANDIRI
-- & RATING / ULASAN BUAH (+ BONUS POIN MEMBER)
-- Aman dijalankan berulang kali (idempotent).
-- Mendukung RPC Flutter Customer App v2.1.0+9 dan menu Voucher POS v165.0.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Tabel Kode Voucher Promo Manual (misal: DURIAN10, SEGAR15K, HEMAT50)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.nf_promo_codes (
    id text PRIMARY KEY,
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    code text NOT NULL,
    title text NOT NULL,
    description text NOT NULL DEFAULT '',
    discount_rp numeric NOT NULL DEFAULT 0 CHECK (discount_rp >= 0),
    min_spend numeric NOT NULL DEFAULT 0 CHECK (min_spend >= 0),
    max_uses integer NOT NULL DEFAULT 0 CHECK (max_uses >= 0),
    used_count integer NOT NULL DEFAULT 0 CHECK (used_count >= 0),
    expires_at timestamptz NULL,
    active boolean NOT NULL DEFAULT true,
    created_by text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_nf_promo_codes_tenant_code_uniq
    ON public.nf_promo_codes (tenant_id, upper(code));

CREATE INDEX IF NOT EXISTS idx_nf_promo_codes_tenant_active
    ON public.nf_promo_codes (tenant_id, active, expires_at)
    WHERE active = true;

ALTER TABLE public.nf_promo_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nf_promo_codes FROM PUBLIC, anon;

DROP POLICY IF EXISTS "nf_promo_codes_staff_all" ON public.nf_promo_codes;
CREATE POLICY "nf_promo_codes_staff_all"
ON public.nf_promo_codes
FOR ALL
TO authenticated
USING (public.nf_can_manage_promo_v160(tenant_id))
WITH CHECK (public.nf_can_manage_promo_v160(tenant_id));

-- ----------------------------------------------------------------------------
-- 2. Tabel Rating & Ulasan Pesanan / Buah (1 ulasan per pesanan selesai)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.nf_order_reviews (
    id text PRIMARY KEY,
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    order_code text NOT NULL,
    rating integer NOT NULL CHECK (rating BETWEEN 1 AND 5),
    tags text[] NOT NULL DEFAULT '{}'::text[],
    comment text NOT NULL DEFAULT '',
    product_names text[] NOT NULL DEFAULT '{}'::text[],
    reviewer_name text NOT NULL DEFAULT 'Pelanggan',
    member_id text NULL,
    bonus_points integer NOT NULL DEFAULT 0 CHECK (bonus_points >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_nf_order_reviews_tenant_order_uniq
    ON public.nf_order_reviews (tenant_id, upper(order_code));

CREATE INDEX IF NOT EXISTS idx_nf_order_reviews_tenant_created
    ON public.nf_order_reviews (tenant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_nf_order_reviews_products_gin
    ON public.nf_order_reviews USING gin (product_names);

ALTER TABLE public.nf_order_reviews ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "nf_order_reviews_public_read" ON public.nf_order_reviews;
CREATE POLICY "nf_order_reviews_public_read"
ON public.nf_order_reviews
FOR SELECT
TO anon, authenticated
USING (true);

REVOKE INSERT, UPDATE, DELETE ON public.nf_order_reviews FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 3. RPC Publik: Validasi Kode Voucher Manual (Promo Toko atau Voucher Member)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_validate_voucher_code(
    p_code text,
    p_subtotal numeric DEFAULT 0,
    p_phone text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_clean text := upper(trim(COALESCE(p_code, '')));
    v_sub numeric := GREATEST(0, COALESCE(p_subtotal, 0));
    v_phone text := public.nf_norm_phone(p_phone);
    v_promo public.nf_promo_codes%ROWTYPE;
    v_mv public.nf_member_vouchers%ROWTYPE;
    v_disc numeric := 0;
BEGIN
    IF v_clean = '' THEN
        RETURN jsonb_build_object('ok', false, 'error', 'Masukkan kode voucher terlebih dahulu.');
    END IF;

    -- Cek 1: Kode Voucher Promo Manual (nf_promo_codes)
    SELECT * INTO v_promo
    FROM public.nf_promo_codes pc
    WHERE pc.tenant_id = p_tenant_id
      AND upper(pc.code) = v_clean
    LIMIT 1;

    IF FOUND THEN
        IF NOT COALESCE(v_promo.active, false) THEN
            RETURN jsonb_build_object('ok', false, 'error', 'Kode voucher "' || v_clean || '" sedang tidak aktif.');
        END IF;
        IF v_promo.expires_at IS NOT NULL AND v_promo.expires_at < now() THEN
            RETURN jsonb_build_object('ok', false, 'error', 'Kode voucher "' || v_clean || '" sudah kedaluwarsa.');
        END IF;
        IF COALESCE(v_promo.max_uses, 0) > 0 AND COALESCE(v_promo.used_count, 0) >= v_promo.max_uses THEN
            RETURN jsonb_build_object('ok', false, 'error', 'Kuota kode voucher "' || v_clean || '" sudah habis.');
        END IF;
        IF v_sub < COALESCE(v_promo.min_spend, 0) THEN
            RETURN jsonb_build_object(
                'ok', false,
                'error', 'Minimal belanja Rp ' || to_char(v_promo.min_spend, 'FM999,999,999') || ' untuk memakai kode "' || v_clean || '".'
            );
        END IF;
        v_disc := LEAST(v_sub, GREATEST(0, COALESCE(v_promo.discount_rp, 0)));
        RETURN jsonb_build_object(
            'ok', true,
            'source', 'promo_code',
            'code', v_promo.code,
            'title', v_promo.title,
            'description', COALESCE(v_promo.description, ''),
            'discount_rp', v_disc,
            'raw_discount_rp', COALESCE(v_promo.discount_rp, 0),
            'min_spend', COALESCE(v_promo.min_spend, 0)
        );
    END IF;

    -- Cek 2: Fallback Voucher Pribadi Member (hanya bila nomor WA cocok)
    IF v_phone <> '' AND to_regclass('public.nf_member_vouchers') IS NOT NULL THEN
        SELECT * INTO v_mv
        FROM public.nf_member_vouchers mv
        WHERE mv.tenant_id = p_tenant_id
          AND upper(trim(mv.voucher_code)) = v_clean
          AND public.nf_norm_phone(mv.member_phone) = v_phone
        LIMIT 1;

        IF FOUND THEN
            IF COALESCE(v_mv.status, '') <> 'active' THEN
                RETURN jsonb_build_object('ok', false, 'error', 'Voucher member "' || v_clean || '" sudah terpakai atau tidak aktif.');
            END IF;
            IF v_mv.expires_at IS NOT NULL AND v_mv.expires_at < now() THEN
                RETURN jsonb_build_object('ok', false, 'error', 'Voucher member "' || v_clean || '" sudah kedaluwarsa.');
            END IF;
            IF v_sub < COALESCE(v_mv.min_spend, 0) THEN
                RETURN jsonb_build_object(
                    'ok', false,
                    'error', 'Minimal belanja Rp ' || to_char(v_mv.min_spend, 'FM999,999,999') || ' untuk memakai voucher "' || v_clean || '".'
                );
            END IF;
            IF EXISTS (
                SELECT 1 FROM public.nf_online_orders o
                WHERE o.tenant_id = p_tenant_id
                  AND upper(trim(COALESCE(o.voucher_code, ''))) = v_clean
                  AND o.order_status NOT IN ('Selesai', 'Dibatalkan', 'Dibatalkan (VOID)')
            ) THEN
                RETURN jsonb_build_object('ok', false, 'error', 'Voucher "' || v_clean || '" sedang dipakai di pesanan aktif lain.');
            END IF;
            v_disc := LEAST(v_sub, GREATEST(0, COALESCE(v_mv.discount_rp, 0)));
            RETURN jsonb_build_object(
                'ok', true,
                'source', 'member_voucher',
                'code', upper(trim(v_mv.voucher_code)),
                'title', COALESCE(NULLIF(v_mv.title, ''), 'Voucher Member'),
                'description', '',
                'discount_rp', v_disc,
                'raw_discount_rp', COALESCE(v_mv.discount_rp, 0),
                'min_spend', COALESCE(v_mv.min_spend, 0)
            );
        END IF;
    END IF;

    RETURN jsonb_build_object('ok', false, 'error', 'Kode voucher "' || v_clean || '" tidak ditemukan atau sudah tidak berlaku.');
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_validate_voucher_code(text, numeric, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_validate_voucher_code(text, numeric, text, text) TO anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. RPC Staf (Owner / Kepala Toko): CRUD Kode Voucher Promo Manual di POS
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_admin_list_promo_codes(
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_rows jsonb := '[]'::jsonb;
BEGIN
    IF NOT public.nf_can_manage_promo_v160(p_tenant_id)
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Pengelolaan kode voucher khusus Owner atau Kepala Toko.';
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pc.id,
        'code', pc.code,
        'title', pc.title,
        'description', pc.description,
        'discountRp', pc.discount_rp,
        'minSpend', pc.min_spend,
        'maxUses', pc.max_uses,
        'usedCount', pc.used_count,
        'expiresAt', pc.expires_at,
        'active', pc.active,
        'createdBy', pc.created_by,
        'createdAt', pc.created_at,
        'updatedAt', pc.updated_at
    ) ORDER BY pc.active DESC, pc.created_at DESC), '[]'::jsonb)
    INTO v_rows
    FROM public.nf_promo_codes pc
    WHERE pc.tenant_id = p_tenant_id;

    RETURN jsonb_build_object('ok', true, 'rows', v_rows);
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_admin_upsert_promo_code(
    p_id text DEFAULT '',
    p_code text DEFAULT '',
    p_title text DEFAULT '',
    p_description text DEFAULT '',
    p_discount_rp numeric DEFAULT 0,
    p_min_spend numeric DEFAULT 0,
    p_max_uses integer DEFAULT 0,
    p_expires_at timestamptz DEFAULT NULL,
    p_active boolean DEFAULT true,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_id text := trim(COALESCE(p_id, ''));
    v_code text := upper(regexp_replace(trim(COALESCE(p_code, '')), '\s+', '', 'g'));
    v_title text := left(trim(COALESCE(p_title, '')), 120);
    v_desc text := left(trim(COALESCE(p_description, '')), 300);
    v_disc numeric := GREATEST(0, ROUND(COALESCE(p_discount_rp, 0)));
    v_min numeric := GREATEST(0, ROUND(COALESCE(p_min_spend, 0)));
    v_max integer := GREATEST(0, COALESCE(p_max_uses, 0));
    v_actor text := left(COALESCE(auth.jwt()->>'email', 'Admin'), 120);
    v_saved public.nf_promo_codes%ROWTYPE;
BEGIN
    IF NOT public.nf_can_manage_promo_v160(p_tenant_id)
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya Owner atau Kepala Toko yang dapat membuat/mengubah kode voucher.';
    END IF;

    IF v_code !~ '^[A-Z0-9_-]{3,32}$' THEN
        RAISE EXCEPTION 'INVALID_CODE: Kode voucher harus 3-32 karakter (huruf, angka, - atau _ tanpa spasi).';
    END IF;
    IF length(v_title) < 2 THEN
        RAISE EXCEPTION 'INVALID_TITLE: Nama/judul promo wajib diisi.';
    END IF;
    IF v_disc <= 0 THEN
        RAISE EXCEPTION 'INVALID_DISCOUNT: Nominal potongan diskon (Rp) harus lebih dari 0.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.nf_promo_codes pc
        WHERE pc.tenant_id = p_tenant_id
          AND upper(pc.code) = v_code
          AND (v_id = '' OR pc.id <> v_id)
    ) THEN
        RAISE EXCEPTION 'DUPLICATE_CODE: Kode voucher "%" sudah dipakai. Gunakan kode lain.', v_code;
    END IF;

    IF v_id = '' THEN
        v_id := 'PRM-' || upper(encode(extensions.gen_random_bytes(4), 'hex'));
    END IF;

    INSERT INTO public.nf_promo_codes (
        id, tenant_id, code, title, description, discount_rp, min_spend,
        max_uses, expires_at, active, created_by, created_at, updated_at
    ) VALUES (
        v_id, p_tenant_id, v_code, v_title, v_desc, v_disc, v_min,
        v_max, p_expires_at, COALESCE(p_active, true), v_actor, now(), now()
    )
    ON CONFLICT (id) DO UPDATE SET
        code = EXCLUDED.code,
        title = EXCLUDED.title,
        description = EXCLUDED.description,
        discount_rp = EXCLUDED.discount_rp,
        min_spend = EXCLUDED.min_spend,
        max_uses = EXCLUDED.max_uses,
        expires_at = EXCLUDED.expires_at,
        active = EXCLUDED.active,
        updated_at = now()
    WHERE public.nf_promo_codes.tenant_id = p_tenant_id
    RETURNING * INTO v_saved;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Kode voucher tidak ditemukan di tenant ini.';
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'row', jsonb_build_object(
            'id', v_saved.id,
            'code', v_saved.code,
            'title', v_saved.title,
            'description', v_saved.description,
            'discountRp', v_saved.discount_rp,
            'minSpend', v_saved.min_spend,
            'maxUses', v_saved.max_uses,
            'usedCount', v_saved.used_count,
            'expiresAt', v_saved.expires_at,
            'active', v_saved.active,
            'createdBy', v_saved.created_by,
            'createdAt', v_saved.created_at,
            'updatedAt', v_saved.updated_at
        )
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_admin_toggle_promo_code(
    p_id text,
    p_active boolean,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_id text := trim(COALESCE(p_id, ''));
BEGIN
    IF NOT public.nf_can_manage_promo_v160(p_tenant_id)
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya Owner atau Kepala Toko yang dapat mengubah status voucher.';
    END IF;

    UPDATE public.nf_promo_codes
    SET active = COALESCE(p_active, false),
        updated_at = now()
    WHERE tenant_id = p_tenant_id AND id = v_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Kode voucher tidak ditemukan.';
    END IF;

    RETURN jsonb_build_object('ok', true, 'id', v_id, 'active', COALESCE(p_active, false));
END;
$function$;

CREATE OR REPLACE FUNCTION public.nf_admin_delete_promo_code(
    p_id text,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_id text := trim(COALESCE(p_id, ''));
BEGIN
    IF NOT public.nf_can_manage_promo_v160(p_tenant_id)
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya Owner atau Kepala Toko yang dapat menghapus kode voucher.';
    END IF;

    DELETE FROM public.nf_promo_codes
    WHERE tenant_id = p_tenant_id AND id = v_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'NOT_FOUND: Kode voucher tidak ditemukan.';
    END IF;

    RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_admin_list_promo_codes(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_admin_list_promo_codes(text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.nf_admin_upsert_promo_code(text, text, text, text, numeric, numeric, integer, timestamptz, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_admin_upsert_promo_code(text, text, text, text, numeric, numeric, integer, timestamptz, boolean, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.nf_admin_toggle_promo_code(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_admin_toggle_promo_code(text, boolean, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.nf_admin_delete_promo_code(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_admin_delete_promo_code(text, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Perbarui nf_submit_online_order agar kode promo manual ikut tervalidasi
--    secara atomik & mengurangi kuota (used_count) saat order dibuat.
-- ----------------------------------------------------------------------------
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

    IF v_vch_code <> '' THEN
        -- Prioritas 1: Voucher Pribadi Member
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
            -- Prioritas 2: Kode Voucher Promo Manual (nf_promo_codes)
            SELECT * INTO v_promo
            FROM public.nf_promo_codes pc
            WHERE pc.tenant_id = p_tenant_id
              AND upper(pc.code) = v_vch_code
            LIMIT 1
            FOR UPDATE;

            IF FOUND AND COALESCE(v_promo.active, false) = true
               AND (v_promo.expires_at IS NULL OR v_promo.expires_at >= now())
               AND (COALESCE(v_promo.max_uses, 0) = 0 OR COALESCE(v_promo.used_count, 0) < v_promo.max_uses)
               AND v_gross >= COALESCE(v_promo.min_spend, 0) THEN
                v_vch_id := v_promo.id;
                v_vch_source := 'promo_code';
                v_vch_title := COALESCE(NULLIF(v_promo.title, ''), v_vch_title);
                v_vch_disc := LEAST(v_gross, GREATEST(0, COALESCE(v_promo.discount_rp, 0)));

                UPDATE public.nf_promo_codes
                SET used_count = COALESCE(used_count, 0) + 1,
                    updated_at = now()
                WHERE id = v_promo.id;
            ELSE
                v_vch_code := '';
                v_vch_title := '';
                v_vch_disc := 0;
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
        'branchId', COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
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
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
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

GRANT EXECUTE ON FUNCTION public.nf_submit_online_order(text, text, jsonb, text, text, text, text, text, numeric, text, text, text) TO anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. RPC Pelanggan: Batalkan Pesanan Mandiri (hanya selama "Menunggu Timbang")
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_customer_cancel_order(
    p_order_id text,
    p_receipt_token text,
    p_reason text DEFAULT 'Dibatalkan oleh pelanggan',
    p_tenant_id text DEFAULT 'nutrifresh'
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

    IF COALESCE(v_row.order_status, '') NOT ILIKE '%timbang%' THEN
        RETURN jsonb_build_object(
            'ok', false,
            'error', 'Pesanan berstatus "' || COALESCE(v_row.order_status, '-') || '" tidak dapat dibatalkan sendiri. Hubungi WhatsApp toko.'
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

    -- Kembalikan kuota kode promo manual bila pesanan sempat memakai promo_code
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

REVOKE ALL ON FUNCTION public.nf_customer_cancel_order(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_customer_cancel_order(text, text, text, text) TO anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. RPC Pelanggan: Kirim Rating & Ulasan Buah (+5 Poin Bonus untuk Member)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_submit_order_review(
    p_order_code text,
    p_receipt_token text,
    p_rating integer,
    p_tags text[] DEFAULT '{}'::text[],
    p_comment text DEFAULT '',
    p_product_names text[] DEFAULT '{}'::text[],
    p_reviewer_name text DEFAULT 'Pelanggan',
    p_tenant_id text DEFAULT 'nutrifresh'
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
    v_prods text[] := COALESCE(p_product_names, '{}'::text[]);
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

    IF array_length(v_tags, 1) > 10 THEN
        v_tags := v_tags[1:10];
    END IF;
    IF array_length(v_prods, 1) > 30 THEN
        v_prods := v_prods[1:30];
    END IF;

    v_rev_id := 'REV-' || upper(encode(extensions.gen_random_bytes(5), 'hex'));

    -- Beri bonus +5 poin otomatis bila pesanan terhubung ke member terdaftar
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

REVOKE ALL ON FUNCTION public.nf_submit_order_review(text, text, integer, text[], text, text[], text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_submit_order_review(text, text, integer, text[], text, text[], text, text) TO anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. RPC Publik (Baca): Ambil Rating & Ulasan Produk untuk Halaman Detail Buah
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.nf_get_product_reviews(
    p_product_name text,
    p_limit integer DEFAULT 20,
    p_tenant_id text DEFAULT 'nutrifresh'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_pname text := trim(COALESCE(p_product_name, ''));
    v_lim integer := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
    v_avg numeric := 0;
    v_cnt integer := 0;
    v_reviews jsonb := '[]'::jsonb;
BEGIN
    IF v_pname = '' THEN
        RETURN jsonb_build_object('ok', true, 'avg_rating', 0, 'total_reviews', 0, 'reviews', '[]'::jsonb);
    END IF;

    SELECT
        COALESCE(ROUND(AVG(r.rating)::numeric, 1), 0),
        COUNT(*)::integer
    INTO v_avg, v_cnt
    FROM public.nf_order_reviews r
    WHERE r.tenant_id = p_tenant_id
      AND EXISTS (
          SELECT 1 FROM unnest(r.product_names) pn
          WHERE lower(trim(pn)) = lower(v_pname)
      );

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', q.id,
        'rating', q.rating,
        'tags', q.tags,
        'comment', q.comment,
        'reviewerName', q.reviewer_name,
        'createdAt', q.created_at
    )), '[]'::jsonb)
    INTO v_reviews
    FROM (
        SELECT r.id, r.rating, r.tags, r.comment, r.reviewer_name, r.created_at
        FROM public.nf_order_reviews r
        WHERE r.tenant_id = p_tenant_id
          AND EXISTS (
              SELECT 1 FROM unnest(r.product_names) pn
              WHERE lower(trim(pn)) = lower(v_pname)
          )
        ORDER BY r.created_at DESC
        LIMIT v_lim
    ) q;

    RETURN jsonb_build_object(
        'ok', true,
        'avg_rating', v_avg,
        'total_reviews', v_cnt,
        'reviews', v_reviews
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_get_product_reviews(text, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nf_get_product_reviews(text, integer, text) TO anon, authenticated, service_role;
