-- NutriFresh v171.1: Lockdown anon EXECUTE on 10-arg nf_adjust_stock_atomic (parity with nf_batch_adjust_stock_atomic & nf_move_to_olahan)
REVOKE ALL ON FUNCTION public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.nf_adjust_stock_atomic(text, numeric, numeric, text, text, text, boolean, text, text, text) TO authenticated, service_role;
