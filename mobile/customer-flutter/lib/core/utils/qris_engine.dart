import 'dart:convert';

/// Engine QRIS Dinamis EMVCo TLV murni Dart (UTF-8 safe, CRC-16/CCITT-FALSE).
abstract final class QrisEngine {
  static const String defaultMandiriPayload =
      '00020101021126690021ID.CO.BANKMANDIRI.WWW01189360000801771838860211717718388640303UMI51440014ID.CO.QRIS.WWW0215ID10253873151180303UMI5204274153033605802ID5910NutriFresh6013Cilacap (Kab)61055322362070703A016304A14E';
  static const String defaultBriPayload =
      '00020101021126580013ID.CO.BRI.WWW01189360000200434207570208434207570303UMI51440014ID.CO.QRIS.WWW0215ID10266657771440303UMI5204549953033605802ID5912NUTRI FRESH.6007CILACAP61055322362070703A01630466FC';

  static String computeCrc16(String input) {
    final bytes = utf8.encode(input);
    var crc = 0xFFFF;
    for (final byte in bytes) {
      crc ^= (byte & 0xFF) << 8;
      for (var b = 0; b < 8; b++) {
        crc = (crc & 0x8000) != 0
            ? (((crc << 1) ^ 0x1021) & 0xFFFF)
            : ((crc << 1) & 0xFFFF);
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  static List<MapEntry<String, String>> _parseTlv(String raw) {
    final s = raw.replaceAll(RegExp(r'[\r\n\t]+'), '').trim();
    final bytes = utf8.encode(s);
    final out = <MapEntry<String, String>>[];
    var i = 0;
    while (i + 4 <= bytes.length) {
      final tag = utf8.decode(bytes.sublist(i, i + 2), allowMalformed: true);
      final lenStr =
          utf8.decode(bytes.sublist(i + 2, i + 4), allowMalformed: true);
      final len = int.tryParse(lenStr);
      if (!RegExp(r'^\d{2}$').hasMatch(tag) ||
          !RegExp(r'^\d{2}$').hasMatch(lenStr) ||
          len == null ||
          len < 0 ||
          i + 4 + len > bytes.length) {
        return const [];
      }
      final val = utf8.decode(
        bytes.sublist(i + 4, i + 4 + len),
        allowMalformed: true,
      );
      out.add(MapEntry(tag, val));
      i += 4 + len;
    }
    return i == bytes.length ? out : const [];
  }

  static bool isValidTlv(String raw) => _parseTlv(raw).isNotEmpty;

  static String detectBankKey(String payload) {
    final upper = payload.toUpperCase();
    if (upper.contains('ID.CO.BRI') ||
        upper.contains('93600002') ||
        upper.contains('ID1026665777144')) {
      return 'bri';
    }
    if (upper.contains('ID.CO.BANKMANDIRI') ||
        upper.contains('93600008') ||
        upper.contains('ID1025387315118')) {
      return 'mandiri';
    }
    return 'custom';
  }

  /// Menghasilkan payload QRIS Dinamis valid (CRC16-CCITT, UTF-8 byte lengths, strip tip 55/56/57).
  static String buildDynamicPayload(
    String staticPayload,
    int amountRp, {
    bool forceStatic = false,
  }) {
    final raw = staticPayload.replaceAll(RegExp(r'[\r\n\t]+'), '').trim();
    if (raw.length < 32) return '';
    final amt = forceStatic ? 0 : (amountRp < 0 ? 0 : amountRp);
    final tags = _parseTlv(raw);
    if (tags.isEmpty) return raw;

    final rebuilt = <MapEntry<String, String>>[];
    var insertedAmount = false;
    var hasTag01 = false;
    for (final entry in tags) {
      if (entry.key == '63' ||
          entry.key == '54' ||
          entry.key == '55' ||
          entry.key == '56' ||
          entry.key == '57') {
        continue;
      }
      if (entry.key == '01') {
        hasTag01 = true;
        rebuilt.add(MapEntry('01', amt > 0 ? '12' : '11'));
        continue;
      }
      rebuilt.add(entry);
      if (entry.key == '00' && !tags.any((t) => t.key == '01')) {
        hasTag01 = true;
        rebuilt.add(MapEntry('01', amt > 0 ? '12' : '11'));
      }
      if (entry.key == '53' && amt > 0) {
        rebuilt.add(MapEntry('54', '$amt'));
        insertedAmount = true;
      }
    }
    if (!hasTag01) {
      rebuilt.insert(0, MapEntry('01', amt > 0 ? '12' : '11'));
    }
    if (amt > 0 && !insertedAmount) {
      rebuilt.add(MapEntry('54', '$amt'));
    }

    final bodyBuf = StringBuffer();
    for (final entry in rebuilt) {
      final byteLen = utf8.encode(entry.value).length;
      bodyBuf.write(entry.key);
      bodyBuf.write(byteLen.toString().padLeft(2, '0'));
      bodyBuf.write(entry.value);
    }
    bodyBuf.write('6304');
    final body = bodyBuf.toString();
    return body + computeCrc16(body);
  }
}

/// Format Rupiah Indonesia tanpa ketergantungan locale intl.
String formatRupiah(num value) {
  final isNeg = value < 0;
  final digits = value.round().abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromEnd = digits.length - i;
    buf.write(digits[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
  }
  return '${isNeg ? '- ' : ''}Rp $buf';
}

/// Pembulatan nota NutriFresh ke kelipatan Rp 1.000 (minimum Rp 1.000 bila > 0).
int roundToThousand(num amount) {
  if (amount <= 0) return 0;
  final r = (amount / 1000.0).round() * 1000;
  return r == 0 ? 1000 : r;
}

/// Hitung subtotal item (mendukung Gram & ml dibagi 1000 serta paket hemat bundleQty/bundlePrice).
int calculateLineAmount({
  required double price,
  required String unit,
  required double qty,
  int bundleQty = 0,
  double bundlePrice = 0,
}) {
  if (qty <= 0 || price <= 0) return 0;
  final uLow = unit.trim().toLowerCase();
  final divisor = (uLow == 'gram' || uLow == 'ml') ? 1000.0 : 1.0;
  final double raw;
  if (bundleQty >= 2 && bundlePrice > 0 && qty >= bundleQty) {
    final bundleCount = (qty / bundleQty).floor();
    final remainder = (qty - (bundleCount * bundleQty)).clamp(0.0, qty);
    raw = (bundleCount * bundlePrice) + ((remainder / divisor) * price);
  } else {
    raw = (qty / divisor) * price;
  }
  return roundToThousand(raw);
}
