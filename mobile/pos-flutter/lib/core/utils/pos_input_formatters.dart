import 'package:flutter/services.dart';

/// Format angka bulat dengan titik pemisah ribuan gaya Indonesia (`1500` -> `1.500`).
String formatIntThousands(num value) {
  final isNeg = value < 0;
  final digits = value.round().abs().toString();
  if (digits.length <= 3) return '${isNeg ? '-' : ''}$digits';
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromEnd = digits.length - i;
    buf.write(digits[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
  }
  return '${isNeg ? '-' : ''}$buf';
}

/// Parsing aman untuk input bilangan bulat bertitik ribuan (`"1.500"` -> `1500`, `"Rp 250.000"` -> `250000`).
int parseFormattedInt(String raw, [int fallback = 0]) {
  final clean = raw.replaceAll(RegExp(r'\D'), '');
  if (clean.isEmpty) return fallback;
  return int.tryParse(clean) ?? fallback;
}

/// Parsing aman untuk input desimal/angka bertitik Indonesia:
/// - `"1.500"` -> `1500.0`, `"250.000"` -> `250000.0` (kompatibel dengan `NfThousandsInputFormatter`)
/// - `"0.500"` -> `0.5` (nol di depan selalu desimal, bukan ribuan)
/// - `"1,5"` -> `1.5`, `"1.250,5"` -> `1250.5`, `"1.5"` -> `1.5`
double parseFormattedDecimal(String raw) {
  final s = raw.trim().replaceAll(RegExp(r'[^0-9.,]'), '');
  if (s.isEmpty) return 0;
  if (s.contains(',')) {
    final normalized = s.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }
  if (s.contains('.')) {
    final parts = s.split('.');
    if (parts.length > 2) {
      return double.tryParse(parts.join()) ?? 0;
    }
    if (parts.length == 2 &&
        parts[0] != '0' &&
        parts[1].length == 3 &&
        RegExp(r'^\d{3}$').hasMatch(parts[1])) {
      return double.tryParse('${parts[0]}${parts[1]}') ?? 0;
    }
    return double.tryParse(s) ?? 0;
  }
  return double.tryParse(s) ?? 0;
}

/// Parsing khusus input berat **Kilogram** (timbangan 3 angka di belakang titik/koma):
/// - `"5.255"` -> `5.255`, `"0.500"` -> `0.5`, `"1.500"` -> `1.5`, `"5,255"` -> `5.255`
/// Mencegah bug timbangan Kg 3 desimal melompat 1000× menjadi ton!
double parseKgDecimal(String raw) {
  final s = raw.trim().replaceAll(RegExp(r'[^0-9.,]'), '');
  if (s.isEmpty) return 0;
  if (s.contains(',')) {
    final normalized = s.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }
  if (s.contains('.')) {
    final parts = s.split('.');
    if (parts.length > 2) {
      return double.tryParse(parts.join()) ?? 0;
    }
    return double.tryParse(s) ?? 0;
  }
  return double.tryParse(s) ?? 0;
}

/// TextInputFormatter otomatis menambahkan titik pemisah ribuan (`1500` -> `1.500`, `150000` -> `150.000`).
/// Cocok untuk seluruh input **Gram** (timbangan kasir/busuk/opname) dan **Rupiah** (harga/tunai/ongkir/kulak).
class NfThousandsInputFormatter extends TextInputFormatter {
  const NfThousandsInputFormatter({this.maxDigits = 12});

  final int maxDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rawDigits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (rawDigits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    // Hilangkan nol di depan kecuali angka tunggal "0"
    var trimmed = rawDigits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (trimmed.length > maxDigits) {
      trimmed = trimmed.substring(0, maxDigits);
    }

    final formatted = _groupDigits(trimmed);

    // Hitung jumlah digit sebelum kursor di newValue agar posisi kursor tetap natural
    final selEnd = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor =
        newValue.text.substring(0, selEnd).replaceAll(RegExp(r'\D'), '').length;
    final leadingZerosRemoved = rawDigits.length - trimmed.length;
    final targetDigits = (digitsBeforeCursor - leadingZerosRemoved).clamp(0, trimmed.length);

    var cursorOffset = 0;
    var seenDigits = 0;
    while (cursorOffset < formatted.length && seenDigits < targetDigits) {
      if (formatted.codeUnitAt(cursorOffset) >= 48 &&
          formatted.codeUnitAt(cursorOffset) <= 57) {
        seenDigits++;
      }
      cursorOffset++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursorOffset),
    );
  }

  static String _groupDigits(String digits) {
    if (digits.length <= 3) return digits;
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      buf.write(digits[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return buf.toString();
  }
}
