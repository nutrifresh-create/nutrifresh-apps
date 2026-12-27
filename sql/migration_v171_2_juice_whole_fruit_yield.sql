-- Migration v171.2: Konversi takaran 130 gr daging buah bersih pada 14 Resep Jus
-- menjadi berat buah UTUH berkulit (rendemen kupas) agar sinkron dengan Wadah Olahan & Rak Display.
-- Melon & Semangka (62%) -> 210 gr | Alpukat (67%) -> 195 gr
-- Buah Naga, Mangga, Jeruk, Pisang (70%) -> 185 gr | Apel, Pear, Kiwi, Lemon (85%) -> 155 gr | Nanas -> 0.25 Pcs

DO $$
DECLARE
    v_base jsonb := jsonb_build_array(
        jsonb_build_object('id', 'PRD-MWIQ34QN-L1P4', 'name', 'Cup Jus', 'unit', 'Pcs', 'qty', 1, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ34DB-30W2', 'name', 'Gula Pasir (Bahan Jus)', 'unit', 'Gram', 'qty', 25, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ34JV-60SM', 'name', 'Es Batu', 'unit', 'Gram', 'qty', 150, 'category', '📦 Bahan & Perlengkapan'),
        jsonb_build_object('id', 'PRD-MWIQ3423-VMO8', 'name', 'Susu (Bahan Jus)', 'unit', 'ml', 'qty', 15, 'category', '📦 Bahan & Perlengkapan')
    );
    v_map jsonb := jsonb_build_array(
        jsonb_build_object('jid', 'buah-4',               'fid', 'PRD-MWIQ2RB9-QBHI',    'fname', 'Alpukat',                   'funit', 'Gram', 'fqty', 195,  'peeled', 130, 'yield', 67),
        jsonb_build_object('jid', 'NF-JUS-APEL',          'fid', 'PRD-MWIQ2SK1-SOQQ',    'fname', 'Apel Fuji',                 'funit', 'Gram', 'fqty', 155,  'peeled', 130, 'yield', 85),
        jsonb_build_object('jid', 'NF-JUS-BUAH-NAGA',     'fid', 'PRD-MWIQ2T25-494Q',    'fname', 'Buah Naga',                 'funit', 'Gram', 'fqty', 185,  'peeled', 130, 'yield', 70),
        jsonb_build_object('jid', 'NF-JUS-JERUK',         'fid', 'PRD-MWIQ2VYG-TQYD',    'fname', 'Jeruk Siemadu',             'funit', 'Gram', 'fqty', 185,  'peeled', 130, 'yield', 70),
        jsonb_build_object('jid', 'NF-JUS-KIWI-HIJAU',    'fid', 'NF-KIWI-GREEN',        'fname', 'Kiwi Green',                'funit', 'Gram', 'fqty', 155,  'peeled', 130, 'yield', 85),
        jsonb_build_object('jid', 'NF-JUS-KIWI-ZESPRI',   'fid', 'NF-KIWI-GREEN',        'fname', 'Kiwi Green',                'funit', 'Gram', 'fqty', 155,  'peeled', 130, 'yield', 85),
        jsonb_build_object('jid', 'NF-JUS-LEMON',         'fid', 'PRD-MWNB8R8N-GRLP',    'fname', 'Lemon',                     'funit', 'Gram', 'fqty', 155,  'peeled', 130, 'yield', 85),
        jsonb_build_object('jid', 'PRD-MWSMDVJW-2E96',    'fid', 'NF-MANGGA-MANALAGI-B', 'fname', 'Mangga Manalagi (Grade B)', 'funit', 'Gram', 'fqty', 185,  'peeled', 130, 'yield', 70),
        jsonb_build_object('jid', 'NF-JUS-MELON',         'fid', 'PRD-MWIQ2YZW-VOT8',    'fname', 'Melon Honey Globe',         'funit', 'Gram', 'fqty', 210,  'peeled', 130, 'yield', 62),
        jsonb_build_object('jid', 'NF-JUS-NANAS',         'fid', 'NF-NANAS-KELUD',       'fname', 'Nanas Kelud (Free Kupas)',  'funit', 'Pcs',  'fqty', 0.25, 'peeled', 130, 'yield', 100),
        jsonb_build_object('jid', 'NF-JUS-PEAR',          'fid', 'PRD-MWIQ3093-83AA',    'fname', 'Pear Century',              'funit', 'Gram', 'fqty', 155,  'peeled', 130, 'yield', 85),
        jsonb_build_object('jid', 'NF-JUS-PISANG',        'fid', 'PRD-MWIQ311J-1AA0',    'fname', 'Pisang Cavendish',          'funit', 'Gram', 'fqty', 185,  'peeled', 130, 'yield', 70),
        jsonb_build_object('jid', 'NF-JUS-SEMANGKA',      'fid', 'PRD-MWIQ31RV-7KQU',    'fname', 'Semangka Merah',            'funit', 'Gram', 'fqty', 210,  'peeled', 130, 'yield', 62)
    );
    v_row jsonb;
    v_rec jsonb;
BEGIN
    FOR v_row IN SELECT * FROM jsonb_array_elements(v_map)
    LOOP
        v_rec := jsonb_build_array(
            jsonb_build_object(
                'id', v_row->>'fid',
                'name', v_row->>'fname',
                'unit', v_row->>'funit',
                'qty', (v_row->>'fqty')::numeric,
                'peeledQty', (v_row->>'peeled')::numeric,
                'yieldPct', (v_row->>'yield')::numeric,
                'category', 'Buah'
            )
        ) || v_base;

        UPDATE public.nf_inventory
        SET data = COALESCE(data, '{}'::jsonb) || jsonb_build_object('juiceRecipe', v_rec),
            updated_at = now()
        WHERE tenant_id = 'nutrifresh' AND id = v_row->>'jid';
    END LOOP;
END $$;
