import 'dart:math' as math;

import 'qris_engine.dart';

/// Konversi angka Rupiah ke kalimat Terbilang Bahasa Indonesia (untuk Struk/Nota/Invoice).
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

String formatClockWib(DateTime dt, {bool withSeconds = false}) {
  final d = toWib(dt);
  final h = d.hour.toString().padLeft(2, '0');
  final m = d.minute.toString().padLeft(2, '0');
  if (!withSeconds) return '$h:$m';
  return '$h:$m:${d.second.toString().padLeft(2, '0')}';
}

const List<String> _idDaysShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const List<String> _idDaysFull = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];
const List<String> _idMonthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
const List<String> _idMonthsFull = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

String formatShortDateId(DateTime dt) {
  final d = toWib(dt);
  return '${_idDaysShort[d.weekday - 1]}, ${d.day} ${_idMonthsShort[d.month - 1]} ${d.year}';
}

String formatFullDateId(DateTime dt) {
  final d = toWib(dt);
  return '${_idDaysFull[d.weekday - 1]}, ${d.day} ${_idMonthsFull[d.month - 1]} ${d.year}';
}

String formatDateTimeId(DateTime dt) {
  final d = toWib(dt);
  return '${d.day.toString().padLeft(2, '0')} ${_idMonthsShort[d.month - 1]} ${d.year} ${formatClockWib(dt)} WIB';
}

String formatShortRupiah(num amount) {
  final abs = amount.abs();
  final sign = amount < 0 ? '-' : '';
  if (abs >= 1000000000) {
    return '${sign}Rp ${(abs / 1000000000).toStringAsFixed(1)}M';
  }
  if (abs >= 1000000) {
    final v = abs / 1000000;
    return '${sign}Rp ${v.toStringAsFixed(v >= 10 ? 1 : 2)}jt';
  }
  if (abs >= 10000) {
    return '${sign}Rp ${(abs / 1000).round()}rb';
  }
  return formatRupiah(amount);
}

String formatPosRupiah(num value) => formatRupiah(value);

/// Normalisasi nomor telepon Indonesia ke format `08...`.
String normalizePhoneId(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('62')) d = '0${d.substring(2)}';
  if (d.startsWith('8')) d = '0$d';
  return d;
}

/// Format nomor telepon ke format WhatsApp `628...`.
String phoneToWa62(String raw) {
  final norm = normalizePhoneId(raw);
  if (norm.startsWith('0')) return '62${norm.substring(1)}';
  return norm;
}

/// Divisor unit NutriFresh (`Gram` & `ml` = 1000; lainnya = 1).
double unitDivisor(String unit) {
  final u = unit.trim().toLowerCase();
  return (u == 'gram' || u == 'ml') ? 1000.0 : 1.0;
}

/// Label harga per satuan jual (`Gram` -> `Kg`, `ml` -> `Liter`).
String formatPriceUnitLabel(String unit) {
  final u = unit.trim().toLowerCase();
  if (u == 'gram') return 'Kg';
  if (u == 'ml') return 'Liter';
  return unit.trim().isEmpty ? 'Pcs' : unit.trim();
}

/// Format jumlah stok/qty agar mudah dibaca kasir (mis. `1500 Gram` -> `1,5 Kg`, `-2500 Gram` -> `-2,5 Kg`).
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
      final str = (l - l.round()).abs() < 0.001
          ? '${l.round()}'
          : l.toStringAsFixed(2).replaceAll('.', ',');
      return '$sign$str L';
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

/// Generator ID unik bergaya NutriFresh (`TRX-`, `EXP-`, `SHF-`, `HOLD-`).
String generatePosId(String prefix) {
  final ms = DateTime.now().millisecondsSinceEpoch;
  final rand = math.Random().nextInt(900) + 100;
  return '$prefix-$ms-$rand';
}

/// Token verifikasi resi digital acak 10 karakter hex-alnum.
String generateReceiptToken() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final rng = math.Random();
  return List.generate(10, (_) => chars[rng.nextInt(chars.length)]).join();
}
