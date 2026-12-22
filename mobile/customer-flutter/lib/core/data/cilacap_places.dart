import 'dart:math';

/// Data titik lokasi populer, kantor dinas, rumah sakit, bank, kampus, hotel, &
/// perumahan di area Cilacap (100% terverifikasi OpenStreetMap, instan 0 ms offline).
class CilacapPlace {
  const CilacapPlace({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    this.aliases = const [],
    this.category = 'Kantor & Tempat',
  });

  final String name;
  final String address;
  final double lat;
  final double lng;
  final List<String> aliases;
  final String category;

  String get displayLabel =>
      address.isNotEmpty ? '$name, $address' : '$name, Cilacap';
}

class CilacapPlacesDirectory {
  CilacapPlacesDirectory._();

  static const List<CilacapPlace> all = [
    // ==================== PEMERINTAHAN & KANTOR DINAS ====================
    CilacapPlace(
      name: 'Kantor Bupati Cilacap (Pemkab)',
      address: 'Jl. Jend. Sudirman, Alun-Alun Cilacap',
      lat: -7.725886,
      lng: 109.009527,
      aliases: ['pemkab', 'bupati', 'pendopo', 'wijayakusuma', 'setda'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Pertanahan (ATR/BPN) Cilacap',
      address: 'Jl. Kauman, Tegalreja, Cilacap Selatan',
      lat: -7.726415,
      lng: 109.008119,
      aliases: ['bpn', 'atr', 'pertanahan', 'sertifikat'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'KPP Pratama Cilacap (Kantor Pajak)',
      address: 'Jl. D.I. Panjaitan, Tegalreja, Cilacap',
      lat: -7.725629,
      lng: 109.006101,
      aliases: ['pajak', 'kpp', 'npwp', 'pratama'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kejaksaan Negeri Cilacap',
      address: 'Jl. Jend. Sudirman, Cilacap',
      lat: -7.727532,
      lng: 109.010261,
      aliases: ['kejari', 'kejaksaan', 'jaksa'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Pengadilan Agama Cilacap',
      address: 'Jl. dr. Rajiman, Kebonmanis, Cilacap Utara',
      lat: -7.697519,
      lng: 109.034119,
      aliases: ['pengadilan', 'pa cilacap'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Imigrasi Kelas II Cilacap',
      address: 'Jl. Urip Soemoharjo, Mertasinga, Cilacap Utara',
      lat: -7.685729,
      lng: 109.044844,
      aliases: ['imigrasi', 'paspor'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'KPPN Cilacap',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.686694,
      lng: 109.040751,
      aliases: ['kppn', 'perbendaharaan'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Bea Cukai Cilacap',
      address: 'Jl. Laut Jawa, Pelabuhan Tanjung Intan, Cilacap',
      lat: -7.728152,
      lng: 108.997257,
      aliases: ['bea cukai', 'beacukai', 'pabean'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'KPU Kabupaten Cilacap',
      address: 'Jl. MT. Haryono, Donan, Cilacap Tengah',
      lat: -7.712733,
      lng: 109.005394,
      aliases: ['kpu', 'pemilu'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Polresta / Polres Cilacap',
      address: 'Jl. Ir. H. Juanda, Gumilir Indah, Cilacap Utara',
      lat: -7.692909,
      lng: 109.025572,
      aliases: ['polres', 'polresta', 'polisi', 'sim', 'skck'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Polsek Cilacap Selatan',
      address: 'Cilacap Selatan',
      lat: -7.724030,
      lng: 109.016817,
      aliases: ['polsek selatan'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Polsek Cilacap Utara',
      address: 'Kebonmanis, Cilacap Utara',
      lat: -7.684142,
      lng: 109.038655,
      aliases: ['polsek utara'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Pos Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Tambakreja, Cilacap Selatan',
      lat: -7.737831,
      lng: 109.010065,
      aliases: ['pos indonesia', 'kantor pos'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Telkom Cilacap (Plasa Telkom)',
      address: 'Jl. Jend. Ahmad Yani, Tambakreja, Cilacap Selatan',
      lat: -7.737537,
      lng: 109.009730,
      aliases: ['telkom', 'indihome', 'plasa telkom'],
      category: 'Kantor',
    ),
    CilacapPlace(
      name: 'BPBD Kabupaten Cilacap',
      address: 'Jl. Swadaya, Tambakreja, Cilacap Selatan',
      lat: -7.734887,
      lng: 109.006179,
      aliases: ['bpbd', 'bencana'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Dinas Pangan & Pertanian Cilacap',
      address: 'Kebonmanis, Cilacap Utara',
      lat: -7.684216,
      lng: 109.040818,
      aliases: ['dinas pertanian', 'dinas pangan', 'dispertan'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Dinas Pariwisata Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Cilacap Selatan',
      lat: -7.739744,
      lng: 109.009632,
      aliases: ['disparpora', 'pariwisata'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Komplek Perkantoran Jl. Dr. Soetomo (Dinkes)',
      address: 'Jl. Dr. Soetomo, Sidanegara, Cilacap Tengah',
      lat: -7.720566,
      lng: 109.016708,
      aliases: ['dinkes', 'dinas kesehatan', 'perkantoran soetomo', 'bpjs'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kecamatan Cilacap Tengah',
      address: 'Jl. Kalimantan, Gunungsimping, Cilacap Tengah',
      lat: -7.705458,
      lng: 109.030930,
      aliases: ['kecamatan tengah', 'camat cilacap tengah'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kecamatan Cilacap Selatan',
      address: 'Jl. Semeru, Sidanegara, Cilacap Selatan',
      lat: -7.720926,
      lng: 109.016276,
      aliases: ['kecamatan selatan', 'camat cilacap selatan'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kecamatan Cilacap Utara',
      address: 'Jl. Ketapang, Kebonmanis, Cilacap Utara',
      lat: -7.684214,
      lng: 109.038838,
      aliases: ['kecamatan utara', 'camat cilacap utara'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kelurahan Cilacap',
      address: 'Cilacap Selatan',
      lat: -7.738358,
      lng: 109.013485,
      aliases: ['kelurahan cilacap', 'balai kelurahan'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kelurahan Gumilir',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.685865,
      lng: 109.041911,
      aliases: ['kelurahan gumilir'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kelurahan Karangtalun',
      address: 'Karangtalun, Cilacap Utara',
      lat: -7.680804,
      lng: 109.022210,
      aliases: ['kelurahan karangtalun'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'Kantor Kelurahan Tritih Kulon',
      address: 'Tritih Kulon, Cilacap Utara',
      lat: -7.672312,
      lng: 109.040707,
      aliases: ['kelurahan tritih', 'tritih kulon'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'PMI Cabang Cilacap',
      address: 'Mertasinga, Cilacap Utara',
      lat: -7.680380,
      lng: 109.050315,
      aliases: ['pmi', 'palang merah', 'donor darah'],
      category: 'Kesehatan',
    ),
    CilacapPlace(
      name: 'Kantor Maxim Indonesia Cilacap',
      address: 'Jl. Jaya Wijaya, Sidanegara, Cilacap Tengah',
      lat: -7.704300,
      lng: 109.017703,
      aliases: ['maxim', 'ojol'],
      category: 'Kantor',
    ),

    // ==================== RUMAH SAKIT & KESEHATAN ====================
    CilacapPlace(
      name: 'RSUD Cilacap',
      address: 'Jl. Jend. Gatot Subroto No. 28, Sidanegara, Cilacap',
      lat: -7.717320,
      lng: 109.015834,
      aliases: ['rsud', 'rumah sakit umum', 'rs cilacap'],
      category: 'Rumah Sakit',
    ),
    CilacapPlace(
      name: 'RS Pertamina Cilacap (RSPC)',
      address: 'Tegalkamulyan, Cilacap Selatan',
      lat: -7.702289,
      lng: 109.045460,
      aliases: ['rspc', 'rs pertamina', 'rumah sakit pertamina'],
      category: 'Rumah Sakit',
    ),
    CilacapPlace(
      name: 'RS Santa Maria Cilacap',
      address: 'Jl. Melati, Cilacap Selatan',
      lat: -7.735570,
      lng: 109.010020,
      aliases: ['santa maria', 'rsm', 'rs santa maria'],
      category: 'Rumah Sakit',
    ),
    CilacapPlace(
      name: 'RS Islam Fatimah Cilacap (RSI)',
      address: 'Jl. Damar / Jl. Ir. H. Juanda, Karangtalun, Cilacap',
      lat: -7.691780,
      lng: 109.025514,
      aliases: ['rsi', 'fatimah', 'rs islam', 'rs fatimah'],
      category: 'Rumah Sakit',
    ),
    CilacapPlace(
      name: 'Rumah Sakit Lanal Cilacap',
      address: 'Tambakreja, Cilacap Selatan',
      lat: -7.730896,
      lng: 109.003496,
      aliases: ['lanal', 'rs lanal', 'tni al'],
      category: 'Rumah Sakit',
    ),
    CilacapPlace(
      name: 'Puskesmas Cilacap Tengah 1',
      address: 'Gunungsimping, Cilacap Tengah',
      lat: -7.705852,
      lng: 109.029127,
      aliases: ['puskesmas tengah 1'],
      category: 'Kesehatan',
    ),
    CilacapPlace(
      name: 'Puskesmas Cilacap Tengah 2',
      address: 'Donan, Cilacap Tengah',
      lat: -7.714206,
      lng: 109.003456,
      aliases: ['puskesmas tengah 2', 'puskesmas donan'],
      category: 'Kesehatan',
    ),
    CilacapPlace(
      name: 'Puskesmas Cilacap Selatan 1',
      address: 'Jl. Jend. Ahmad Yani, Cilacap Selatan',
      lat: -7.739199,
      lng: 109.009694,
      aliases: ['puskesmas selatan 1'],
      category: 'Kesehatan',
    ),
    CilacapPlace(
      name: 'Puskesmas Cilacap Selatan 2',
      address: 'Tegalkamulyan, Cilacap Selatan',
      lat: -7.721724,
      lng: 109.022424,
      aliases: ['puskesmas selatan 2'],
      category: 'Kesehatan',
    ),
    CilacapPlace(
      name: 'Puskesmas Cilacap Utara 1',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.686751,
      lng: 109.041968,
      aliases: ['puskesmas utara', 'puskesmas gumilir'],
      category: 'Kesehatan',
    ),

    // ==================== BANK & KEUANGAN ====================
    CilacapPlace(
      name: 'Bank BRI Cabang Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Tambakreja, Cilacap',
      lat: -7.736400,
      lng: 109.009069,
      aliases: ['bri', 'bank bri'],
      category: 'Bank',
    ),
    CilacapPlace(
      name: 'Bank Mandiri Cabang Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Cilacap Selatan',
      lat: -7.731502,
      lng: 109.009966,
      aliases: ['mandiri', 'bank mandiri'],
      category: 'Bank',
    ),
    CilacapPlace(
      name: 'Bank BNI 46 Cabang Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Tambakreja, Cilacap',
      lat: -7.737012,
      lng: 109.009697,
      aliases: ['bni', 'bank bni', 'bni 46'],
      category: 'Bank',
    ),
    CilacapPlace(
      name: 'Bank Surya Yudha Gumilir',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.686292,
      lng: 109.041224,
      aliases: ['surya yudha', 'bsy'],
      category: 'Bank',
    ),
    CilacapPlace(
      name: 'BPR BKK Cilacap',
      address: 'Kebonmanis, Cilacap Utara',
      lat: -7.689160,
      lng: 109.037712,
      aliases: ['bkk', 'bpr bkk'],
      category: 'Bank',
    ),

    // ==================== INDUSTRI, PELABUHAN & BUMN ====================
    CilacapPlace(
      name: 'PT Pertamina RU IV Cilacap (Kilang)',
      address: 'Jl. MT. Haryono, Lomanis, Cilacap Tengah',
      lat: -7.697250,
      lng: 108.999412,
      aliases: ['pertamina', 'ru iv', 'ru 4', 'kilang', 'kpi', 'lomanis'],
      category: 'Industri & BUMN',
    ),
    CilacapPlace(
      name: 'Pelabuhan Tanjung Intan (Pelindo III)',
      address: 'Jl. Laut Jawa, Tambakreja, Cilacap Selatan',
      lat: -7.736581,
      lng: 108.994349,
      aliases: ['pelabuhan', 'pelindo', 'tanjung intan'],
      category: 'Industri & BUMN',
    ),
    CilacapPlace(
      name: 'KSOP Kelas II Cilacap',
      address: 'Kawasan Pelabuhan Tanjung Intan, Cilacap',
      lat: -7.735624,
      lng: 108.997112,
      aliases: ['ksop', 'syahbandar'],
      category: 'Pemerintahan',
    ),
    CilacapPlace(
      name: 'PT Solusi Bangun Indonesia (Semen/Holcim)',
      address: 'Karangtalun, Cilacap Utara',
      lat: -7.686643,
      lng: 109.021861,
      aliases: ['sbi', 'holcim', 'semen indonesia', 'dynamix', 'pabrik semen'],
      category: 'Industri & BUMN',
    ),
    CilacapPlace(
      name: 'PLTU Cilacap (Karangkandri)',
      address: 'Karangkandri, Kesugihan, Cilacap',
      lat: -7.684825,
      lng: 109.093176,
      aliases: ['pltu', 'karangkandri', 's2p'],
      category: 'Industri & BUMN',
    ),
    CilacapPlace(
      name: 'PT ANTAM Cilacap',
      address: 'Cilacap Selatan',
      lat: -7.738122,
      lng: 109.018876,
      aliases: ['antam'],
      category: 'Industri & BUMN',
    ),
    CilacapPlace(
      name: 'Gedung Patra Graha Pertamina',
      address: 'Donan, Cilacap Tengah',
      lat: -7.709823,
      lng: 109.006320,
      aliases: ['patra graha', 'gedung pertamina'],
      category: 'Gedung & Acara',
    ),

    // ==================== KAMPUS & SEKOLAH ====================
    CilacapPlace(
      name: 'Politeknik Negeri Cilacap (PNC)',
      address: 'Jl. Dr. Soetomo No. 1, Sidanegara, Cilacap',
      lat: -7.721672,
      lng: 109.017899,
      aliases: ['pnc', 'poltek', 'politeknik', 'kampus'],
      category: 'Pendidikan',
    ),
    CilacapPlace(
      name: 'SMA Negeri 1 Cilacap (SMANSA)',
      address: 'Jl. MT. Haryono, Donan, Cilacap Tengah',
      lat: -7.714131,
      lng: 109.004845,
      aliases: ['sman 1', 'smansa', 'sma 1'],
      category: 'Pendidikan',
    ),
    CilacapPlace(
      name: 'SMA Negeri 2 Cilacap (SMANDA)',
      address: 'Jl. Ketapang, Kebonmanis, Cilacap Utara',
      lat: -7.686510,
      lng: 109.036207,
      aliases: ['sman 2', 'smanda', 'sma 2'],
      category: 'Pendidikan',
    ),
    CilacapPlace(
      name: 'SMP Negeri 5 Cilacap',
      address: 'Kebonmanis, Cilacap Utara',
      lat: -7.685697,
      lng: 109.037319,
      aliases: ['smpn 5', 'smp 5'],
      category: 'Pendidikan',
    ),
    CilacapPlace(
      name: 'SMK Makmur 1 Cilacap',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.682863,
      lng: 109.040718,
      aliases: ['smk makmur'],
      category: 'Pendidikan',
    ),
    CilacapPlace(
      name: 'Kawasan Pendidikan & Masjid Al-Irsyad',
      address: 'Jl. Jend. Gatot Subroto, Sidanegara, Cilacap',
      lat: -7.711911,
      lng: 109.018884,
      aliases: ['al irsyad', 'alirsyad', 'unaic', 'universitas al irsyad'],
      category: 'Pendidikan',
    ),

    // ==================== TRANSPORTASI, MALL, PASAR & HOTEL ====================
    CilacapPlace(
      name: 'Terminal Bus Cilacap',
      address: 'Jl. Jend. Gatot Subroto, Gunungsimping, Cilacap',
      lat: -7.702318,
      lng: 109.025043,
      aliases: ['terminal', 'terminal bus'],
      category: 'Transportasi',
    ),
    CilacapPlace(
      name: 'Stasiun Cilacap',
      address: 'Jl. K.S. Tubun, Tambakreja, Cilacap Selatan',
      lat: -7.736072,
      lng: 109.007072,
      aliases: ['stasiun', 'kereta api', 'kai'],
      category: 'Transportasi',
    ),
    CilacapPlace(
      name: 'Stasiun Gumilir',
      address: 'Jl. Urip Soemoharjo, Mertasinga, Cilacap Utara',
      lat: -7.685119,
      lng: 109.042529,
      aliases: ['stasiun gumilir'],
      category: 'Transportasi',
    ),
    CilacapPlace(
      name: 'Bandara Tunggul Wulung Cilacap',
      address: 'Jl. Raya Tritih Lor, Jeruklegi, Cilacap',
      lat: -7.643953,
      lng: 109.033928,
      aliases: ['bandara', 'tunggul wulung', 'airport'],
      category: 'Transportasi',
    ),
    CilacapPlace(
      name: 'Rita Pasaraya / Rita Mall Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Cilacap Selatan',
      lat: -7.731876,
      lng: 109.009538,
      aliases: ['rita', 'rita mall', 'pasaraya', 'mall'],
      category: 'Belanja',
    ),
    CilacapPlace(
      name: 'Borobudur Mall Cilacap',
      address: 'Jl. Jend. Ahmad Yani, Tambakreja, Cilacap',
      lat: -7.733737,
      lng: 109.007621,
      aliases: ['borobudur', 'mall borobudur'],
      category: 'Belanja',
    ),
    CilacapPlace(
      name: 'AM Supermarket Cilacap',
      address: 'Jl. Jend. Gatot Subroto, Gunungsimping, Cilacap',
      lat: -7.701272,
      lng: 109.025659,
      aliases: ['am supermarket', 'supermarket'],
      category: 'Belanja',
    ),
    CilacapPlace(
      name: 'Pasar Sidodadi Cilacap',
      address: 'Jl. Tidar, Sidanegara, Cilacap Tengah',
      lat: -7.720364,
      lng: 109.011754,
      aliases: ['pasar sidodadi', 'sakal putung'],
      category: 'Pasar',
    ),
    CilacapPlace(
      name: 'Pasar Gumilir',
      address: 'Gumilir, Cilacap Utara',
      lat: -7.686014,
      lng: 109.042236,
      aliases: ['pasar gumilir'],
      category: 'Pasar',
    ),
    CilacapPlace(
      name: 'Pasar Tanjungsari',
      address: 'Gunungsimping, Cilacap Tengah',
      lat: -7.703389,
      lng: 109.026364,
      aliases: ['pasar tanjungsari'],
      category: 'Pasar',
    ),
    CilacapPlace(
      name: 'Hotel Dafam Cilacap',
      address: 'Jl. Dr. Wahidin, Cilacap Selatan',
      lat: -7.731955,
      lng: 109.014604,
      aliases: ['dafam', 'hotel dafam'],
      category: 'Hotel',
    ),
    CilacapPlace(
      name: 'Favehotel Cilacap',
      address: 'Jl. Budi Utomo, Cilacap Selatan',
      lat: -7.727530,
      lng: 109.016880,
      aliases: ['fave', 'favehotel', 'fave hotel'],
      category: 'Hotel',
    ),
    CilacapPlace(
      name: 'Hotel Mutiara Cilacap',
      address: 'Jl. Jend. Gatot Subroto, Sidanegara, Cilacap',
      lat: -7.709172,
      lng: 109.019084,
      aliases: ['mutiara', 'hotel mutiara'],
      category: 'Hotel',
    ),
    CilacapPlace(
      name: 'Hotel Sindoro Cilacap',
      address: 'Jl. Jend. Sudirman, Cilacap Selatan',
      lat: -7.728242,
      lng: 109.014818,
      aliases: ['sindoro', 'hotel sindoro'],
      category: 'Hotel',
    ),
    CilacapPlace(
      name: 'Hotel Nusantara Cilacap',
      address: 'Sidanegara, Cilacap Selatan',
      lat: -7.723728,
      lng: 109.016953,
      aliases: ['hotel nusantara'],
      category: 'Hotel',
    ),

    // ==================== LANDMARK, MASJID & PERUMAHAN ====================
    CilacapPlace(
      name: 'Alun-Alun Cilacap',
      address: 'Jl. Jend. Sudirman, Cilacap Selatan',
      lat: -7.727177,
      lng: 109.009664,
      aliases: ['alun alun', 'alun-alun'],
      category: 'Landmark',
    ),
    CilacapPlace(
      name: 'Masjid Agung Darussalam Cilacap',
      address: 'Jl. Jend. Sudirman, Tegalreja, Cilacap',
      lat: -7.727150,
      lng: 109.008639,
      aliases: ['masjid agung', 'darussalam'],
      category: 'Ibadah',
    ),
    CilacapPlace(
      name: 'GOR Wijayakusuma Cilacap',
      address: 'Jl. Kendeng, Sidanegara, Cilacap Tengah',
      lat: -7.710970,
      lng: 109.014131,
      aliases: ['gor', 'stadion', 'wijayakusuma'],
      category: 'Olahraga',
    ),
    CilacapPlace(
      name: 'Pantai Teluk Penyu',
      address: 'Jl. Penyu, Cilacap Selatan',
      lat: -7.734459,
      lng: 109.021291,
      aliases: ['teluk penyu', 'pantai'],
      category: 'Wisata',
    ),
    CilacapPlace(
      name: 'Benteng Pendem Cilacap',
      address: 'Jl. Penyu, Cilacap Selatan',
      lat: -7.749112,
      lng: 109.017260,
      aliases: ['benteng pendem'],
      category: 'Wisata',
    ),
    CilacapPlace(
      name: 'Perumahan Pertamina Gunungsimping',
      address: 'Gunungsimping, Cilacap Tengah',
      lat: -7.696488,
      lng: 109.023955,
      aliases: ['komplek pertamina', 'perum pertamina', 'gunungsimping'],
      category: 'Perumahan',
    ),
    CilacapPlace(
      name: 'Perumahan Sidanegara Indah',
      address: 'Sidanegara, Cilacap Tengah',
      lat: -7.702000,
      lng: 109.017738,
      aliases: ['sidanegara indah', 'perum sidanegara'],
      category: 'Perumahan',
    ),
  ];

  static double _distKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180.0;
    final dLon = (lon2 - lon1) * pi / 180.0;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180.0) *
            cos(lat2 * pi / 180.0) *
            sin(dLon / 2) *
            sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  /// Cari cepat di direktori Cilacap (0 ms offline) — mendukung singkatan & multi-kata.
  static List<({CilacapPlace place, double distKm, int score})> search(
    String query, {
    double biasLat = -7.705366,
    double biasLng = 109.014959,
    int limit = 5,
  }) {
    final clean = query
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length < 2) return const [];

    // Abaikan kata umum "cilacap" saat memfilter jika ada kata kunci lain yang lebih spesifik.
    final rawTokens = clean.split(' ').where((t) => t.length >= 2).toList();
    final specificTokens =
        rawTokens.where((t) => t != 'cilacap' && t != 'kabupaten').toList();
    final tokens = specificTokens.isNotEmpty ? specificTokens : rawTokens;
    if (tokens.isEmpty) return const [];

    final scored = <({CilacapPlace place, double distKm, int score})>[];
    for (final p in all) {
      final nameLow = p.name.toLowerCase();
      final addrLow = p.address.toLowerCase();
      final aliasJoin = p.aliases.join(' ').toLowerCase();
      final hay = '$nameLow $addrLow $aliasJoin ${p.category.toLowerCase()}';

      var matched = 0;
      var score = 0;
      for (final tok in tokens) {
        if (nameLow.contains(tok)) {
          matched++;
          score += nameLow.startsWith(tok) ? 40 : 28;
        } else if (p.aliases.any((a) => a.toLowerCase() == tok)) {
          matched++;
          score += 36;
        } else if (aliasJoin.contains(tok)) {
          matched++;
          score += 24;
        } else if (addrLow.contains(tok)) {
          matched++;
          score += 14;
        } else if (hay.contains(tok)) {
          matched++;
          score += 8;
        }
      }
      if (matched == 0) continue;
      // Harus cocok minimal semua kata spesifik (atau >= 2 kata bila query panjang)
      if (tokens.length <= 2 && matched < tokens.length) continue;
      if (tokens.length > 2 && matched < (tokens.length - 1)) continue;

      if (nameLow.contains(clean) || aliasJoin.contains(clean)) {
        score += 35;
      }
      final dist = _distKm(biasLat, biasLng, p.lat, p.lng);
      scored.add((place: p, distKm: dist, score: score));
    }

    scored.sort((a, b) {
      if (b.score != a.score) return b.score.compareTo(a.score);
      return a.distKm.compareTo(b.distKm);
    });
    return scored.take(limit).toList(growable: false);
  }
}
