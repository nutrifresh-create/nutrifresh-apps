-- =========================================================================
-- NUTRIFRESH v156.9 — BERSIHKAN DATA TRIAL 1 + SEED 51 BUAH + 14 JUS + 5 PO PARSEL
-- Jalankan 1 kali di Supabase Dashboard -> SQL Editor -> New Query -> Run
--
-- YANG DIBERSIHKAN (Data Transaksi & Operasional Trial 1):
--   * Transaksi Kasir, Order Online, PO Parsel, Shift Kasir, Kas Keluar,
--     Buah Rusak/Susut, Kulakan, Pemakaian Bahan, Kartu Stok, Audit Trail,
--     Log Error, Buku Kas Office, Hutang/Piutang, Payroll, Push Outbox
--   * Jadwal Shift HR, Absensi GPS, Pengajuan HR (Cuti/Izin/Lembur/Kasbon),
--     Pinjaman HR, dan Absen Dzikir
--
-- YANG TETAP UTUH 100%:
--   * Karyawan (nf_employees), Member (nf_members), Reseller (nf_resellers),
--     Supplier (nf_suppliers), Pengaturan Toko & PIN (nf_settings),
--     Role Staf (nf_staff_roles), Hadiah Poin (nf_point_rewards),
--     Bahan & Perlengkapan (nf_inventory kategori Bahan), Token Push Perangkat
--
-- KETENTUAN PRODUK TRIAL 2 (1 BULAN):
--   * 51 Buah Segar: Aktif, Stok Trial 1.000 Kg (kiloan) / 1.000 Pack/Pcs (satuan),
--     Harga Modal = FLOOR((Harga Jual / 1.3) / 1000) * 1000
--   * 14 Aneka Jus Buah: Aktif, Stok 0 (Mode Dibuat Segar Dadakan), Modal 0
--     (otomatis terisi HPP asli setelah dibuat via Buat Jus di POS)
--   * 5 PO Parsel: Aktif, Stok 0 (Mode Pre-Order), Modal 0
--     (otomatis terisi HPP asli setelah dirakit via Rakit Parsel di POS)
--   * Produk buah lama yang namanya sama otomatis DISELAARASKAN (diupdate),
--     bukan digandakan; buah lama di luar daftar 51 diset Non-Aktif (arsip).
-- =========================================================================

BEGIN;

-- 1. BERSIHKAN DATA TRANSAKSI, OPERASIONAL & ABSENSI TRIAL PERTAMA
DO $$
DECLARE
    v_tbl text;
    v_tables text[] := ARRAY[
        'nf_transactions',
        'nf_online_orders',
        'nf_parcel_orders',
        'nf_shift_logs',
        'nf_expenses',
        'nf_waste_logs',
        'nf_purchases',
        'nf_supply_usages',
        'nf_stock_movements',
        'nf_audit_logs',
        'nf_error_logs',
        'nf_office_cashbook',
        'nf_office_debts',
        'nf_office_payroll',
        'nf_attendance',
        'nf_office_hr_requests',
        'nf_hr_schedules',
        'nf_hr_dzikir',
        'nf_hr_loans',
        'nf_push_outbox'
    ];
BEGIN
    FOREACH v_tbl IN ARRAY v_tables LOOP
        IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
            IF EXISTS (
                SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = v_tbl AND column_name = 'tenant_id'
            ) THEN
                EXECUTE format('DELETE FROM public.%I WHERE tenant_id = ''nutrifresh''', v_tbl);
            ELSE
                EXECUTE format('DELETE FROM public.%I', v_tbl);
            END IF;
        END IF;
    END LOOP;
END $$;

-- Reset status Kas Laci aktif agar mulai bersih dari posisi Kasir Tutup
DO $$
BEGIN
    IF to_regclass('public.nf_settings') IS NOT NULL THEN
        UPDATE public.nf_settings
        SET data = jsonb_build_object(
            'isOpen', false,
            'initialCash', 0,
            'currentCash', 0,
            'openedAt', null,
            'openedBy', ''
        ),
        updated_at = now()
        WHERE tenant_id = 'nutrifresh' AND id = 'active_shift_state';
    END IF;
END $$;

-- 2. SELARASKAN & MASUKKAN 51 BUAH + 14 JUS + 5 PO PARSEL KE nf_inventory
DO $$
DECLARE
    v_seed jsonb := '[
  {
    "id": "NF-TOMAT-CERI",
    "name": "Tomat Ceri",
    "category": "Buah Lokal",
    "unit": "Pack",
    "price": 10000,
    "cost": 7000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10001",
    "img": "assets/catalog/tomat-ceri.jpg",
    "active": true
  },
  {
    "id": "NF-SUGAR-PLUM",
    "name": "Sugar Plum",
    "category": "Buah Impor",
    "unit": "Pack",
    "price": 45000,
    "cost": 34000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "20001",
    "img": "assets/catalog/sugar-plum.jpg",
    "active": true
  },
  {
    "id": "NF-JAMBU-BIJI",
    "name": "Jambu Biji",
    "category": "Buah Lokal",
    "unit": "Pcs",
    "price": 5000,
    "cost": 3000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10002",
    "img": "assets/catalog/jambu-biji.jpg",
    "active": true
  },
  {
    "id": "NF-BLUEBERRY",
    "name": "Blueberry",
    "category": "Buah Impor",
    "unit": "Pack",
    "price": 50000,
    "cost": 38000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "20002",
    "img": "assets/catalog/blueberry.jpg",
    "active": true
  },
  {
    "id": "NF-PERSIMMON",
    "name": "Persimmon",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 50000,
    "cost": 38000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20003",
    "img": "assets/catalog/persimmon.jpg",
    "active": true
  },
  {
    "id": "NF-PEACH",
    "name": "Peach",
    "category": "Buah Impor",
    "unit": "Pack",
    "price": 55000,
    "cost": 42000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "20004",
    "img": "assets/catalog/peach.jpg",
    "active": true
  },
  {
    "id": "NF-ALPUKAT",
    "name": "Alpukat",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 35000,
    "cost": 26000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10003",
    "img": "assets/catalog/alpukat.jpg",
    "active": true
  },
  {
    "id": "NF-KOL-UNGU",
    "name": "Kol Ungu",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 35000,
    "cost": 26000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10004",
    "img": "assets/catalog/kol-ungu.jpg",
    "active": true
  },
  {
    "id": "NF-EDAMAME",
    "name": "Edamame",
    "category": "Buah Lokal",
    "unit": "Pack",
    "price": 22000,
    "cost": 16000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10005",
    "img": "assets/catalog/edamame.jpg",
    "active": true
  },
  {
    "id": "NF-DURIAN-MUSANGKING",
    "name": "Durian Musangking",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 200000,
    "cost": 153000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20005",
    "img": "assets/catalog/durian-musangking.jpg",
    "active": true
  },
  {
    "id": "NF-DURIAN-BAWOR",
    "name": "Durian Bawor",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 120000,
    "cost": 92000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10006",
    "img": "assets/catalog/durian-bawor.jpg",
    "active": true
  },
  {
    "id": "NF-DURIAN-LOKAL-BAWAH",
    "name": "Durian Lokal (<= 50rb)",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 45000,
    "cost": 34000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10007",
    "img": "assets/catalog/durian-lokal-bawah.jpg",
    "active": true
  },
  {
    "id": "NF-DURIAN-LOKAL-ATAS",
    "name": "Durian Lokal (> 50rb)",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 60000,
    "cost": 46000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10008",
    "img": "assets/catalog/durian-lokal-atas.jpg",
    "active": true
  },
  {
    "id": "NF-DURIAN-MASMUAR",
    "name": "Durian Masmuar",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 100000,
    "cost": 76000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10009",
    "img": "assets/catalog/durian-masmuar.jpg",
    "active": true
  },
  {
    "id": "NF-KELENGKENG",
    "name": "Kelengkeng",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 40000,
    "cost": 30000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20006",
    "img": "assets/catalog/kelengkeng.jpg",
    "active": true
  },
  {
    "id": "NF-MANGGA-ALPUKAT",
    "name": "Mangga Alpukat",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 20000,
    "cost": 15000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10010",
    "img": "assets/catalog/mangga-alpukat.jpg",
    "active": true
  },
  {
    "id": "NF-MANGGA-KIOJAY",
    "name": "Mangga Kiojay",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 20000,
    "cost": 15000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10011",
    "img": "assets/catalog/mangga-kiojay.jpg",
    "active": true
  },
  {
    "id": "NF-MANGGA-INDRAMAYU",
    "name": "Mangga Indramayu",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 12000,
    "cost": 9000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10012",
    "img": "assets/catalog/mangga-indramayu.jpg",
    "active": true
  },
  {
    "id": "NF-MANGGA-MANALAGI-A",
    "name": "Mangga Manalagi (Grade A)",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 12000,
    "cost": 9000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10013",
    "img": "assets/catalog/mangga-manalagi-a.jpg",
    "active": true
  },
  {
    "id": "NF-MANGGA-MANALAGI-B",
    "name": "Mangga Manalagi (Grade B)",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 10000,
    "cost": 7000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10014",
    "img": "assets/catalog/mangga-manalagi-b.jpg",
    "active": true
  },
  {
    "id": "NF-BUAH-NAGA",
    "name": "Buah Naga",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 16000,
    "cost": 12000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10015",
    "img": "assets/catalog/buah-naga.jpg",
    "active": true
  },
  {
    "id": "NF-BUAH-NAGA-KUNING",
    "name": "Buah Naga Kuning",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 35000,
    "cost": 26000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20007",
    "img": "assets/catalog/buah-naga-kuning.jpg",
    "active": true
  },
  {
    "id": "NF-KIWI-GREEN",
    "name": "Kiwi Green",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 55000,
    "cost": 42000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20008",
    "img": "assets/catalog/kiwi-green.jpg",
    "active": true
  },
  {
    "id": "NF-SEMANGKA-MERAH",
    "name": "Semangka Merah",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 12000,
    "cost": 9000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10016",
    "img": "assets/catalog/semangka-merah.jpg",
    "active": true
  },
  {
    "id": "NF-PEPAYA",
    "name": "Pepaya",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 13000,
    "cost": 10000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10017",
    "img": "assets/catalog/pepaya.jpg",
    "active": true
  },
  {
    "id": "NF-ANGGUR-RED-GLOBE",
    "name": "Anggur Red Globe",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 60000,
    "cost": 46000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20009",
    "img": "assets/catalog/anggur-red-globe.jpg",
    "active": true
  },
  {
    "id": "NF-ANGGUR-MUSCAT-CURAH",
    "name": "Anggur Muscat Curah",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 85000,
    "cost": 65000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20010",
    "img": "assets/catalog/anggur-muscat-curah.jpg",
    "active": true
  },
  {
    "id": "NF-ANGGUR-MUSCAT-PACK",
    "name": "Anggur Muscat Pack",
    "category": "Buah Impor",
    "unit": "Pack",
    "price": 35000,
    "cost": 26000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "20011",
    "img": "assets/catalog/anggur-muscat-pack.jpg",
    "active": true
  },
  {
    "id": "NF-ANGGUR-SAPPHIRE",
    "name": "Anggur Sapphire",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 120000,
    "cost": 92000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20012",
    "img": "assets/catalog/anggur-sapphire.jpg",
    "active": true
  },
  {
    "id": "NF-ANGGUR-LONG-CRIMSON",
    "name": "Anggur Long Crimson",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 100000,
    "cost": 76000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20013",
    "img": "assets/catalog/anggur-long-crimson.jpg",
    "active": true
  },
  {
    "id": "NF-MELON-FUJISAWA",
    "name": "Melon Fujisawa",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 20000,
    "cost": 15000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10018",
    "img": "assets/catalog/melon-fujisawa.jpg",
    "active": true
  },
  {
    "id": "NF-MELON-SWEET-LAVENDER",
    "name": "Melon Sweet Lavender",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 25000,
    "cost": 19000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10019",
    "img": "assets/catalog/melon-sweet-lavender.jpg",
    "active": true
  },
  {
    "id": "NF-MELON-DALMATIAN-BUTIR",
    "name": "Melon Dalmatian (Butir)",
    "category": "Buah Lokal",
    "unit": "Pcs",
    "price": 25000,
    "cost": 19000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10020",
    "img": "assets/catalog/melon-dalmatian-butir.jpg",
    "active": true
  },
  {
    "id": "NF-MELON-DALMATIAN-KG",
    "name": "Melon Dalmatian (Kg)",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 35000,
    "cost": 26000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10021",
    "img": "assets/catalog/melon-dalmatian-kg.jpg",
    "active": true
  },
  {
    "id": "NF-MELON-GOLDEN-AROMA",
    "name": "Melon Golden Aroma",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 35000,
    "cost": 26000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10022",
    "img": "assets/catalog/melon-golden-aroma.jpg",
    "active": true
  },
  {
    "id": "NF-PISANG-CAVENDISH",
    "name": "Pisang Cavendish",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 28000,
    "cost": 21000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10023",
    "img": "assets/catalog/pisang-cavendish.jpg",
    "active": true
  },
  {
    "id": "NF-APEL-WIDERWAYS",
    "name": "Apel Widerways",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 70000,
    "cost": 53000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20014",
    "img": "assets/catalog/apel-widerways.jpg",
    "active": true
  },
  {
    "id": "NF-APEL-POHON",
    "name": "Apel Pohon",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 78000,
    "cost": 60000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20015",
    "img": "assets/catalog/apel-pohon.jpg",
    "active": true
  },
  {
    "id": "NF-APEL-FUJI",
    "name": "Apel Fuji",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 40000,
    "cost": 30000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20016",
    "img": "assets/catalog/apel-fuji.jpg",
    "active": true
  },
  {
    "id": "NF-APEL-HIJAU",
    "name": "Apel Hijau",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 48000,
    "cost": 36000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20017",
    "img": "assets/catalog/apel-hijau.jpg",
    "active": true
  },
  {
    "id": "NF-APEL-MERAH",
    "name": "Apel Merah",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 50000,
    "cost": 38000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20018",
    "img": "assets/catalog/apel-merah.jpg",
    "active": true
  },
  {
    "id": "NF-PEAR-CENTURY",
    "name": "Pear Century",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 27000,
    "cost": 20000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20019",
    "img": "assets/catalog/pear-century.jpg",
    "active": true
  },
  {
    "id": "NF-PEAR-GOLDEN",
    "name": "Pear Golden",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 50000,
    "cost": 38000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20020",
    "img": "assets/catalog/pear-golden.jpg",
    "active": true
  },
  {
    "id": "NF-PEAR-XIANGLY",
    "name": "Pear Xiangly",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 58000,
    "cost": 44000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20021",
    "img": "assets/catalog/pear-xiangly.jpg",
    "active": true
  },
  {
    "id": "NF-PEAR-PAKAM-AFRICA",
    "name": "Pear Pakam Africa",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 45000,
    "cost": 34000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20022",
    "img": "assets/catalog/pear-pakam-africa.jpg",
    "active": true
  },
  {
    "id": "NF-JERUK-SANTANG",
    "name": "Jeruk Santang",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 50000,
    "cost": 38000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20023",
    "img": "assets/catalog/jeruk-santang.jpg",
    "active": true
  },
  {
    "id": "NF-JERUK-SUNKIST",
    "name": "Jeruk Sunkist",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 48000,
    "cost": 36000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20024",
    "img": "assets/catalog/jeruk-sunkist.jpg",
    "active": true
  },
  {
    "id": "NF-JERUK-SIEM-MALANG",
    "name": "Jeruk Siem Malang",
    "category": "Buah Lokal",
    "unit": "Gram",
    "price": 25000,
    "cost": 19000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "10024",
    "img": "assets/catalog/jeruk-siem-malang.jpg",
    "active": true
  },
  {
    "id": "NF-LEMON",
    "name": "Lemon",
    "category": "Buah Impor",
    "unit": "Gram",
    "price": 45000,
    "cost": 34000,
    "stock": 1000000,
    "minStock": 2000,
    "barcode": "20025",
    "img": "assets/catalog/lemon.jpg",
    "active": true
  },
  {
    "id": "NF-NANAS-HONI",
    "name": "Nanas Honi (Free Kupas)",
    "category": "Buah Lokal",
    "unit": "Pcs",
    "price": 30000,
    "cost": 23000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10025",
    "img": "assets/catalog/nanas-honi.jpg",
    "active": true
  },
  {
    "id": "NF-NANAS-KELUD",
    "name": "Nanas Kelud (Free Kupas)",
    "category": "Buah Lokal",
    "unit": "Pcs",
    "price": 15000,
    "cost": 11000,
    "stock": 1000,
    "minStock": 5,
    "barcode": "10026",
    "img": "assets/catalog/nanas-kelud.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-JERUK",
    "name": "Jus Jeruk",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 10000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50001",
    "img": "assets/catalog/jus-jeruk.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-MANGGA",
    "name": "Jus Mangga",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50002",
    "img": "assets/catalog/jus-mangga.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-BUAH-NAGA",
    "name": "Jus Buah Naga",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50003",
    "img": "assets/catalog/jus-buah-naga.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-SEMANGKA",
    "name": "Jus Semangka",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50004",
    "img": "assets/catalog/jus-semangka.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-MELON",
    "name": "Jus Melon",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50005",
    "img": "assets/catalog/jus-melon.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-NANAS",
    "name": "Jus Nanas",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50006",
    "img": "assets/catalog/jus-nanas.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-PISANG",
    "name": "Jus Pisang",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 12000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50007",
    "img": "assets/catalog/jus-pisang.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-APEL",
    "name": "Jus Apel",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 13000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50008",
    "img": "assets/catalog/jus-apel.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-STRAWBERRY",
    "name": "Jus Strawberry",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 15000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50009",
    "img": "assets/catalog/jus-strawberry.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-PEAR",
    "name": "Jus Pear",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 13000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50010",
    "img": "assets/catalog/jus-pear.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-LEMON",
    "name": "Jus Lemon",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 13000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50011",
    "img": "assets/catalog/jus-lemon.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-ALPUKAT",
    "name": "Jus Alpukat",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 15000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50012",
    "img": "assets/catalog/jus-alpukat.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-KIWI-HIJAU",
    "name": "Jus Kiwi Hijau",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 15000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50013",
    "img": "assets/catalog/jus-kiwi-hijau.jpg",
    "active": true
  },
  {
    "id": "NF-JUS-KIWI-ZESPRI",
    "name": "Jus Kiwi Zespri",
    "category": "🍹 Aneka Jus Buah",
    "unit": "Cup",
    "price": 17000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "50014",
    "img": "assets/catalog/jus-kiwi-zespri.jpg",
    "active": true
  },
  {
    "id": "NF-PARCEL-KERANJANG",
    "name": "Parcel Keranjang",
    "category": "Parsel & Gift",
    "unit": "Pcs",
    "price": 150000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "40001",
    "img": "assets/catalog/parcel-keranjang.jpg",
    "active": true
  },
  {
    "id": "NF-PARCEL-PIRINGAN",
    "name": "Parcel Piringan",
    "category": "Parsel & Gift",
    "unit": "Pcs",
    "price": 100000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "40002",
    "img": "assets/catalog/parcel-piringan.jpg",
    "active": true
  },
  {
    "id": "NF-PARCEL-BOX",
    "name": "Parcel Box",
    "category": "Parsel & Gift",
    "unit": "Pcs",
    "price": 120000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "40003",
    "img": "assets/catalog/parcel-box.jpg",
    "active": true
  },
  {
    "id": "NF-BUKET-BUAH",
    "name": "Buket Buah",
    "category": "Parsel & Gift",
    "unit": "Pcs",
    "price": 75000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "40004",
    "img": "assets/catalog/buket-buah.jpg",
    "active": true
  },
  {
    "id": "NF-PAKET-BUAH-ACARA",
    "name": "Paket Buah Acara",
    "category": "Parsel & Gift",
    "unit": "Pcs",
    "price": 30000,
    "cost": 0,
    "stock": 0,
    "minStock": 0,
    "barcode": "40005",
    "img": "assets/catalog/paket-buah-acara.jpg",
    "active": true
  }
]'::jsonb;
    v_item jsonb;
    v_existing_id text;
    v_existing_barcode text;
    v_existing_data jsonb;
    v_final_id text;
    v_final_barcode text;
    v_merged_data jsonb;
    v_matched_ids text[] := ARRAY[]::text[];
    v_has_branch_col boolean;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'nf_inventory' AND column_name = 'branch_id'
    ) INTO v_has_branch_col;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_seed) LOOP
        v_existing_id := NULL;
        v_existing_barcode := NULL;
        v_existing_data := '{}'::jsonb;

        -- Cari produk eksisting berdasarkan id ATAU nama yang sama (case-insensitive)
        SELECT id, barcode, COALESCE(data, '{}'::jsonb)
        INTO v_existing_id, v_existing_barcode, v_existing_data
        FROM public.nf_inventory
        WHERE tenant_id = 'nutrifresh'
          AND (
              id = v_item->>'id'
              OR lower(trim(COALESCE(name, data->>'name', ''))) = lower(trim(v_item->>'name'))
          )
        ORDER BY CASE WHEN id = v_item->>'id' THEN 0 ELSE 1 END
        LIMIT 1;

        v_final_id := COALESCE(v_existing_id, v_item->>'id');
        v_final_barcode := COALESCE(NULLIF(trim(v_existing_barcode), ''), v_item->>'barcode');

        -- Jika barcode bentrok dengan produk lain, gunakan barcode seed unik
        IF EXISTS (
            SELECT 1 FROM public.nf_inventory
            WHERE tenant_id = 'nutrifresh' AND barcode = v_final_barcode AND id <> v_final_id
        ) THEN
            v_final_barcode := v_item->>'barcode';
        END IF;

        v_merged_data := v_existing_data || jsonb_build_object(
            'id', v_final_id,
            'name', v_item->>'name',
            'category', v_item->>'category',
            'unit', v_item->>'unit',
            'price', (v_item->>'price')::numeric,
            'cost', (v_item->>'cost')::numeric,
            'stock', (v_item->>'stock')::numeric,
            'minStock', (v_item->>'minStock')::numeric,
            'barcode', v_final_barcode,
            'img', v_item->>'img',
            'active', true
        );

        IF v_existing_id IS NOT NULL THEN
            UPDATE public.nf_inventory
            SET
                name = v_item->>'name',
                category = v_item->>'category',
                unit = v_item->>'unit',
                price = (v_item->>'price')::numeric,
                cost = (v_item->>'cost')::numeric,
                stock = (v_item->>'stock')::numeric,
                min_stock = (v_item->>'minStock')::numeric,
                barcode = v_final_barcode,
                img_url = v_item->>'img',
                active = true,
                data = v_merged_data,
                updated_at = now()
            WHERE tenant_id = 'nutrifresh' AND id = v_existing_id;
        ELSE
            IF v_has_branch_col THEN
                INSERT INTO public.nf_inventory (
                    id, tenant_id, branch_id, name, category, unit, barcode,
                    price, cost, stock, min_stock, active, img_url, data, updated_at
                ) VALUES (
                    v_final_id, 'nutrifresh', 'cabang-1',
                    v_item->>'name', v_item->>'category', v_item->>'unit', v_final_barcode,
                    (v_item->>'price')::numeric, (v_item->>'cost')::numeric,
                    (v_item->>'stock')::numeric, (v_item->>'minStock')::numeric,
                    true, v_item->>'img', v_merged_data, now()
                );
            ELSE
                INSERT INTO public.nf_inventory (
                    id, tenant_id, name, category, unit, barcode,
                    price, cost, stock, min_stock, active, img_url, data, updated_at
                ) VALUES (
                    v_final_id, 'nutrifresh',
                    v_item->>'name', v_item->>'category', v_item->>'unit', v_final_barcode,
                    (v_item->>'price')::numeric, (v_item->>'cost')::numeric,
                    (v_item->>'stock')::numeric, (v_item->>'minStock')::numeric,
                    true, v_item->>'img', v_merged_data, now()
                );
            END IF;
        END IF;

        v_matched_ids := array_append(v_matched_ids, v_final_id);
    END LOOP;

    -- Arsipkan (Non-Aktifkan, BUKAN dihapus) produk buah/jus/parsel lama di luar 70 daftar aktif ini
    -- Kategori '📦 Bahan & Perlengkapan' dibiarkan tetap utuh 100%!
    UPDATE public.nf_inventory
    SET
        active = false,
        data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('active', false),
        updated_at = now()
    WHERE tenant_id = 'nutrifresh'
      AND COALESCE(category, data->>'category', '') <> '📦 Bahan & Perlengkapan'
      AND NOT (id = ANY(v_matched_ids));
END $$;

COMMIT;

-- Ringkasan hasil setelah dijalankan:
SELECT
    category,
    COUNT(*) FILTER (WHERE active = true) AS aktif,
    COUNT(*) FILTER (WHERE active = false) AS arsip_nonaktif
FROM public.nf_inventory
WHERE tenant_id = 'nutrifresh'
GROUP BY category
ORDER BY category;
