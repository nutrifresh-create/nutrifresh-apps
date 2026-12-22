import 'pos_input_formatters.dart';
import 'terbilang.dart';

/// Hasil parsing satu pesanan PO Parsel dari teks chat WhatsApp (format berlabel maupun singkat 1-baris).
class ParsedWaPoEntry {
  const ParsedWaPoEntry({
    required this.customerName,
    this.customerPhone = '',
    this.institution = '',
    required this.deliveryDate,
    this.deliveryTime = '09:00',
    required this.parcelTitle,
    this.qty = 1,
    this.unitPrice = 150000,
    this.deliveryMode = 'Diantar',
    this.address = '',
    this.cardMessage = '',
    this.paymentStatus = 'Belum Bayar',
    this.dpAmount = 0,
    this.rawSnippet = '',
  });

  final String customerName;
  final String customerPhone;
  final String institution;
  final DateTime deliveryDate;
  final String deliveryTime;
  final String parcelTitle;
  final int qty;
  final int unitPrice;
  final String deliveryMode; // 'Diantar' | 'Diambil'
  final String address;
  final String cardMessage;
  final String paymentStatus; // 'Belum Bayar' | 'DP' | 'Lunas'
  final int dpAmount;
  final String rawSnippet;

  int get subtotal => qty * unitPrice;
}

/// Mesin Auto-Parser chat WhatsApp untuk PO Parsel NutriFresh:
/// - Mendukung **1 PO** (berlabel per baris maupun 1 baris santai)
/// - Mendukung **Banyak PO beda nama dalam 1 pesan copas** (bernomor `1. 2. 3.`, bullet `- / •`, atau blok dipisah baris kosong)
/// - Mendukung header tanggal global di baris atas (misal: `PO Besok:` atau `PO 25/12:`) yang otomatis diwariskan ke semua PO di bawahnya!
class PosWaPoParser {
  PosWaPoParser._();

  static const String sampleMultiTemplate =
      'PO Besok:\n'
      '1. Bu Rina - 2 parsel keranjang 200rb jam 09.00 diantar Jl. Rinjani 12 (Lunas)\n'
      '2. Pak Budi (PT Pertamina) - 3 parsel box 300rb jam 10.30 diantar Kantor Pertamina DP 300rb ucapan: Selamat Sukses\n'
      '3. Mba Sari (081234567890) - 1 buket buah 150rb jam 14.00 diambil di toko';

  static final Map<String, int> _idMonths = {
    'jan': 1, 'januari': 1,
    'feb': 2, 'februari': 2,
    'mar': 3, 'maret': 3,
    'apr': 4, 'april': 4,
    'mei': 5,
    'jun': 6, 'juni': 6,
    'jul': 7, 'juli': 7,
    'agu': 8, 'ags': 8, 'agustus': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'okt': 10, 'oktober': 10,
    'nov': 11, 'november': 11,
    'des': 12, 'desember': 12,
  };

  /// Parse seluruh teks WA menjadi 1 atau banyak `ParsedWaPoEntry`.
  static List<ParsedWaPoEntry> parseBatch(String raw, {DateTime? nowRef}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];
    final now = nowRef ?? nowWib();
    final defaultDate = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));

    // Normalisasi newline
    final allLines = trimmed.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    // Cek apakah baris awal adalah header tanggal global (misal: "PO Besok:", "Jadwal 25/12:", "PO 25 Des")
    DateTime globalDate = defaultDate;
    final bodyLines = <String>[];
    var consumedHeader = false;
    for (var i = 0; i < allLines.length; i++) {
      final l = allLines[i].trim();
      if (!consumedHeader && bodyLines.isEmpty && l.isNotEmpty) {
        final isHeaderCandidate = _looksLikeDateHeaderOnly(l);
        if (isHeaderCandidate) {
          final parsedHdrDate = _extractDate(l, now);
          if (parsedHdrDate != null) globalDate = parsedHdrDate;
          consumedHeader = true;
          continue;
        }
      }
      bodyLines.add(allLines[i]);
    }

    final blocks = _splitIntoPoBlocks(bodyLines);
    final results = <ParsedWaPoEntry>[];
    for (final blk in blocks) {
      final entry = _parseSingleBlock(blk, now: now, fallbackDate: globalDate);
      if (entry != null) results.add(entry);
    }
    return results;
  }

  static bool _looksLikeDateHeaderOnly(String line) {
    final low = line.toLowerCase();
    // Jika baris mengandung harga (rb/k/rp) atau qty parsel, itu baris pesanan bukan header tanggal
    if (RegExp(r'\d\s*(?:rb|k|ribu)\b', caseSensitive: false).hasMatch(low)) return false;
    if (RegExp(r'\b(?:nama|pemesan|wa|alamat|ucapan|paket)\s*:', caseSensitive: false).hasMatch(low)) {
      return false;
    }
    if (RegExp(r'^\s*\d+[.)]\s+').hasMatch(line)) return false;
    final hasDateCue = low.contains('hari ini') ||
        low.contains('besok') ||
        low.contains('lusa') ||
        RegExp(r'\b\d{1,2}[\/\-]\d{1,2}\b').hasMatch(low) ||
        RegExp(r'\b\d{1,2}\s+(?:jan|feb|mar|apr|mei|jun|jul|agu|ags|sep|okt|nov|des)', caseSensitive: false)
            .hasMatch(low);
    final hasHeaderCue = low.startsWith('po') ||
        low.startsWith('jadwal') ||
        low.startsWith('daftar') ||
        low.startsWith('list') ||
        low.startsWith('order') ||
        low.endsWith(':');
    return hasDateCue && (hasHeaderCue || line.length <= 36);
  }

  static List<String> _splitIntoPoBlocks(List<String> lines) {
    final nonEmpty = lines.where((l) => l.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return const [];

    // 1. Cek pola bernomor: baris mulai dengan "1.", "2.", "1)", "2)"
    final numStarter = RegExp(r'^\s*\d{1,2}\s*[.)]\s+\S');
    final numberedIndices = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (numStarter.hasMatch(lines[i])) numberedIndices.add(i);
    }
    final prefixBeforeNumbers = numberedIndices.isNotEmpty && numberedIndices.first > 0
        ? lines.sublist(0, numberedIndices.first).join('\n')
        : '';
    final hasSingleOwnerHeaderBeforeNumbers =
        RegExp(r'^(?:nama|pemesan|atas\s*nama)\s*:', caseSensitive: false, multiLine: true)
            .hasMatch(prefixBeforeNumbers);
    if (numberedIndices.length >= 2 && !hasSingleOwnerHeaderBeforeNumbers) {
      final out = <String>[];
      for (var k = 0; k < numberedIndices.length; k++) {
        final start = numberedIndices[k];
        final end = k + 1 < numberedIndices.length ? numberedIndices[k + 1] : lines.length;
        final chunk = lines.sublist(start, end).join('\n').trim();
        if (chunk.isNotEmpty) out.add(chunk);
      }
      return out;
    }

    // 2. Cek pola pemisah blok dengan baris kosong (2+ paragraf di mana masing-masing tampak seperti 1 PO)
    final paragraphs = lines
        .join('\n')
        .split(RegExp(r'\n\s*\n+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (paragraphs.length >= 2) {
      final poLikeCount = paragraphs.where(_looksLikeStandalonePo).length;
      if (poLikeCount >= 2) {
        return paragraphs;
      }
    }

    // 3. Cek pola bullet atau multi-baris singkat (setiap baris punya harga/parsel sendiri)
    final bulletStarter = RegExp(r'^\s*[•*\-–]\s+\S');
    final bulletLines = nonEmpty.where((l) => bulletStarter.hasMatch(l)).toList();
    if (bulletLines.length >= 2 && bulletLines.where(_looksLikeStandalonePo).length >= 2) {
      final out = <String>[];
      final buf = StringBuffer();
      for (final l in lines) {
        if (bulletStarter.hasMatch(l) && buf.isNotEmpty) {
          out.add(buf.toString().trim());
          buf.clear();
        }
        if (l.trim().isNotEmpty) buf.writeln(l);
      }
      if (buf.isNotEmpty) out.add(buf.toString().trim());
      return out;
    }

    // 4. Cek apakah setiap baris non-kosong (tanpa label "Nama:") adalah 1 PO singkat 1-baris
    final labeledCount = nonEmpty
        .where((l) => RegExp(r'^(?:nama|pemesan|wa|hp|telp|instansi|kantor|paket|parsel|alamat|tujuan|ucapan|kartu|jam|tgl|tanggal|bayar|dp)\s*:', caseSensitive: false)
            .hasMatch(l.trim()))
        .length;
    if (labeledCount == 0 && nonEmpty.length >= 2) {
      final standaloneRows = nonEmpty.where(_looksLikeStandalonePo).length;
      if (standaloneRows >= 2) {
        return nonEmpty;
      }
    }

    // Default: 1 PO tunggal
    return [lines.join('\n').trim()];
  }

  static bool _looksLikeStandalonePo(String text) {
    final low = text.toLowerCase();
    final hasPrice = RegExp(r'(?:rp\.?\s*)?\d{2,4}\s*(?:k|rb|ribu)\b|rp\.?\s*\d{2,3}[.,]\d{3}', caseSensitive: false)
        .hasMatch(low);
    final hasParcelWord = RegExp(r'\b(?:parsel|parcel|buket|hampers|keranjang|piringan|paket\s*buah)\b', caseSensitive: false)
        .hasMatch(low);
    final hasNameLabel = RegExp(r'^(?:nama|pemesan)\s*:', caseSensitive: false, multiLine: true).hasMatch(low);
    return hasNameLabel || hasPrice || hasParcelWord;
  }

  static ParsedWaPoEntry? _parseSingleBlock(
    String rawBlock, {
    required DateTime now,
    required DateTime fallbackDate,
  }) {
    final block = rawBlock.trim();
    if (block.isEmpty) return null;

    // Bersihkan awalan nomor / bullet pada baris pertama
    final lines = block.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (lines.isEmpty) return null;
    lines[0] = lines[0].replaceFirst(RegExp(r'^(?:\d{1,2}\s*[.)]|[•*\-–])\s*'), '').trim();
    final cleanBlock = lines.join('\n');
    final singleLine = lines.join(' ');
    final lowerAll = cleanBlock.toLowerCase();

    var customerName = '';
    var customerPhone = '';
    var institution = '';
    var parcelTitle = '';
    var qty = 1;
    var unitPrice = 0;
    var deliveryDate = fallbackDate;
    var deliveryTime = '09:00';
    var deliveryMode = 'Diantar';
    var address = '';
    var cardMessage = '';
    var paymentStatus = 'Belum Bayar';
    var dpAmount = 0;

    // 1. Nomor WA
    final phoneM = RegExp(r'(\+?62|0)8[\d\s\-]{8,14}').firstMatch(cleanBlock);
    if (phoneM != null) {
      customerPhone = phoneM.group(0)!.replaceAll(RegExp(r'[^\d+]'), '');
    }

    // 2. Tanggal kirim
    final parsedDate = _extractDate(cleanBlock, now);
    if (parsedDate != null) deliveryDate = parsedDate;

    // 3. Jam kirim (bedakan jelas dengan tanggal/angka titik seperti 25.12.2026 atau 150.000)
    final timeM = RegExp(
      r'(?:(?:jam|pkl|pukul)[ \t]*:?[ \t]*([01]?\d|2[0-3])[:.]([0-5]\d)\b|\b([01]?\d|2[0-3]):([0-5]\d)\b|\b([01]?\d|2[0-3])\.([0-5]\d)[ \t]*(?:wib|wita|wit)\b)',
      caseSensitive: false,
    ).firstMatch(cleanBlock);
    if (timeM != null) {
      final hStr = timeM.group(1) ?? timeM.group(3) ?? timeM.group(5) ?? '9';
      final mStr = timeM.group(2) ?? timeM.group(4) ?? timeM.group(6) ?? '0';
      final hh = (int.tryParse(hStr) ?? 9).clamp(0, 23);
      final mm = (int.tryParse(mStr) ?? 0).clamp(0, 59);
      deliveryTime = '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
    } else {
      final hourOnly = RegExp(r'(?:jam|pkl|pukul)[ \t]*:?[ \t]*(\d{1,2})\b', caseSensitive: false).firstMatch(cleanBlock);
      if (hourOnly != null) {
        final hh = (int.tryParse(hourOnly.group(1)!) ?? 9).clamp(0, 23);
        deliveryTime = '${hh.toString().padLeft(2, '0')}:00';
      } else if (lowerAll.contains('maghrib') || lowerAll.contains('malam')) {
        deliveryTime = '18:30';
      } else if (lowerAll.contains('sore')) {
        deliveryTime = '16:00';
      } else if (lowerAll.contains('siang')) {
        deliveryTime = '12:00';
      } else if (lowerAll.contains('pagi')) {
        deliveryTime = '08:00';
      }
    }

    // 4. Mode kirim
    if (RegExp(r'\b(?:diambil|ambil\s*(?:di\s*toko|sendiri)|pickup)\b', caseSensitive: false).hasMatch(lowerAll)) {
      deliveryMode = 'Diambil';
    } else if (RegExp(r'\b(?:diantar|antar|kirim)\b', caseSensitive: false).hasMatch(lowerAll)) {
      deliveryMode = 'Diantar';
    }

    // 5. Status Pembayaran & DP
    final dpM = RegExp(
      r'\bdp[ \t]*:?[ \t]*(?:rp\.?[ \t]*)?(\d+(?:[.,]\d{1,2})?[ \t]*(?:jt|juta)|\d{1,4}[ \t]*(?:k|rb|ribu)|\d{1,3}(?:[.,]\d{3})+|\d{4,8})\b',
      caseSensitive: false,
    ).firstMatch(cleanBlock);
    if (dpM != null) {
      paymentStatus = 'DP';
      dpAmount = _parseMoneyToken(dpM.group(1)!);
    } else if (RegExp(r'\blunas\b', caseSensitive: false).hasMatch(lowerAll)) {
      paymentStatus = 'Lunas';
    } else if (RegExp(r'\bdp\b', caseSensitive: false).hasMatch(lowerAll)) {
      paymentStatus = 'DP';
    }

    // 6. Baris berlabel ("Nama:", "Instansi:", "Alamat:", "Ucapan:", "Paket:")
    for (final line in lines) {
      final colonIdx = line.indexOf(':');
      if (colonIdx <= 0 || colonIdx > 24) continue;
      final key = line.substring(0, colonIdx).trim().toLowerCase();
      final val = line.substring(colonIdx + 1).trim();
      if (val.isEmpty) continue;
      if (key == 'nama' || key == 'pemesan' || key == 'atas nama' || key == 'a.n' || key == 'an') {
        customerName = val;
      } else if (key.contains('instansi') || key.contains('kantor') || key == 'pt' || key.contains('perusahaan')) {
        institution = val;
      } else if (key.contains('alamat') || key.contains('tujuan') || key.contains('kirim ke') || key.contains('lokasi')) {
        address = val;
      } else if (key.contains('ucapan') || key.contains('kartu')) {
        cardMessage = val;
      } else if (key.contains('paket') || key.contains('parsel') || key.contains('parcel') || key.contains('pesanan')) {
        parcelTitle = val;
      } else if (key == 'qty' || key == 'jumlah' || key == 'jml') {
        final qVal = parseFormattedInt(val);
        if (qVal > 0) qty = qVal.clamp(1, 999);
      }
    }

    // 7. Inline ucapan (misal "... ucapan: Selamat Sukses")
    if (cardMessage.isEmpty) {
      final ucM = RegExp(r'(?:ucapan|kartu(?:\s*ucapan)?)\s*[:=]\s*([^\n]+)', caseSensitive: false)
          .firstMatch(cleanBlock);
      if (ucM != null) {
        cardMessage = ucM.group(1)!.replaceAll(RegExp(r'\((?:lunas|dp[^)]*)\)', caseSensitive: false), '').trim();
      }
    }

    // 8. Qty (pakai [ \t]* agar angka akhir baris seperti "15:30" tidak lintas newline ke label "Paket:")
    if (qty == 1) {
      final qtyM = RegExp(
        r'\b(\d{1,3})[ \t]*(?:x\b|pcs|pack|box|parsel|parcel|buket|hampers|paket|keranjang|piringan)\b(?![ \t]*:)',
        caseSensitive: false,
      ).firstMatch(cleanBlock);
      if (qtyM != null) {
        qty = (int.tryParse(qtyM.group(1)!) ?? 1).clamp(1, 999);
      }
    }

    // 9. Harga satuan (abaikan angka yang didahului "DP", dukung rb/k, jt/juta, & Rp 150.000 / 1.500.000)
    final withoutDp = dpM != null ? cleanBlock.replaceFirst(dpM.group(0)!, ' ') : cleanBlock;
    final priceJt = RegExp(r'@?[ \t]*(?:rp\.?[ \t]*)?(\d+(?:[.,]\d{1,2})?)[ \t]*(?:jt|juta)\b', caseSensitive: false)
        .firstMatch(withoutDp);
    final priceK = RegExp(r'@?[ \t]*(?:rp\.?[ \t]*)?(\d{2,4})[ \t]*(?:k|rb|ribu)\b', caseSensitive: false)
        .firstMatch(withoutDp);
    final priceFull = RegExp(r'@?[ \t]*(?:rp\.?[ \t]*)?(\d{1,3}(?:[.,]\d{3})+)\b', caseSensitive: false)
        .firstMatch(withoutDp);
    if (priceJt != null) {
      final numJt = double.tryParse(priceJt.group(1)!.replaceAll(',', '.')) ?? 1.0;
      unitPrice = (numJt * 1000000).round().clamp(5000, 50000000);
    } else if (priceK != null) {
      unitPrice = ((int.tryParse(priceK.group(1)!) ?? 150) * 1000).clamp(5000, 50000000);
    } else if (priceFull != null) {
      final parsedFull = parseFormattedInt(priceFull.group(1)!);
      if (parsedFull >= 10000) {
        unitPrice = parsedFull.clamp(5000, 50000000);
      }
    }
    if (unitPrice <= 0) unitPrice = 150000;

    // 10. Nama Paket Parsel bila belum dari label
    if (parcelTitle.isEmpty) {
      if (lowerAll.contains('piring')) {
        parcelTitle = 'Parsel Piringan';
      } else if (lowerAll.contains('box') || lowerAll.contains('kotak')) {
        parcelTitle = 'Parsel Box';
      } else if (lowerAll.contains('buket')) {
        parcelTitle = 'Buket Buah';
      } else if (lowerAll.contains('hampers')) {
        parcelTitle = 'Hampers Buah Premium';
      } else if (lowerAll.contains('keranjang')) {
        parcelTitle = 'Parsel Keranjang';
      } else {
        parcelTitle = 'Parsel Buah Segar';
      }
      if (lowerAll.contains('pita')) parcelTitle = '$parcelTitle + Pita';
      if (lowerAll.contains('balon')) parcelTitle = '$parcelTitle + Balon';
      if (lowerAll.contains('boneka')) parcelTitle = '$parcelTitle + Boneka';
      if (lowerAll.contains('coklat')) parcelTitle = '$parcelTitle + Coklat';
    }

    // 11. Nama Pemesan & Instansi bila tidak memakai label "Nama:"
    if (customerName.isEmpty) {
      final firstLine = lines.first
          .replaceFirst(RegExp(r'^(?:halo|assalamualaikum|kak|min|po)\s*[,:\-]*\s*', caseSensitive: false), '')
          .trim();
      // Cek pola "Bu Rina (PT Pertamina) - ..." atau "Bu Rina - 2 parsel..."
      final dashSplit = firstLine.split(RegExp(r'\s*[-–—|]\s*'));
      var namePart = dashSplit.first.trim();
      if (dashSplit.length == 1) {
        final beforeOrder = RegExp(
          r'^([A-Za-z][A-Za-z.\s()]{1,42}?)(?=\s+\d|\s+(?:parsel|parcel|buket|hampers|paket)\b|$)',
          caseSensitive: false,
        ).firstMatch(firstLine);
        if (beforeOrder != null) namePart = beforeOrder.group(1)!.trim();
      }
      // Ekstrak isi kurung: bisa nomor WA atau nama instansi
      final parenM = RegExp(r'\(([^)]+)\)').firstMatch(namePart);
      if (parenM != null) {
        final inside = parenM.group(1)!.trim();
        if (RegExp(r'^(\+?62|0)8\d+').hasMatch(inside.replaceAll(RegExp(r'[\s\-]'), ''))) {
          if (customerPhone.isEmpty) customerPhone = inside.replaceAll(RegExp(r'[^\d+]'), '');
        } else if (institution.isEmpty && !RegExp(r'^(?:lunas|dp)$', caseSensitive: false).hasMatch(inside)) {
          institution = inside;
        }
        namePart = namePart.replaceFirst(parenM.group(0)!, '').trim();
      }
      // Bersihkan sisa nomor HP yang nempel di nama
      namePart = namePart.replaceAll(RegExp(r'(\+?62|0)8[\d\s\-]{8,14}'), '').trim();
      customerName = namePart.isNotEmpty ? namePart : 'Pemesan PO';
    }

    // 12. Alamat bila mode Diantar dan belum dari label "Alamat:"
    if (address.isEmpty && deliveryMode == 'Diantar') {
      final addrM = RegExp(
        r'(?:diantar(?:\s*ke)?|kirim(?:\s*ke)?|alamat)\s*(?:(?:jam|pkl|pukul)\s*\d{1,2}(?:[:.]\d{2})?\s*)?(.+)',
        caseSensitive: false,
      ).firstMatch(singleLine);
      if (addrM != null) {
        var rawAddr = addrM.group(1)!.trim();
        // Potong sebelum kata kunci status bayar / ucapan / DP
        rawAddr = rawAddr
            .split(RegExp(r'\b(?:ucapan|kartu|dp\b|lunas|belum\s*bayar)\b|\((?:lunas|dp)', caseSensitive: false))
            .first
            .replaceAll(RegExp(r'[,;\-\s]+$'), '')
            .trim();
        if (rawAddr.length >= 3) address = rawAddr;
      }
    }

    if (paymentStatus == 'Lunas') {
      dpAmount = qty * unitPrice;
    }

    return ParsedWaPoEntry(
      customerName: customerName,
      customerPhone: customerPhone,
      institution: institution,
      deliveryDate: deliveryDate,
      deliveryTime: deliveryTime,
      parcelTitle: parcelTitle,
      qty: qty,
      unitPrice: unitPrice,
      deliveryMode: deliveryMode,
      address: deliveryMode == 'Diambil' ? 'DIAMBIL DI TOKO' : address,
      cardMessage: cardMessage,
      paymentStatus: paymentStatus,
      dpAmount: dpAmount,
      rawSnippet: cleanBlock,
    );
  }

  static int _parseMoneyToken(String raw) {
    final low = raw.trim().toLowerCase();
    final jtM = RegExp(r'^(\d+(?:[.,]\d{1,2})?)\s*(?:jt|juta)$').firstMatch(low);
    if (jtM != null) {
      final numJt = double.tryParse(jtM.group(1)!.replaceAll(',', '.')) ?? 0;
      return (numJt * 1000000).round();
    }
    final kM = RegExp(r'^(\d{1,4})\s*(?:k|rb|ribu)$').firstMatch(low);
    if (kM != null) return (int.tryParse(kM.group(1)!) ?? 0) * 1000;
    return parseFormattedInt(low);
  }

  static DateTime? _extractDate(String text, DateTime now) {
    final low = text.toLowerCase();
    final baseToday = DateTime(now.year, now.month, now.day);
    if (low.contains('hari ini')) return baseToday;
    if (low.contains('lusa')) return baseToday.add(const Duration(days: 2));
    if (low.contains('besok')) return baseToday.add(const Duration(days: 1));

    // Format "25 Des" / "25 Desember 2026"
    final textMonth = RegExp(
      r'\b(\d{1,2})\s+(jan(?:uari)?|feb(?:ruari)?|mar(?:et)?|apr(?:il)?|mei|jun(?:i)?|jul(?:i)?|agu(?:stus)?|ags|sep(?:t(?:ember)?)?|okt(?:ober)?|nov(?:ember)?|des(?:ember)?)(?:\s+(\d{2,4}))?\b',
      caseSensitive: false,
    ).firstMatch(low);
    if (textMonth != null) {
      final d = (int.tryParse(textMonth.group(1)!) ?? now.day).clamp(1, 31);
      final mKey = textMonth.group(2)!.toLowerCase();
      final m = _idMonths[mKey] ?? now.month;
      final yRaw = textMonth.group(3);
      final y = yRaw != null
          ? (yRaw.length == 2 ? 2000 + (int.tryParse(yRaw) ?? 26) : (int.tryParse(yRaw) ?? now.year))
          : now.year;
      return DateTime(y, m, d);
    }

    // Format "25/12" atau "25-12-2026"
    final dm = RegExp(r'\b(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{2,4}))?\b').firstMatch(text);
    if (dm != null) {
      final d = (int.tryParse(dm.group(1)!) ?? now.day).clamp(1, 31);
      final m = (int.tryParse(dm.group(2)!) ?? now.month).clamp(1, 12);
      final yRaw = dm.group(3);
      final y = yRaw != null
          ? (yRaw.length == 2 ? 2000 + (int.tryParse(yRaw) ?? 26) : (int.tryParse(yRaw) ?? now.year))
          : now.year;
      return DateTime(y, m, d);
    }
    return null;
  }
}
