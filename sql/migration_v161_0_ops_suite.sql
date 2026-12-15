-- ============================================================================
-- NUTRIFRESH v161.0 — OPERATIONAL READINESS SUITE (TAHAP 1, 2 & 3)
-- 1. Tabel nf_cfd_sessions (Event CFD: Berangkat -> Pulang, stok & omset terpisah)
-- 2. Tabel nf_durian_holds (Catatan Durian Titip/Keep & Retur Garansi)
-- 3. Bridge RPCs aman: Piutang Pelanggan, Prive Owner, & Setoran Event CFD ke Office
-- Aman dijalankan berulang (idempotent).
-- ============================================================================

-- 1. TABEL EVENT CFD (Car Free Day: Berangkat -> Pulang)
CREATE TABLE IF NOT EXISTS public.nf_cfd_sessions (
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    branch_id text NOT NULL DEFAULT 'cabang-1',
    id text NOT NULL,
    event_date text,
    title text,
    status text NOT NULL DEFAULT 'active',
    cash_total numeric NOT NULL DEFAULT 0,
    qris_total numeric NOT NULL DEFAULT 0,
    expense_total numeric NOT NULL DEFAULT 0,
    est_hpp numeric NOT NULL DEFAULT 0,
    net_profit numeric NOT NULL DEFAULT 0,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, id)
);

CREATE INDEX IF NOT EXISTS idx_nf_cfd_sessions_tenant_status_upd
    ON public.nf_cfd_sessions (tenant_id, status, updated_at DESC);

ALTER TABLE public.nf_cfd_sessions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.nf_cfd_sessions FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.nf_cfd_sessions TO authenticated;

DROP POLICY IF EXISTS "cfd_staff_sel" ON public.nf_cfd_sessions;
DROP POLICY IF EXISTS "cfd_staff_ins" ON public.nf_cfd_sessions;
DROP POLICY IF EXISTS "cfd_staff_upd" ON public.nf_cfd_sessions;
DROP POLICY IF EXISTS "cfd_owner_del" ON public.nf_cfd_sessions;

CREATE POLICY "cfd_staff_sel" ON public.nf_cfd_sessions
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "cfd_staff_ins" ON public.nf_cfd_sessions
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "cfd_staff_upd" ON public.nf_cfd_sessions
    FOR UPDATE TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)))
    WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "cfd_owner_del" ON public.nf_cfd_sessions
    FOR DELETE TO authenticated
    USING ((SELECT public.nf_is_owner(tenant_id)));

-- 2. TABEL CATATAN DURIAN TITIP (KEEP) & RETUR GARANSI
CREATE TABLE IF NOT EXISTS public.nf_durian_holds (
    tenant_id text NOT NULL DEFAULT 'nutrifresh',
    branch_id text NOT NULL DEFAULT 'cabang-1',
    id text NOT NULL,
    hold_type text NOT NULL DEFAULT 'keep',
    customer_name text,
    customer_phone text,
    item_label text,
    weight_gram numeric NOT NULL DEFAULT 0,
    total_price numeric NOT NULL DEFAULT 0,
    payment_status text NOT NULL DEFAULT 'Lunas',
    status text NOT NULL DEFAULT 'active',
    pickup_est text,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, id)
);

CREATE INDEX IF NOT EXISTS idx_nf_durian_holds_tenant_status_upd
    ON public.nf_durian_holds (tenant_id, status, updated_at DESC);

ALTER TABLE public.nf_durian_holds ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.nf_durian_holds FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.nf_durian_holds TO authenticated;

DROP POLICY IF EXISTS "dh_staff_sel" ON public.nf_durian_holds;
DROP POLICY IF EXISTS "dh_staff_ins" ON public.nf_durian_holds;
DROP POLICY IF EXISTS "dh_staff_upd" ON public.nf_durian_holds;
DROP POLICY IF EXISTS "dh_owner_del" ON public.nf_durian_holds;

CREATE POLICY "dh_staff_sel" ON public.nf_durian_holds
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "dh_staff_ins" ON public.nf_durian_holds
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "dh_staff_upd" ON public.nf_durian_holds
    FOR UPDATE TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)))
    WITH CHECK ((SELECT public.nf_is_staff(tenant_id)));

CREATE POLICY "dh_owner_del" ON public.nf_durian_holds
    FOR DELETE TO authenticated
    USING ((SELECT public.nf_is_owner(tenant_id)));

-- 3. BRIDGE RPC: PIUTANG PELANGGAN (BELUM BAYAR / MENYUSUL) -> OFFICE DEBTS
CREATE OR REPLACE FUNCTION public.nf_bridge_piutang_to_office(
    p_tx_id text,
    p_customer_name text,
    p_customer_phone text DEFAULT ''::text,
    p_amount numeric DEFAULT 0,
    p_due_date text DEFAULT NULL::text,
    p_note text DEFAULT '-'::text,
    p_staff_name text DEFAULT 'Kasir'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_amt NUMERIC := ROUND(COALESCE(p_amount, 0));
    v_dbt_id TEXT := 'PIU-' || trim(COALESCE(p_tx_id, ''));
    v_party TEXT := COALESCE(NULLIF(trim(p_customer_name), ''), 'Pelanggan Umum');
    v_due TEXT := COALESCE(NULLIF(trim(p_due_date), ''), to_char((NOW() AT TIME ZONE 'Asia/Jakarta') + interval '3 days', 'YYYY-MM-DD'));
    v_payload JSONB;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat mencatat piutang pelanggan.';
    END IF;
    IF v_amt <= 0 OR trim(COALESCE(p_tx_id, '')) = '' THEN
        RETURN jsonb_build_object('ok', true, 'skipped', true);
    END IF;

    v_payload := jsonb_build_object(
        'id', v_dbt_id,
        'type', 'PIUTANG_PELANGGAN',
        'party', v_party || CASE WHEN NULLIF(trim(p_customer_phone), '') IS NOT NULL THEN ' (' || trim(p_customer_phone) || ')' ELSE '' END,
        'customerPhone', COALESCE(trim(p_customer_phone), ''),
        'amount', v_amt,
        'dueDate', v_due,
        'note', 'Piutang Kasir ' || trim(p_tx_id) || ': ' || COALESCE(NULLIF(trim(p_note), ''), 'Bayar menyusul'),
        'status', 'Belum Lunas',
        'sourceRef', trim(p_tx_id),
        'sourceType', 'pos_piutang',
        'updatedAt', NOW()::text,
        'updatedBy', COALESCE(NULLIF(public.nf_current_email(), ''), p_staff_name)
    );

    INSERT INTO public.nf_office_debts (
        tenant_id, branch_id, id, debt_type, party, due_date, amount, status, note, data, updated_at
    ) VALUES (
        p_tenant_id, p_branch_id, v_dbt_id, 'PIUTANG_PELANGGAN', v_payload->>'party', v_due, v_amt,
        'Belum Lunas', v_payload->>'note', v_payload, NOW()
    )
    ON CONFLICT (tenant_id, id)
    DO UPDATE SET
        party = EXCLUDED.party,
        due_date = EXCLUDED.due_date,
        amount = EXCLUDED.amount,
        note = EXCLUDED.note,
        data = EXCLUDED.data,
        updated_at = NOW();

    RETURN jsonb_build_object('ok', true, 'debt_id', v_dbt_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_bridge_piutang_to_office(text, text, text, numeric, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_bridge_piutang_to_office(text, text, text, numeric, text, text, text, text, text) TO authenticated;

-- 4. BRIDGE RPC: LUNASI PIUTANG PELANGGAN -> UPDATE OFFICE DEBTS
CREATE OR REPLACE FUNCTION public.nf_bridge_settle_piutang_sync(
    p_tx_id text,
    p_paid_method text DEFAULT 'Transfer'::text,
    p_actor_name text DEFAULT 'Kasir'::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_dbt_id TEXT := 'PIU-' || trim(COALESCE(p_tx_id, ''));
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat melunasi piutang.';
    END IF;
    IF trim(COALESCE(p_tx_id, '')) = '' THEN
        RETURN jsonb_build_object('ok', true, 'skipped', true);
    END IF;

    UPDATE public.nf_office_debts
    SET status = 'Lunas',
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object(
            'status', 'Lunas',
            'paidMethod', COALESCE(NULLIF(trim(p_paid_method), ''), 'Transfer'),
            'settledAt', NOW()::text,
            'settledBy', COALESCE(NULLIF(trim(p_actor_name), ''), public.nf_current_email())
        ),
        updated_at = NOW()
    WHERE tenant_id = p_tenant_id AND id = v_dbt_id;

    RETURN jsonb_build_object('ok', true, 'debt_id', v_dbt_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_bridge_settle_piutang_sync(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_bridge_settle_piutang_sync(text, text, text, text) TO authenticated;

-- 5. BRIDGE RPC: PRIVE / AMBIL KE RUMAH OWNER -> OFFICE CASHBOOK
CREATE OR REPLACE FUNCTION public.nf_bridge_prive_to_office(
    p_ref_id text,
    p_prive_kind text DEFAULT 'Prive / Tarik Untung Owner'::text,
    p_amount numeric DEFAULT 0,
    p_note text DEFAULT '-'::text,
    p_staff_name text DEFAULT 'Staf'::text,
    p_entry_date text DEFAULT NULL::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_amt NUMERIC := ROUND(COALESCE(p_amount, 0));
    v_date TEXT := COALESCE(NULLIF(trim(p_entry_date), ''), to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM-DD'));
    v_cb_id TEXT := 'CB-PRV-' || trim(COALESCE(p_ref_id, ''));
    v_cat TEXT := COALESCE(NULLIF(trim(p_prive_kind), ''), 'Prive / Tarik Untung Owner');
    v_payload JSONB;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat mencatat prive.';
    END IF;
    IF v_amt <= 0 OR trim(COALESCE(p_ref_id, '')) = '' THEN
        RETURN jsonb_build_object('ok', true, 'skipped', true);
    END IF;

    v_payload := jsonb_build_object(
        'id', v_cb_id,
        'date', v_date,
        'kind', 'KELUAR',
        'category', v_cat,
        'note', COALESCE(NULLIF(trim(p_note), ''), 'Prive / Ke Rumah Owner') || ' (' || COALESCE(NULLIF(trim(p_staff_name), ''), 'Staf') || ')',
        'amount', v_amt,
        'sourceRef', trim(p_ref_id),
        'sourceType', 'pos_prive',
        'status', 'active',
        'updatedAt', NOW()::text,
        'updatedBy', COALESCE(NULLIF(public.nf_current_email(), ''), p_staff_name)
    );

    INSERT INTO public.nf_office_cashbook (
        tenant_id, branch_id, id, entry_date, kind, category, note, amount, data, updated_at
    ) VALUES (
        p_tenant_id, p_branch_id, v_cb_id, v_date, 'KELUAR', v_cat,
        v_payload->>'note', v_amt, v_payload, NOW()
    )
    ON CONFLICT (tenant_id, id)
    DO UPDATE SET
        category = EXCLUDED.category,
        amount = EXCLUDED.amount,
        note = EXCLUDED.note,
        data = EXCLUDED.data,
        updated_at = NOW();

    RETURN jsonb_build_object('ok', true, 'cashbook_id', v_cb_id, 'amount', v_amt);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_bridge_prive_to_office(text, text, numeric, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_bridge_prive_to_office(text, text, numeric, text, text, text, text, text) TO authenticated;

-- 6. BRIDGE RPC: REKAP EVENT CFD -> OFFICE CASHBOOK
CREATE OR REPLACE FUNCTION public.nf_bridge_cfd_to_office(
    p_cfd_id text,
    p_cash_amount numeric DEFAULT 0,
    p_qris_amount numeric DEFAULT 0,
    p_expense_amount numeric DEFAULT 0,
    p_note text DEFAULT '-'::text,
    p_staff_name text DEFAULT 'Staf'::text,
    p_entry_date text DEFAULT NULL::text,
    p_tenant_id text DEFAULT 'nutrifresh'::text,
    p_branch_id text DEFAULT 'cabang-1'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_gross NUMERIC := ROUND(COALESCE(p_cash_amount, 0) + COALESCE(p_qris_amount, 0));
    v_exp NUMERIC := ROUND(COALESCE(p_expense_amount, 0));
    v_net NUMERIC := GREATEST(0, v_gross - v_exp);
    v_date TEXT := COALESCE(NULLIF(trim(p_entry_date), ''), to_char(NOW() AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM-DD'));
    v_cb_id TEXT := 'CB-CFD-' || trim(COALESCE(p_cfd_id, ''));
    v_payload JSONB;
BEGIN
    IF NOT public.nf_is_staff(p_tenant_id) THEN
        RAISE EXCEPTION 'AKSES_DITOLAK: Hanya staf terdaftar yang dapat menyetor hasil CFD.';
    END IF;
    IF v_net <= 0 OR trim(COALESCE(p_cfd_id, '')) = '' THEN
        RETURN jsonb_build_object('ok', true, 'skipped', true);
    END IF;

    v_payload := jsonb_build_object(
        'id', v_cb_id,
        'date', v_date,
        'kind', 'SETORAN_TOKO',
        'category', 'Omset Event CFD',
        'note', 'Rekap CFD ' || trim(p_cfd_id) || ' (Tunai Rp ' || ROUND(COALESCE(p_cash_amount, 0))::text || ' + QRIS Rp ' || ROUND(COALESCE(p_qris_amount, 0))::text || CASE WHEN v_exp > 0 THEN ' - Biaya Rp ' || v_exp::text ELSE '' END || ') ' || COALESCE(NULLIF(trim(p_note), ''), ''),
        'amount', v_net,
        'cashAmount', ROUND(COALESCE(p_cash_amount, 0)),
        'qrisAmount', ROUND(COALESCE(p_qris_amount, 0)),
        'expenseAmount', v_exp,
        'sourceRef', trim(p_cfd_id),
        'sourceType', 'pos_cfd',
        'status', 'active',
        'updatedAt', NOW()::text,
        'updatedBy', COALESCE(NULLIF(public.nf_current_email(), ''), p_staff_name)
    );

    INSERT INTO public.nf_office_cashbook (
        tenant_id, branch_id, id, entry_date, kind, category, note, amount, data, updated_at
    ) VALUES (
        p_tenant_id, p_branch_id, v_cb_id, v_date, 'SETORAN_TOKO', 'Omset Event CFD',
        v_payload->>'note', v_net, v_payload, NOW()
    )
    ON CONFLICT (tenant_id, id)
    DO UPDATE SET
        amount = EXCLUDED.amount,
        note = EXCLUDED.note,
        data = EXCLUDED.data,
        updated_at = NOW();

    RETURN jsonb_build_object('ok', true, 'cashbook_id', v_cb_id, 'amount', v_net);
END;
$function$;

REVOKE ALL ON FUNCTION public.nf_bridge_cfd_to_office(text, numeric, numeric, numeric, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_bridge_cfd_to_office(text, numeric, numeric, numeric, text, text, text, text, text) TO authenticated;
