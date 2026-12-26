-- Migration v169.1: Destructive RLS & Privilege Lockdown (Run once in Supabase SQL Editor)
-- Catatan: Supabase MCP mewajibkan konfirmasi manual Owner untuk pernyataan DROP POLICY / REVOKE.
-- Pastikan web/bio.html & app terbaru sudah memakai `nf_inventory_public` sebelum menjalankan skrip ini.

BEGIN;

-- 1. Cabut hak berbahaya & akses anon langsung pada nf_stock_logs (RLS sudah aktif di v169.0c)
REVOKE TRUNCATE, TRIGGER, REFERENCES, DELETE, UPDATE ON public.nf_stock_logs FROM anon, authenticated;
REVOKE INSERT, SELECT ON public.nf_stock_logs FROM anon;

-- 2. Tutup kebocoran HPP (cost) ke anon pada nf_inventory & nf_branch_inventory
--    (Katalog publik & Bio sudah menggunakan view aman `public.nf_inventory_public`!)
DROP POLICY IF EXISTS inv_public_select ON public.nf_inventory;
DROP POLICY IF EXISTS inv_staff_select ON public.nf_inventory;
CREATE POLICY inv_staff_select ON public.nf_inventory
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

REVOKE SELECT ON public.nf_branch_inventory FROM anon;
GRANT SELECT (tenant_id, branch_id, product_id, stock, min_stock, price_override, promo_price, active, updated_at)
    ON public.nf_branch_inventory TO anon;

-- 3. Tutup kebocoran nomor WA pelanggan pada nf_order_reviews
--    (Katalog membaca ulasan melalui RPC aman `nf_get_product_reviews` tanpa nomor WA!)
DROP POLICY IF EXISTS nf_order_reviews_public_read ON public.nf_order_reviews;
DROP POLICY IF EXISTS nf_order_reviews_staff_read ON public.nf_order_reviews;
CREATE POLICY nf_order_reviews_staff_read ON public.nf_order_reviews
    FOR SELECT TO authenticated
    USING ((SELECT public.nf_is_staff(tenant_id)));

-- 4. Tutup celah bypass GPS absensi & privasi foto karyawan pada nf_attendance
--    (Staf absen via RPC `nf_clock_in_server`/`nf_clock_out_server`; koreksi langsung khusus HR/Owner)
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

-- 5. Cabut EXECUTE anon/PUBLIC pada RPC SECURITY DEFINER internal (Stock Transfer & Atomic POS)
REVOKE EXECUTE ON FUNCTION public.nf_create_stock_transfer(text, text, text, jsonb, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_create_stock_transfer(text, text, text, jsonb, text, text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_cancel_stock_transfer(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_cancel_stock_transfer(text, text, text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_receive_stock_transfer(text, jsonb, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_receive_stock_transfer(text, jsonb, text, text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_pos_void_transaction_atomic(text, text, text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_void_transaction_atomic(text, text, text, boolean, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.nf_pos_settle_piutang_atomic(text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.nf_pos_settle_piutang_atomic(text, text, text, text, text) TO authenticated;

COMMIT;
