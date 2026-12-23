import 'dart:math' as math;

/// Format angka menjadi Rupiah standar Indonesia (mis. `Rp 1.250.000`, `-Rp 50.000`).
String formatRupiah(num value) {
  final isNeg = value < 0;
  final rounded = value.abs().round();
  final digits = rounded.toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromRight = digits.length - i;
    if (i > 0 && fromRight % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return '${isNeg ? '-' : ''}Rp $buf';
}

/// Format angka ringkas untuk KPI / chip (`Rp 2,9M`, `Rp 45,2jt`, `Rp 350rb`).
String formatShortRupiah(num amount) {
  final abs = amount.abs();
  final sign = amount < 0 ? '-' : '';
  if (abs >= 1000000000) {
    return '${sign}Rp ${(abs / 1000000000).toStringAsFixed(2).replaceAll('.', ',')}M';
  }
  if (abs >= 1000000) {
    final v = abs / 1000000;
    return '${sign}Rp ${v.toStringAsFixed(v >= 10 ? 1 : 2).replaceAll('.', ',')}jt';
  }
  if (abs >= 10000) {
    return '${sign}Rp ${(abs / 1000).round()}rb';
  }
  return formatRupiah(amount);
}

/// Konversi angka Rupiah ke kalimat Terbilang Bahasa Indonesia (untuk Slip Gaji / Laporan).
String numberToTerbilang(int value) {
  if (value == 0) return 'Nol Rupiah';
  final isNeg = value < 0;
  final n = value.abs();
  final words = _terbilangCore(n).trim();
  if (words.isEmpty) return 'Nol Rupiah';
  final cap = words[0].toUpperCase() + words.substring(1);
  return '${isNeg ? 'Minus ' : ''}$cap Rupiah';
}

String _terbilangCore(int n) {
  const units = [
    '',
    'satu',
    'dua',
    'tiga',
    'empat',
    'lima',
    'enam',
    'tujuh',
    'delapan',
    'sembilan',
    'sepuluh',
    'sebelas',
  ];
  if (n < 12) return units[n];
  if (n < 20) return '${_terbilangCore(n - 10)} belas';
  if (n < 100) {
    final rem = n % 10;
    return '${_terbilangCore(n ~/ 10)} puluh${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 200) {
    final rem = n - 100;
    return 'seratus${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 1000) {
    final rem = n % 100;
    return '${_terbilangCore(n ~/ 100)} ratus${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 2000) {
    final rem = n - 1000;
    return 'seribu${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 1000000) {
    final rem = n % 1000;
    return '${_terbilangCore(n ~/ 1000)} ribu${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 1000000000) {
    final rem = n % 1000000;
    return '${_terbilangCore(n ~/ 1000000)} juta${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  final rem = n % 1000000000;
  return '${_terbilangCore(n ~/ 1000000000)} miliar${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
}

/// Waktu sekarang dalam WIB (UTC+7).
DateTime nowWib() => DateTime.now().toUtc().add(const Duration(hours: 7));

DateTime toWib(DateTime dt) => dt.toUtc().add(const Duration(hours: 7));

String todayStrWib([DateTime? base]) {
  final d = base != null ? toWib(base) : nowWib();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String currentYmWib([DateTime? base]) {
  final d = base != null ? toWib(base) : nowWib();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// Ekstrak `YYYY-MM` dalam zona WIB dari string tanggal (`YYYY-MM-DD` atau ISO-8601).
String wibYearMonthOf(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return s.substring(0, 7);
  if (RegExp(r'^\d{4}-\d{2}$').hasMatch(s)) return s;
  final dt = DateTime.tryParse(s);
  if (dt != null) {
    final w = toWib(dt);
    return '${w.year}-${w.month.toString().padLeft(2, '0')}';
  }
  return s.length >= 7 ? s.substring(0, 7) : '';
}

/// Geser bulan `YYYY-MM` sebanyak `deltaMonths` (+1 bulan depan, -1 bulan lalu).
String shiftYm(String ym, int deltaMonths) {
  final parts = ym.split('-');
  final y = parts.isNotEmpty ? int.tryParse(parts[0]) ?? nowWib().year : nowWib().year;
  final m = parts.length >= 2 ? int.tryParse(parts[1]) ?? nowWib().month : nowWib().month;
  final dt = DateTime(y, m + deltaMonths, 1);
  return '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
}

/// Rentang UTC ISO awal & akhir bulan `YYYY-MM` (berbasis 00:00:00 WIB s/d akhir bulan 23:59:59 WIB).
(String startIso, String endIso) wibMonthUtcRange(String ym) {
  final parts = ym.split('-');
  final y = parts.isNotEmpty ? int.tryParse(parts[0]) ?? nowWib().year : nowWib().year;
  final m = parts.length >= 2 ? int.tryParse(parts[1]) ?? nowWib().month : nowWib().month;
  final startUtc = DateTime.utc(y, m, 1).subtract(const Duration(hours: 7));
  final endUtc = DateTime.utc(y, m + 1, 1).subtract(const Duration(hours: 7, milliseconds: 1));
  return (startUtc.toIso8601String(), endUtc.toIso8601String());
}

/// Tanggal terakhir aktual pada bulan `YYYY-MM` (mis. `2026-02-28`, `2026-04-30`, `2026-12-31`).
String monthEndDateStr(String ym) {
  final parts = ym.split('-');
  final y = parts.isNotEmpty ? int.tryParse(parts[0]) ?? nowWib().year : nowWib().year;
  final m = parts.length >= 2 ? (int.tryParse(parts[1]) ?? nowWib().month).clamp(1, 12) : nowWib().month;
  final lastDay = DateTime.utc(y, m + 1, 0).day;
  return '$y-${m.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';
}

String formatClockWib(DateTime dt, {bool withSeconds = false}) {
  final d = toWib(dt);
  final h = d.hour.toString().padLeft(2, '0');
  final m = d.minute.toString().padLeft(2, '0');
  if (!withSeconds) return '$h:$m';
  return '$h:$m:${d.second.toString().padLeft(2, '0')}';
}

const List<String> _idDaysShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const List<String> _idMonthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];
const List<String> _idMonthsFull = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

String formatYearMonthId(String ym, {bool short = false}) {
  final parts = ym.split('-');
  if (parts.length < 2) return ym;
  final y = int.tryParse(parts[0]) ?? 2026;
  final m = (int.tryParse(parts[1]) ?? 1).clamp(1, 12);
  final mLabel = short ? _idMonthsShort[m - 1] : _idMonthsFull[m - 1];
  return '$mLabel $y';
}

String formatDateStrId(String dateStr) {
  final s = dateStr.trim();
  if (s.isEmpty) return '-';
  final p = s.split('T').first.split('-');
  if (p.length == 3) {
    final y = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    final d = int.tryParse(p[2]);
    if (y != null && m != null && d != null && m >= 1 && m <= 12) {
      return '${d.toString().padLeft(2, '0')} ${_idMonthsShort[m - 1]} $y';
    }
  }
  return s;
}

String formatShortDateId(DateTime dt) {
  final d = toWib(dt);
  return '${_idDaysShort[d.weekday - 1]}, ${d.day} ${_idMonthsShort[d.month - 1]} ${d.year}';
}

String formatDateTimeId(DateTime dt) {
  final d = toWib(dt);
  return '${d.day.toString().padLeft(2, '0')} ${_idMonthsShort[d.month - 1]} ${d.year} ${formatClockWib(dt)} WIB';
}

/// Format string ISO UTC/lokal menjadi tanggal & jam WIB (`23 Des 2026 14:35 WIB`).
String formatDateTimeStrId(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '-';
  final dt = DateTime.tryParse(s);
  if (dt != null) return formatDateTimeId(dt);
  return formatDateStrId(s);
}

/// Tambah/kurang hari pada string ISO tanggal `YYYY-MM-DD`.
String addDaysIso(String dateStr, int offsetDays) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(dateStr.trim());
  if (m == null) return dateStr;
  final d = DateTime.utc(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!) + offsetDays,
  );
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Dapatkan tanggal Senin (`YYYY-MM-DD`) pada minggu dari `dateStr`.
String mondayOfIso(String dateStr) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(dateStr.trim());
  final d = m != null
      ? DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!))
      : nowWib();
  final diff = d.weekday - 1; // 1=Mon .. 7=Sun
  final mon = d.subtract(Duration(days: diff));
  return '${mon.year}-${mon.month.toString().padLeft(2, '0')}-${mon.day.toString().padLeft(2, '0')}';
}

/// Format singkat hari & tanggal Indonesia: `(day: 'Sen', dm: '23 Des')`.
({String day, String dm}) shortDayMonthId(String dateStr) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(dateStr.trim());
  if (m == null) return (day: '-', dm: dateStr);
  final d = DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  return (day: _idDaysShort[d.weekday - 1], dm: '${d.day} ${_idMonthsShort[d.month - 1]}');
}

/// Format jam WIB (`HH:mm`) dari string ISO UTC/lokal (kosong -> fallback).
String formatIsoClockWib(String raw, {String fallback = '-'}) {
  final s = raw.trim();
  if (s.isEmpty) return fallback;
  final dt = DateTime.tryParse(s);
  if (dt == null) return s.length >= 16 ? s.substring(11, 16) : fallback;
  return formatClockWib(dt);
}

/// Divisor unit NutriFresh (`Gram` & `ml` = 1000; lainnya = 1).
double unitDivisor(String unit) {
  final u = unit.trim().toLowerCase();
  return (u == 'gram' || u == 'ml') ? 1000.0 : 1.0;
}

String formatQtyUnit(double qty, String unit) {
  final u = unit.trim();
  final uLow = u.toLowerCase();
  if (uLow == 'gram') {
    final abs = qty.abs();
    final sign = qty < 0 ? '-' : '';
    if (abs >= 1000) {
      final kg = abs / 1000.0;
      final str = (kg - kg.round()).abs() < 0.001
          ? '${kg.round()}'
          : kg.toStringAsFixed(kg * 10 == (kg * 10).round() ? 1 : 2).replaceAll('.', ',');
      return '$sign$str Kg';
    }
    return '$sign${abs.round()} gr';
  }
  if (uLow == 'ml') {
    final abs = qty.abs();
    final sign = qty < 0 ? '-' : '';
    if (abs >= 1000) {
      final l = abs / 1000.0;
      return '$sign${l.toStringAsFixed(2).replaceAll('.', ',')} L';
    }
    return '$sign${abs.round()} ml';
  }
  final clean = (qty - qty.round()).abs() < 0.001
      ? '${qty.round()}'
      : qty.toStringAsFixed(1).replaceAll('.', ',');
  return '$clean ${u.isEmpty ? 'Pcs' : u}';
}

/// Regex resmi isolasi Durian (100% selaras dengan `pos-ops-suite.js`).
final RegExp kDurianRegex = RegExp(
  r'(durian|duren|bawor|musang\s*king|duri\s*hitam|montong|manohara|ochee|black\s*thorn)',
  caseSensitive: false,
);

bool isDurianText(String name, [String category = '']) =>
    kDurianRegex.hasMatch(category) || kDurianRegex.hasMatch(name);

/// Generator ID unik bergaya NutriFresh Office (`CB-`, `RES-`, `DBT-`, `AST-`, `LN-`, `ANN-`).
String generateOfficeId(String prefix) {
  final ms = DateTime.now().millisecondsSinceEpoch;
  final rand = math.Random().nextInt(900) + 100;
  return '$prefix-$ms-$rand';
}

/// Helper parsing aman JSON/Supabase.
String asStr(dynamic v, [String fallback = '']) => v == null ? fallback : '$v'.trim();

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim())?.round() ?? fallback;
  return fallback;
}

double asDouble(dynamic v, [double fallback = 0.0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.').trim()) ?? fallback;
  return fallback;
}

bool asBool(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is String) {
    final s = v.toLowerCase().trim();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  if (v is num) return v != 0;
  return fallback;
}

Map<String, dynamic> asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return Map<String, dynamic>.from(v);
  return const {};
}

List<dynamic> asList(dynamic v) => v is List ? v : const [];
