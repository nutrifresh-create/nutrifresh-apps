import 'dart:math';

/// Format angka Rupiah & waktu Indonesia (WIB UTC+7) + Terbilang untuk Slip Gaji resmi.
String formatStaffRupiah(num value) {
  final neg = value < 0;
  final n = value.abs().round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    final rev = n.length - i;
    buf.write(n[i]);
    if (rev > 1 && rev % 3 == 1) buf.write('.');
  }
  return '${neg ? '-Rp ' : 'Rp '}$buf';
}

/// Waktu WIB (UTC+7) yang konsisten di semua perangkat & zona waktu.
DateTime nowWib() => DateTime.now().toUtc().add(const Duration(hours: 7));

DateTime toWib(DateTime dt) => dt.toUtc().add(const Duration(hours: 7));

String todayWibYmd() {
  final w = nowWib();
  return '${w.year.toString().padLeft(4, '0')}-${w.month.toString().padLeft(2, '0')}-${w.day.toString().padLeft(2, '0')}';
}

String currentWibYm() {
  final w = nowWib();
  return '${w.year.toString().padLeft(4, '0')}-${w.month.toString().padLeft(2, '0')}';
}

String formatYmd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String formatClockWib(DateTime dt, {bool withSeconds = false}) {
  final w = toWib(dt);
  final hh = w.hour.toString().padLeft(2, '0');
  final mm = w.minute.toString().padLeft(2, '0');
  if (!withSeconds) return '$hh:$mm';
  final ss = w.second.toString().padLeft(2, '0');
  return '$hh:$mm:$ss';
}

String formatIsoTimeWib(String iso) {
  if (iso.trim().isEmpty) return '--:--';
  final dt = DateTime.tryParse(iso);
  if (dt == null) return iso;
  return formatClockWib(dt);
}

const _hariId = <String>[
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

const _bulanId = <String>[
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

const _bulanShort = <String>[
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

String formatFullDateId(DateTime dt) {
  final w = toWib(dt);
  return '${_hariId[w.weekday - 1]}, ${w.day} ${_bulanId[w.month - 1]} ${w.year}';
}

String formatYmdLongId(String ymd) {
  final dt = DateTime.tryParse(ymd);
  if (dt == null) return ymd;
  return '${_hariId[dt.weekday - 1]}, ${dt.day} ${_bulanShort[dt.month - 1]} ${dt.year}';
}

String formatYmLabelId(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) return ym;
  final y = int.tryParse(parts[0]) ?? 2026;
  final m = (int.tryParse(parts[1]) ?? 1).clamp(1, 12);
  return '${_bulanId[m - 1]} $y';
}

String shortMonthId(int month) => _bulanShort[(month - 1).clamp(0, 11)];

String shortDayId(int weekday) {
  const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  return days[(weekday - 1).clamp(0, 6)];
}

/// Parse `"HH:mm"` menjadi menit dari 00:00.
int parseHmToMinutes(String hm, {int fallback = 420}) {
  final parts = hm.split(':');
  if (parts.length < 2) return fallback;
  final h = int.tryParse(parts[0].trim());
  final m = int.tryParse(parts[1].trim());
  if (h == null || m == null) return fallback;
  return h * 60 + m;
}

/// Jarak Haversine dalam meter.
double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * pi / 180.0;
  final dLng = (lng2 - lng1) * pi / 180.0;
  final a = sin(dLat / 2) * sin(dLat / 2) +
      cos(lat1 * pi / 180.0) *
          cos(lat2 * pi / 180.0) *
          sin(dLng / 2) *
          sin(dLng / 2);
  return r * 2 * atan2(sqrt(a), sqrt(1 - a));
}

String normalizeWaPhoneId(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('0')) d = '62${d.substring(1)}';
  if (d.startsWith('8')) d = '62$d';
  return d;
}

/// Konversi nominal Rupiah ke teks Terbilang Bahasa Indonesia (untuk Slip Gaji resmi).
String terbilangRupiah(int amount) {
  if (amount <= 0) return 'Nol Rupiah';
  final words = _terbilangCore(amount).trim().replaceAll(RegExp(r'\s+'), ' ');
  if (words.isEmpty) return 'Nol Rupiah';
  return '${words[0].toUpperCase()}${words.substring(1)} Rupiah';
}

String _terbilangCore(int n) {
  const satuan = [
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
  if (n < 12) return satuan[n];
  if (n < 20) return '${_terbilangCore(n - 10)} belas';
  if (n < 100) {
    final rem = n % 10;
    return '${_terbilangCore(n ~/ 10)} puluh${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 200) return 'seratus${n > 100 ? ' ${_terbilangCore(n - 100)}' : ''}';
  if (n < 1000) {
    final rem = n % 100;
    return '${_terbilangCore(n ~/ 100)} ratus${rem > 0 ? ' ${_terbilangCore(rem)}' : ''}';
  }
  if (n < 2000) return 'seribu${n > 1000 ? ' ${_terbilangCore(n - 1000)}' : ''}';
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

/// Format label jumlah item buah (Gram >= 1000 → Kg).
String formatOrderItemQty(num qty, String unit) {
  final u = unit.trim();
  if (u.toLowerCase() == 'gram') {
    if (qty >= 1000) {
      final kg = qty / 1000.0;
      final str = kg == kg.roundToDouble()
          ? kg.round().toString()
          : kg.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
      return '$str Kg';
    }
    return '${qty.round()} gr';
  }
  final qStr = qty == qty.roundToDouble() ? '${qty.round()}' : qty.toStringAsFixed(1);
  return u.isEmpty ? qStr : '$qStr $u';
}
