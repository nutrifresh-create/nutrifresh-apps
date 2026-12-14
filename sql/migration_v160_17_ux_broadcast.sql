-- =========================================================================
-- NUTRIFRESH v160.17 — MIGRASI PERBAIKAN PROMO POIN & SMART WA BROADCAST QUEUE
-- Jalankan 1 kali di Supabase Dashboard -> SQL Editor -> New query -> Run
-- =========================================================================

-- 1. PERKUAT IZIN SIMPAN/SEMBUNYIKAN PROMO KHUSUS POIN (nf_point_rewards)
DO $$
BEGIN
    IF to_regclass('public.nf_point_rewards') IS NOT NULL THEN
        ALTER TABLE public.nf_point_rewards ENABLE ROW LEVEL SECURITY;

        DROP POLICY IF EXISTS "public_read_active_point_rewards" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "staff_manage_point_rewards" ON public.nf_point_rewards;
        DROP POLICY IF EXISTS "nf_point_rewards_read_all" ON public.nf_point_rewards;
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

-- 2. TABEL ANTREAN SMART WA AUTO-SENDER (ANTI-BLOKIR META)
CREATE TABLE IF NOT EXISTS public.nf_wa_broadcast_queue (
    tenant_id TEXT NOT NULL DEFAULT 'nutrifresh',
    branch_id TEXT NOT NULL DEFAULT 'cabang-1',
    id TEXT NOT NULL,
    campaign_id TEXT NOT NULL DEFAULT '',
    phone TEXT NOT NULL,
    customer_name TEXT NOT NULL DEFAULT 'Pelanggan',
    points INTEGER NOT NULL DEFAULT 0,
    message_text TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    error_msg TEXT NOT NULL DEFAULT '',
    created_by TEXT NOT NULL DEFAULT '',
    sent_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    data JSONB NOT NULL DEFAULT '{}'::jsonb,
    PRIMARY KEY (tenant_id, id)
);

CREATE INDEX IF NOT EXISTS idx_nf_wa_bc_queue_status
    ON public.nf_wa_broadcast_queue (tenant_id, status, created_at ASC);

ALTER TABLE public.nf_wa_broadcast_queue ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "nf_wa_bc_queue_staff_all" ON public.nf_wa_broadcast_queue;
CREATE POLICY "nf_wa_bc_queue_staff_all"
ON public.nf_wa_broadcast_queue
FOR ALL
TO authenticated
USING (public.nf_can_manage_promo_v160(tenant_id))
WITH CHECK (public.nf_can_manage_promo_v160(tenant_id));

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND tablename = 'nf_wa_broadcast_queue'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.nf_wa_broadcast_queue;
    END IF;
END $$;

SELECT 'NutriFresh v160.17 SQL migration selesai!' AS status;
