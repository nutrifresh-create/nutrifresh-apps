-- ============================================================================
-- NUTRIFRESH v160.21 — PERBAIKAN KEAMANAN RLS, RPC TUKAR POIN & PO PARSEL
-- Aman dijalankan berulang (idempotent).
-- ============================================================================

-- 1. Perketat helper izin promo & broadcast (tambah filter tenant_id pada security_config)
CREATE OR REPLACE FUNCTION public.nf_can_manage_promo_v160(p_tenant_id text DEFAULT 'nutrifresh'::text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.nf_settings s
        WHERE s.id = 'security_config'
          AND COALESCE(s.tenant_id, 'nutrifresh') = COALESCE(p_tenant_id, 'nutrifresh')
          AND lower(trim(COALESCE(s.data->>'ownerEmail', ''))) <> ''
          AND lower(trim(COALESCE(s.data->>'ownerEmail', ''))) = lower(trim(COALESCE(auth.jwt()->>'email', '')))
    )
    OR EXISTS (
        SELECT 1 FROM public.nf_employees e
        WHERE COALESCE(e.tenant_id, 'nutrifresh') = COALESCE(p_tenant_id, 'nutrifresh')
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) <> ''
          AND lower(trim(COALESCE(e.email, e.data->>'email', ''))) = lower(trim(COALESCE(auth.jwt()->>'email', '')))
          AND COALESCE(e.status, e.data->>'status', 'Aktif') <> 'Non-Aktif'
          AND (
              lower(COALESCE(e.role, e.data->>'role', '')) LIKE '%owner%'
              OR lower(COALESCE(e.role, e.data->>'role', '')) LIKE '%kepala toko%'
              OR lower(COALESCE(e.role, e.data->>'role', '')) LIKE '%admin%'
              OR COALESCE(e.data->>'isDeviceAccount', 'false') = 'true'
              OR lower(COALESCE(e.name, '')) LIKE '%perangkat kasir%'
              OR lower(COALESCE(e.email, '')) LIKE 'kasir.%'
          )
    );
$$;

-- 2. Perbaiki RLS & constraint unik nf_point_rewards agar hadiah non-aktif tidak bocor ke publik
--    dan upsert (tenant_id, id) langsung sukses tanpa 400 retry.
DO $$
BEGIN
    IF to_regclass('public.nf_point_rewards') IS NOT NULL THEN
        ALTER TABLE public.nf_point_rewards ENABLE ROW LEVEL SECURITY;

        IF NOT EXISTS (
            SELECT 1 FROM pg_constraint
            WHERE conrelid = 'public.nf_point_rewards'::regclass
              AND conname = 'nf_point_rewards_tenant_id_id_key'
        ) THEN
            ALTER TABLE public.nf_point_rewards
                ADD CONSTRAINT nf_point_rewards_tenant_id_id_key UNIQUE (tenant_id, id);
        END IF;

        DROP POLICY IF EXISTS "nf_point_rewards_read_all" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "public_read_active_point_rewards" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "nf_point_rewards_public_read" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "staff_manage_point_rewards" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "nf_point_rewards_staff_write" ON public.nf_point_rewards;

        CREATE POLICY "nf_point_rewards_public_read"
        ON public.nf_point_rewards
        FOR SELECT
        TO anon, authenticated
        USING (active = true OR public.nf_is_active_staff_t6(tenant_id));

        CREATE POLICY "nf_point_rewards_staff_write"
        ON public.nf_point_rewards
        FOR ALL
        TO authenticated
        USING (public.nf_can_manage_promo_v160(tenant_id))
        WITH CHECK (public.nf_can_manage_promo_v160(tenant_id));
    END IF;
END $$;

-- 3. Pastikan RLS nf_wa_broadcast_queue menggunakan helper aman
DO $$
BEGIN
    IF to_regclass('public.nf_wa_broadcast_queue') IS NOT NULL THEN
        ALTER TABLE public.nf_wa_broadcast_queue ENABLE ROW LEVEL SECURITY;
        DROP POLICY IF EXISTS "nf_wa_bc_queue_staff_all" ON public.nf_wa_broadcast_queue;
        CREATE POLICY "nf_wa_bc_queue_staff_all"
        ON public.nf_wa_broadcast_queue
        FOR ALL
        TO authenticated
        USING (public.nf_can_manage_promo_v160(tenant_id))
        WITH CHECK (public.nf_can_manage_promo_v160(tenant_id));
    END IF;
END $$;

-- 4. Perbaiki nf_submit_online_order: scope idempotency ke nomor HP & bersihkan kunci lama > 30 hari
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
    v_vch_disc numeric := 0;
    v_vch public.nf_member_vouchers%ROWTYPE;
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
            v_vch_title := COALESCE(NULLIF(v_vch.title, ''), v_vch_title);
            IF v_vch.reward_type = 'voucher_rp' THEN
                v_vch_disc := LEAST(v_gross, GREATEST(0, COALESCE(v_vch.discount_rp, 0)));
            END IF;
        ELSE
            v_vch_code := '';
            v_vch_title := '';
            v_vch_disc := 0;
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

-- 5. Perbaiki nf_submit_parcel_order: simpan p_note + isi 4 kolom relasional (institution, member_id, source, delivery_time) + scope idempotency ke HP
CREATE OR REPLACE FUNCTION public.nf_submit_parcel_order(
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb,
    p_institution text DEFAULT '',
    p_note text DEFAULT '',
    p_payment_plan text DEFAULT 'Konfirmasi WA',
    p_branch_id text DEFAULT 'cabang-1',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_idem text := left(trim(COALESCE(p_idempotency_key, '')), 120);
    v_idem_scoped text := '';
    v_cached jsonb;
    v_res jsonb;
    v_name text := left(trim(COALESCE(p_customer_name, '')), 100);
    v_phone text := public.nf_norm_phone(p_customer_phone);
    v_inst text := left(trim(COALESCE(p_institution, '')), 140);
    v_note text := left(trim(COALESCE(p_note, '')), 500);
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
        v_clean_items := v_clean_items || jsonb_build_array(v_item || jsonb_build_object(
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

    v_code := 'PO-' || to_char(now() AT TIME ZONE 'Asia/Jakarta', 'YYMMDD') || '-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
    v_token := upper(substr(md5(random()::text || v_code || clock_timestamp()::text), 1, 6));
    v_id := v_code;

    v_payload := jsonb_build_object(
        'id', v_id,
        'orderCode', v_code,
        'receiptToken', v_token,
        'branchId', COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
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
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        v_code, v_name, v_phone,
        v_inst, v_member_id, 'web', v_first_date, v_first_time,
        v_total, 0, 'Belum Bayar', 'Menunggu Konfirmasi', v_clean_items, v_payload
    );

    v_mirror := public.nf_build_po_online_mirror(
        v_code, v_token, v_name, v_phone, v_inst, v_member_id,
        COALESCE(NULLIF(trim(p_payment_plan), ''), 'Konfirmasi WA'),
        v_first_date, v_first_time, v_total, v_clean_items,
        COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
        'PO Menunggu Konfirmasi', 'Belum Bayar', 0
    );
    IF v_note <> '' THEN
        v_mirror := v_mirror || jsonb_build_object('note', v_note);
    END IF;

    INSERT INTO public.nf_online_orders (
        id, tenant_id, branch_id, order_code, receipt_token,
        customer_name, customer_phone, delivery_mode, address, payment_method,
        member_id, estimated_total, final_total, shipping_fee, order_status, items, order_chat, data
    ) VALUES (
        v_id, p_tenant_id, COALESCE(NULLIF(trim(p_branch_id), ''), 'cabang-1'),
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
$$;

GRANT EXECUTE ON FUNCTION public.nf_submit_parcel_order(text, text, jsonb, text, text, text, text, text, text) TO anon, authenticated, service_role;

-- 6. Hapus overload lama 4-arg nf_member_redeem_reward agar bebas PGRST203 & dukung SES: pada p_pin atau p_session_token
DROP FUNCTION IF EXISTS public.nf_member_redeem_reward(text, text, text, text);
DROP FUNCTION IF EXISTS public.nf_member_redeem_reward(text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.nf_member_redeem_reward(
    p_phone text,
    p_reward_id text,
    p_pin text DEFAULT '',
    p_tenant_id text DEFAULT 'nutrifresh',
    p_session_token text DEFAULT '',
    p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_idem text := left(trim(COALESCE(p_idempotency_key, '')), 120);
    v_cached jsonb;
    v_res jsonb;
    v_phone text := public.nf_norm_phone(p_phone);
    v_email text := public.nf_current_email();
    v_raw_pin text := trim(COALESCE(p_pin, ''));
    v_ses_tok text := trim(COALESCE(p_session_token, ''));
    v_m record;
    v_r record;
    v_before integer;
    v_after integer;
    v_vid text;
    v_vcode text;
    v_exp timestamptz;
    v_lid text;
BEGIN
    IF v_ses_tok = '' AND left(v_raw_pin, 4) = 'SES:' THEN
        v_ses_tok := substr(v_raw_pin, 5);
        v_raw_pin := '';
    END IF;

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
        RAISE EXCEPTION 'NOT_FOUND: Member tidak ditemukan.';
    END IF;

    IF NOT ((v_email <> '' AND lower(trim(COALESCE(v_m.email, ''))) = v_email)
            OR (v_raw_pin <> '' AND v_m.pin_hash IS NOT NULL AND extensions.crypt(v_raw_pin, v_m.pin_hash) = v_m.pin_hash)
            OR public.nf_verify_member_session(v_m.id, v_ses_tok, p_tenant_id)) THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Verifikasi akun gagal, silakan login ulang.';
    END IF;

    IF v_idem <> '' THEN
        PERFORM pg_advisory_xact_lock(hashtext(p_tenant_id || ':idem:member_redeem:' || v_m.id || ':' || v_idem));
        SELECT response INTO v_cached
        FROM public.nf_idempotency_keys
        WHERE tenant_id = p_tenant_id AND scope = 'member_redeem:' || v_m.id AND idem_key = v_idem;
        IF FOUND THEN
            RETURN v_cached || jsonb_build_object(
                'idempotent', true,
                'portal', public.nf_build_member_portal_json(v_m.id, p_tenant_id)
            );
        END IF;
    END IF;

    SELECT * INTO v_r
    FROM public.nf_point_rewards
    WHERE id = p_reward_id AND tenant_id = p_tenant_id AND active = true
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'REWARD_NOT_FOUND: Promo / Voucher sudah tidak tersedia.';
    END IF;

    v_before := COALESCE(v_m.points, 0);
    IF v_before < v_r.points_cost THEN
        RAISE EXCEPTION 'INSUFFICIENT_POINTS: Poin Anda (% poin) belum cukup untuk menukar % (% poin).', v_before, v_r.title, v_r.points_cost;
    END IF;

    v_after := v_before - v_r.points_cost;
    v_vid := 'VCH-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10));
    v_vcode := 'NFV-' || upper(substr(md5(random()::text || v_m.id || clock_timestamp()::text), 1, 6));
    v_exp := now() + make_interval(days => GREATEST(1, COALESCE(v_r.valid_days, 30)));
    v_lid := 'PTS-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10));

    UPDATE public.nf_members
    SET points = v_after,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('points', v_after),
        updated_at = now()
    WHERE id = v_m.id;

    INSERT INTO public.nf_member_vouchers (
        id, tenant_id, member_id, member_phone, reward_id, voucher_code, title,
        reward_type, discount_rp, product_id, product_name, min_spend, points_spent,
        status, expires_at, data
    ) VALUES (
        v_vid, p_tenant_id, v_m.id, COALESCE(v_m.phone, ''), v_r.id, v_vcode, v_r.title,
        v_r.reward_type, v_r.discount_rp, COALESCE(v_r.product_id, ''), COALESCE(v_r.product_name, ''),
        COALESCE(v_r.min_spend, 0), v_r.points_cost, 'active', v_exp,
        jsonb_build_object('voucherCode', v_vcode, 'title', v_r.title, 'rewardType', v_r.reward_type, 'discountRp', v_r.discount_rp)
    );

    INSERT INTO public.nf_point_ledger (
        id, tenant_id, member_id, member_phone, delta_points, balance_before, balance_after,
        entry_type, ref_id, note, actor
    ) VALUES (
        v_lid, p_tenant_id, v_m.id, COALESCE(v_m.phone, ''), -v_r.points_cost, v_before, v_after,
        'redeem_voucher', v_vcode, 'Tukar poin: ' || v_r.title, COALESCE(v_m.name, 'Member')
    );

    v_res := jsonb_build_object(
        'voucherCode', v_vcode,
        'voucherTitle', v_r.title
    );
    IF v_idem <> '' THEN
        DELETE FROM public.nf_idempotency_keys WHERE created_at < now() - interval '30 days';
        INSERT INTO public.nf_idempotency_keys (tenant_id, scope, idem_key, response)
        VALUES (p_tenant_id, 'member_redeem:' || v_m.id, v_idem, v_res)
        ON CONFLICT (tenant_id, scope, idem_key) DO NOTHING;
    END IF;
    RETURN v_res || jsonb_build_object(
        'portal', public.nf_build_member_portal_json(v_m.id, p_tenant_id)
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.nf_member_redeem_reward(text, text, text, text, text, text) TO anon, authenticated, service_role;

SELECT 'NutriFresh v160.21 SQL migration selesai!' AS status;
