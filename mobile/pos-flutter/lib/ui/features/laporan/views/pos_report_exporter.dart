import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/services/nf_file_share.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../domain/models/pos_models.dart';

/// Satu lembar kerja Excel OOXML (.xlsx asli — terbuka langsung tanpa peringatan di Excel, Google Sheets, WPS & Numbers).
class PosExcelSheet {
  const PosExcelSheet({
    required this.name,
    required this.headers,
    required this.rows,
    this.currencyColumns = const {},
  });

  final String name;
  final List<String> headers;
  final List<List<dynamic>> rows;
  final Set<int> currencyColumns;
}

/// Pembuat arsip ZIP murni Dart (metode STORE tanpa dependensi eksternal) untuk paket OOXML `.xlsx`.
class _SimpleZipBuilder {
  final _entries = <({String name, Uint8List bytes, int crc, int offset})>[];
  final _out = BytesBuilder(copy: false);

  static final List<int> _crcTable = _buildCrcTable();

  static List<int> _buildCrcTable() {
    final table = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[n] = c;
    }
    return table;
  }

  static int _crc32(Uint8List data) {
    var c = 0xFFFFFFFF;
    for (var i = 0; i < data.length; i++) {
      c = _crcTable[(c ^ data[i]) & 0xFF] ^ (c >>> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static void _u16(BytesBuilder b, int v) {
    b.addByte(v & 0xFF);
    b.addByte((v >> 8) & 0xFF);
  }

  static void _u32(BytesBuilder b, int v) {
    b.addByte(v & 0xFF);
    b.addByte((v >> 8) & 0xFF);
    b.addByte((v >> 16) & 0xFF);
    b.addByte((v >> 24) & 0xFF);
  }

  void addStringFile(String path, String content) {
    final nameBytes = Uint8List.fromList(utf8.encode(path));
    final dataBytes = Uint8List.fromList(utf8.encode(content));
    final crc = _crc32(dataBytes);
    final offset = _out.length;

    // Local file header (PK\x03\x04)
    _u32(_out, 0x04034B50);
    _u16(_out, 20); // version needed 2.0
    _u16(_out, 0x0800); // UTF-8 filename flag
    _u16(_out, 0); // compression method: STORE
    _u16(_out, 0); // mod time
    _u16(_out, 0x5821); // mod date
    _u32(_out, crc);
    _u32(_out, dataBytes.length);
    _u32(_out, dataBytes.length);
    _u16(_out, nameBytes.length);
    _u16(_out, 0); // extra field length
    _out.add(nameBytes);
    _out.add(dataBytes);

    _entries.add((name: path, bytes: dataBytes, crc: crc, offset: offset));
  }

  Uint8List build() {
    final cdStart = _out.length;
    for (final e in _entries) {
      final nameBytes = Uint8List.fromList(utf8.encode(e.name));
      // Central directory file header (PK\x01\x02)
      _u32(_out, 0x02014B50);
      _u16(_out, 20); // version made by
      _u16(_out, 20); // version needed
      _u16(_out, 0x0800); // UTF-8 flag
      _u16(_out, 0); // STORE
      _u16(_out, 0); // mod time
      _u16(_out, 0x5821); // mod date
      _u32(_out, e.crc);
      _u32(_out, e.bytes.length);
      _u32(_out, e.bytes.length);
      _u16(_out, nameBytes.length);
      _u16(_out, 0); // extra len
      _u16(_out, 0); // comment len
      _u16(_out, 0); // disk number start
      _u16(_out, 0); // internal file attrs
      _u32(_out, 0); // external file attrs
      _u32(_out, e.offset);
      _out.add(nameBytes);
    }
    final cdSize = _out.length - cdStart;

    // End of central directory record (PK\x05\x06)
    _u32(_out, 0x06054B50);
    _u16(_out, 0); // disk number
    _u16(_out, 0); // disk with CD
    _u16(_out, _entries.length);
    _u16(_out, _entries.length);
    _u32(_out, cdSize);
    _u32(_out, cdStart);
    _u16(_out, 0); // comment len
    return _out.toBytes();
  }
}

/// Mesin Ekspor Laporan Excel OOXML Asli (`.xlsx` hingga 14 Sheet penuh) untuk NutriFresh POS Flutter.
/// - Mematuhi RBAC ketat: kolom HPP / Modal / Laba / Prive hanya ditulis bila `includeCost == true`.
/// - Memperbaiki Web Bug #4: Prive & Kulakan Cash dipisah di bagian informasi kas dan tidak mengurangi Laba Bersih!
class PosReportExporter {
  PosReportExporter._();

  static final RegExp _invalidXmlCtrl = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  static String _xmlEsc(dynamic v) => '$v'
      .replaceAll(_invalidXmlCtrl, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _safeSheetName(String raw, Set<String> used) {
    var cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), '_').trim();
    if (cleaned.isEmpty) cleaned = 'Sheet';
    if (cleaned.length > 31) cleaned = cleaned.substring(0, 31);
    var candidate = cleaned;
    var idx = 2;
    while (used.contains(candidate.toLowerCase())) {
      final suffix = '_$idx';
      final base = cleaned.length + suffix.length > 31
          ? cleaned.substring(0, 31 - suffix.length)
          : cleaned;
      candidate = '$base$suffix';
      idx++;
    }
    used.add(candidate.toLowerCase());
    return candidate;
  }

  static String _colLetters(int zeroBasedCol) {
    var n = zeroBasedCol + 1;
    final chars = <int>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      chars.add(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return String.fromCharCodes(chars.reversed);
  }

  static String _buildWorksheetXml(PosExcelSheet sheet) {
    final colCount = sheet.headers.length;
    final widths = List<double>.filled(colCount, 12.0);
    for (var c = 0; c < colCount; c++) {
      final hLen = sheet.headers[c].length.toDouble() + 4;
      if (hLen > widths[c]) widths[c] = hLen;
    }
    for (final r in sheet.rows) {
      for (var c = 0; c < colCount && c < r.length; c++) {
        final len = '${r[c]}'.length.toDouble() + 3;
        if (len > widths[c]) widths[c] = len;
      }
    }

    final buf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<cols>');
    for (var c = 0; c < colCount; c++) {
      final w = widths[c].clamp(10.0, 44.0).toStringAsFixed(1);
      buf.write('<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
    }
    buf
      ..write('</cols>')
      ..write('<sheetData>')
      ..write('<row r="1" ht="22" customHeight="1">');

    for (var c = 0; c < colCount; c++) {
      final ref = '${_colLetters(c)}1';
      buf.write('<c r="$ref" t="inlineStr" s="1"><is><t>${_xmlEsc(sheet.headers[c])}</t></is></c>');
    }
    buf.write('</row>');

    for (var rIdx = 0; rIdx < sheet.rows.length; rIdx++) {
      final r = sheet.rows[rIdx];
      final rowNum = rIdx + 2;
      buf.write('<row r="$rowNum">');
      for (var c = 0; c < colCount; c++) {
        final ref = '${_colLetters(c)}$rowNum';
        final val = c < r.length ? r[c] : '';
        if (val is num && val.isFinite) {
          final style = sheet.currencyColumns.contains(c) ? ' s="2"' : '';
          buf.write('<c r="$ref"$style><v>$val</v></c>');
        } else {
          final text = _xmlEsc(val ?? '');
          buf.write('<c r="$ref" t="inlineStr"><is><t xml:space="preserve">$text</t></is></c>');
        }
      }
      buf.write('</row>');
    }

    buf.write('</sheetData></worksheet>');
    return buf.toString();
  }

  /// Bangun dokumen multi-sheet Excel OOXML asli (`.xlsx`).
  static Uint8List buildExcelWorkbookBytes(List<PosExcelSheet> sheets) {
    final effectiveSheets = sheets.isEmpty
        ? const [
            PosExcelSheet(name: 'Ringkasan', headers: ['Info'], rows: [['Tidak ada data']])
          ]
        : sheets;

    final zip = _SimpleZipBuilder();
    final usedNames = <String>{};
    final safeNames = effectiveSheets.map((s) => _safeSheetName(s.name, usedNames)).toList();

    // 1. [Content_Types].xml
    final ct = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..write('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
      ..write('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
    for (var i = 0; i < effectiveSheets.length; i++) {
      ct.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    ct.write('</Types>');
    zip.addStringFile('[Content_Types].xml', ct.toString());

    // 2. _rels/.rels
    zip.addStringFile(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>',
    );

    // 3. xl/workbook.xml
    final wb = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..write('<sheets>');
    for (var i = 0; i < safeNames.length; i++) {
      wb.write('<sheet name="${_xmlEsc(safeNames[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    wb.write('</sheets></workbook>');
    zip.addStringFile('xl/workbook.xml', wb.toString());

    // 4. xl/_rels/workbook.xml.rels
    final rels = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (var i = 0; i < effectiveSheets.length; i++) {
      rels.write('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>');
    }
    rels.write('<Relationship Id="rId${effectiveSheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
    rels.write('</Relationships>');
    zip.addStringFile('xl/_rels/workbook.xml.rels', rels.toString());

    // 5. xl/styles.xml (s=0 normal, s=1 header teal bold putih, s=2 currency #,##0)
    zip.addStringFile(
      'xl/styles.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0"/></numFmts>'
      '<fonts count="2">'
      '<font><sz val="10"/><color rgb="FF1F2937"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="3">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/><bgColor indexed="64"/></patternFill></fill>'
      '</fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="3">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '</cellXfs>'
      '</styleSheet>',
    );

    // 6. xl/worksheets/sheet1..N.xml
    for (var i = 0; i < effectiveSheets.length; i++) {
      zip.addStringFile('xl/worksheets/sheet${i + 1}.xml', _buildWorksheetXml(effectiveSheets[i]));
    }

    return zip.build();
  }

  /// Bangun Laporan Excel Lengkap **14 Sheet** (1:1 setara Web POS + strict RBAC).
  static Uint8List buildFull14SheetWorkbookBytes({
    required String branchName,
    required PosReportPeriod period,
    required PosFinancialSummary summary,
    required PosStockValuation valuation,
    required List<PosTransaction> periodTxs,
    required List<PosExpense> periodExpenses,
    required List<PosShiftLog> periodShifts,
    required List<PosPurchase> periodPurchases,
    required List<PosStockFlowRow> stockFlowRows,
    required List<PosWasteLog> periodWasteLogs,
    required List<PosSupplyUsage> periodSupplyUsages,
    required List<PosProduct> products,
    required List<PosMember> members,
    required bool includeCost,
  }) {
    final activeTxs = periodTxs.where((t) => !t.isCancelled).toList();
    final activeExpenses = periodExpenses
        .where((e) => !e.isVoided && (includeCost || !e.isPrive))
        .toList();
    final activeShifts = periodShifts.where((s) => !s.isVoided).toList();
    final activePurchases = periodPurchases.where((p) => !p.isVoided).toList();
    final productionLogs = periodWasteLogs.where((w) => !w.isVoided && w.isKitchenProduction).toList();
    final trueWasteLogs = periodWasteLogs.where((w) => w.isTrueWaste).toList();
    final activeSupplies = periodSupplyUsages.where((u) => !u.isVoided).toList();

    // Sheet 1: 1_Ringkasan_Keuangan
    final s1Rows = <List<dynamic>>[
      ['Cabang', branchName, ''],
      ['Periode Laporan', period.label, ''],
      ['Waktu Ekspor (WIB)', formatDateTimeId(DateTime.now()), ''],
      ['Jumlah Nota Aktif', summary.txCount, 'Nota'],
      ['Omset Penjualan (Bruto)', summary.omsetGross, 'Rp'],
      if (includeCost) ['Total HPP / Modal Terjual', summary.totalHpp, 'Rp'],
      ['Biaya Admin / Platform', summary.platformFees, 'Rp'],
      if (includeCost) ['Laba Kotor Penjualan', summary.grossProfit, 'Rp'],
      ['Beban Operasional Murni', summary.operatingExpenses, 'Rp'],
      ['Kerugian Buah Rusak / Susut', includeCost ? summary.wasteLossCost : 0, 'Rp'],
      ['Omset Event CFD (Selesai)', summary.cfdGross, 'Rp'],
      if (includeCost) ['Laba Bersih CFD', summary.cfdNetProfit, 'Rp'],
      if (includeCost) ['LABA BERSIH USAHA', summary.netProfit, 'Rp'],
      ['--- RINCIAN METODE BAYAR ---', '', ''],
      ['Penjualan Tunai', summary.cashSales, 'Rp'],
      ['Penjualan QRIS', summary.qrisSales, 'Rp'],
      ['Penjualan Transfer / EDC', summary.transferSales, 'Rp'],
      ['Piutang Belum Lunas', summary.piutangUnpaid, 'Rp'],
      ['--- INFO KAS (TIDAK DOUBLE-COUNT LABA) ---', '', ''],
      if (includeCost) ['Prive / Tarik Untung Owner', summary.priveTotal, 'Rp'],
      ['Kulakan Bayar Cash Laci', summary.kulakanCashTotal, 'Rp'],
      ['Kas Masuk Manual Laci', summary.cashInManualTotal, 'Rp'],
      ['--- VALUASI ASET STOK REAL-TIME ---', '', ''],
      if (includeCost) ['Total Modal Stok Aktif', valuation.totalModalValue, 'Rp'],
      ['Potensi Omset Jual Stok', valuation.totalPotentialRevenue, 'Rp'],
      ['Total SKU Aktif / Stok Minus', '${valuation.activeSkuCount} aktif / ${valuation.minusSkuCount} minus', 'SKU'],
    ];

    // Sheet 2: 2_Penjualan_Nota
    final s2Headers = [
      'Waktu (WIB)',
      'No Nota',
      'Kasir',
      'Kanal',
      'Pelanggan',
      'Mode',
      'Metode Bayar',
      'Status QRIS',
      'Status Piutang',
      'Total Diskon',
      'Total Bayar',
      if (includeCost) 'HPP Modal',
      if (includeCost) 'Laba Kotor',
      'Catatan',
    ];
    final s2Rows = activeTxs.map((t) {
      final totalDisc = t.memberDiscount + t.overallDiscount + t.voucherDiscount + t.pointsRedeemDiscount;
      final qrisTxt = (t.paymentMethod == 'QRIS' || t.splitQris > 0)
          ? (t.qrisVerified ? 'Terverifikasi' : 'Belum Dicek')
          : '-';
      final piutangTxt = t.paymentMethod == 'Piutang'
          ? (t.piutangStatus == 'lunas' ? 'Lunas (${t.piutangPaidMethod})' : 'Belum Lunas')
          : '-';
      return [
        formatDateTimeId(t.date),
        t.id,
        t.cashier,
        t.salesChannel,
        t.customerName,
        t.buyerMode,
        t.paymentMethod,
        qrisTxt,
        piutangTxt,
        totalDisc,
        t.total,
        if (includeCost) t.totalCost,
        if (includeCost) t.grossProfit,
        t.referenceNote,
      ];
    }).toList();

    // Sheet 3: 3_Detail_Item_Terjual
    final s3Headers = [
      'Waktu (WIB)',
      'No Nota',
      'Pelanggan',
      'Produk',
      'Kategori',
      'Qty',
      'Satuan',
      'Harga Satuan',
      'Diskon Item',
      'Subtotal',
      if (includeCost) 'HPP Baris',
      'Catatan Item',
    ];
    final s3Rows = <List<dynamic>>[];
    for (final t in activeTxs) {
      for (final it in t.items) {
        s3Rows.add([
          formatDateTimeId(t.date),
          t.id,
          t.customerName,
          it.name,
          it.category,
          it.qty,
          it.unit,
          it.price.round(),
          it.itemDiscount,
          it.subtotal,
          if (includeCost) it.totalLineCost.round(),
          it.itemNote,
        ]);
      }
    }

    // Sheet 4: 4_Produk_Terlaris
    final aggMap = <String, ({
      String name,
      String category,
      String unit,
      double qty,
      int txCount,
      int omset,
      int hpp,
    })>{};
    for (final t in activeTxs) {
      for (final it in t.items) {
        if (it.isShippingItem) continue;
        final key = '${it.id}|${it.name}';
        final prev = aggMap[key];
        aggMap[key] = (
          name: it.name,
          category: it.category,
          unit: it.unit,
          qty: (prev?.qty ?? 0) + it.qty,
          txCount: (prev?.txCount ?? 0) + 1,
          omset: (prev?.omset ?? 0) + it.subtotal,
          hpp: (prev?.hpp ?? 0) + it.totalLineCost.round(),
        );
      }
    }
    final topItems = aggMap.values.toList()..sort((a, b) => b.omset.compareTo(a.omset));
    final s4Headers = [
      'Peringkat',
      'Nama Produk',
      'Kategori',
      'Total Terjual',
      'Frekuensi Nota',
      'Total Omset',
      if (includeCost) 'Total HPP',
      if (includeCost) 'Laba Kotor',
    ];
    final s4Rows = <List<dynamic>>[];
    for (var i = 0; i < topItems.length; i++) {
      final x = topItems[i];
      s4Rows.add([
        i + 1,
        x.name,
        x.category,
        formatQtyUnit(x.qty, x.unit),
        x.txCount,
        x.omset,
        if (includeCost) x.hpp,
        if (includeCost) x.omset - x.hpp,
      ]);
    }

    // Sheet 5: 5_Kas_Keluar_Masuk
    final s5Rows = activeExpenses
        .map((e) => [
              formatDateTimeId(e.date),
              e.id,
              e.category,
              e.description,
              e.cashier,
              e.isCashIn ? e.amount : -e.amount,
              e.linkedPurchaseId,
            ])
        .toList();

    // Sheet 6: 6_Tutup_Shift
    final s6Rows = activeShifts
        .map((s) => [
              formatDateTimeId(s.openedAt),
              formatDateTimeId(s.closedAt),
              s.id,
              s.cashier,
              s.initialCash,
              s.cashSales,
              s.cashInManual,
              s.cashExpenses,
              s.expectedCash,
              s.actualCash,
              s.discrepancy,
              s.status,
              s.qrisSales,
              s.transferSales,
              s.depositToOffice,
              s.durianRecap?.totalNet ?? 0,
              s.note,
            ])
        .toList();

    // Sheet 7: 7_Kulakan_Supplier
    final s7Headers = [
      'Waktu (WIB)',
      'ID Faktur',
      'Supplier',
      'No Nota',
      'Ringkasan Item',
      'Jumlah Baris',
      if (includeCost) 'Total Modal',
      if (includeCost) 'Cash Laci',
      if (includeCost) 'Transfer Owner',
      if (includeCost) 'Tempo',
      'Status Bayar',
      'Jatuh Tempo',
      'Staf',
    ];
    final s7Rows = activePurchases
        .map((p) => [
              formatDateTimeId(p.date),
              p.id,
              p.supplierName,
              p.invoiceNo,
              p.productName,
              p.effectiveItems.length,
              if (includeCost) p.totalCost,
              if (includeCost) p.cashFromDrawer,
              if (includeCost) p.transferByOwner,
              if (includeCost) p.tempoAmount,
              p.paymentStatus,
              p.dueDate,
              p.staffName,
            ])
        .toList();

    // Sheet 8: 8_Buah_Keluar_Masuk
    final s8Rows = stockFlowRows
        .map((r) => [
              r.name,
              r.category,
              r.unit,
              formatQtyUnit(r.inKulak, r.unit),
              formatQtyUnit(r.outSold, r.unit),
              formatQtyUnit(r.outWaste, r.unit),
              formatQtyUnit(r.outOther, r.unit),
              '${r.netPeriod >= 0 ? '+' : ''}${formatQtyUnit(r.netPeriod, r.unit)}',
              formatQtyUnit(r.currentStock, r.unit),
              r.isMinus ? 'MINUS' : (r.hasMove ? 'BERGERAK' : 'DIAM'),
            ])
        .toList();

    // Sheet 9: 9_Dapur_Jus_Potong_Parsel
    final s9Rows = productionLogs
        .map((w) => [
              formatDateTimeId(w.date),
              w.id,
              w.productName,
              formatQtyUnit(w.qty, w.unit),
              w.displayReason,
              w.recipeSnapshot
                  .map((r) => '${r.name.isNotEmpty ? r.name : r.id} (${r.qty.round()})')
                  .join(', '),
              w.staffName,
            ])
        .toList();

    // Sheet 10: 10_Buah_Rusak_Susut
    final s10Headers = [
      'Waktu (WIB)',
      'ID',
      'Produk',
      'Jumlah',
      if (includeCost) 'Estimasi Rugi (Rp)',
      'Alasan / Keterangan',
      'Staf',
    ];
    final s10Rows = trueWasteLogs
        .map((w) => [
              formatDateTimeId(w.date),
              w.id,
              w.productName,
              formatQtyUnit(w.qty, w.unit),
              if (includeCost) w.lossCost,
              w.displayReason,
              w.staffName,
            ])
        .toList();

    // Sheet 11: 11_Pemakaian_Bahan
    final s11Rows = activeSupplies
        .map((u) => [
              formatDateTimeId(u.date),
              u.id,
              u.itemName,
              formatQtyUnit(u.qty, u.unit),
              u.note,
              u.staffName,
            ])
        .toList();

    // Sheet 12: 12_Stok_Aset_Saat_Ini
    final sortedProds = List<PosProduct>.from(products)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final s12Headers = [
      'PLU / Barcode',
      'Nama Produk',
      'Kategori',
      'Status',
      'Satuan',
      'Stok Saat Ini',
      'Min Stok',
      'Harga Jual',
      if (includeCost) 'HPP Modal',
      if (includeCost) 'Nilai Modal Stok',
      'Potensi Omset',
    ];
    final s12Rows = sortedProds.map((p) {
      final div = unitDivisor(p.unit);
      final posUnits = p.stock > 0 ? p.stock / div : 0.0;
      return [
        p.barcode,
        p.name,
        p.category,
        p.active ? 'Aktif' : 'Non-Aktif',
        p.unit,
        formatQtyUnit(p.stock, p.unit),
        formatQtyUnit(p.minStock, p.unit),
        p.price.round(),
        if (includeCost) p.cost.round(),
        if (includeCost) (posUnits * p.cost).round(),
        p.isHiddenInternal ? 0 : (posUnits * p.price).round(),
      ];
    }).toList();

    // Sheet 13: 13_Database_Member
    final s13Rows = members
        .map((m) => [
              m.id,
              m.memberCode,
              m.name,
              m.phone,
              m.isGuest ? 'Tamu' : 'Member Resmi',
              m.tier,
              m.points,
              m.visits,
              m.totalSpend,
            ])
        .toList();

    // Sheet 14: 14_Catatan_VOID
    final s14Rows = <List<dynamic>>[];
    for (final t in periodTxs.where((x) => x.isCancelled)) {
      s14Rows.add([
        'Nota Penjualan',
        formatDateTimeId(t.date),
        t.id,
        '${t.customerName} (${t.items.length} item)',
        t.total,
        t.voidReason.isEmpty ? '-' : t.voidReason,
        asStr(t.rawData['voidedBy'], t.cashier),
      ]);
    }
    for (final e in periodExpenses.where((x) => x.isVoided && (includeCost || !x.isPrive))) {
      s14Rows.add([
        'Kas Keluar/Masuk',
        formatDateTimeId(e.date),
        e.id,
        '${e.category}: ${e.description}',
        e.amount,
        e.voidReason.isEmpty ? '-' : e.voidReason,
        asStr(e.rawData['voidedBy'], e.cashier),
      ]);
    }
    for (final p in periodPurchases.where((x) => x.isVoided)) {
      s14Rows.add([
        'Kulakan Supplier',
        formatDateTimeId(p.date),
        p.id,
        '${p.supplierName} — ${p.productName}',
        includeCost ? p.totalCost : 0,
        p.voidReason.isEmpty ? '-' : p.voidReason,
        asStr(p.rawData['voidedBy'], p.staffName),
      ]);
    }
    for (final w in periodWasteLogs.where((x) => x.isVoided)) {
      s14Rows.add([
        w.isKitchenProduction ? 'Produksi Dapur' : 'Buah Rusak/Waste',
        formatDateTimeId(w.date),
        w.id,
        '${w.productName} (${formatQtyUnit(w.qty, w.unit)})',
        includeCost ? w.lossCost : 0,
        w.voidReason.isEmpty ? '-' : w.voidReason,
        asStr(w.rawData['voidedBy'], w.staffName),
      ]);
    }
    for (final u in periodSupplyUsages.where((x) => x.isVoided)) {
      s14Rows.add([
        'Pemakaian Bahan',
        formatDateTimeId(u.date),
        u.id,
        '${u.itemName} (${formatQtyUnit(u.qty, u.unit)})',
        0,
        u.voidReason.isEmpty ? '-' : u.voidReason,
        asStr(u.rawData['voidedBy'], u.staffName),
      ]);
    }
    for (final s in periodShifts.where((x) => x.isVoided)) {
      s14Rows.add([
        'Tutup Shift',
        formatDateTimeId(s.closedAt),
        s.id,
        'Shift ${s.cashier} (Fisik ${s.actualCash})',
        s.actualCash,
        s.voidReason.isEmpty ? '-' : s.voidReason,
        s.voidedBy.isEmpty ? s.cashier : s.voidedBy,
      ]);
    }

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: '1_Ringkasan_Keuangan',
        headers: const ['Komponen', 'Nilai', 'Satuan'],
        rows: s1Rows,
        currencyColumns: const {1},
      ),
      PosExcelSheet(
        name: '2_Penjualan_Nota',
        headers: s2Headers,
        rows: s2Rows,
        currencyColumns: includeCost ? const {9, 10, 11, 12} : const {9, 10},
      ),
      PosExcelSheet(
        name: '3_Detail_Item_Terjual',
        headers: s3Headers,
        rows: s3Rows,
        currencyColumns: includeCost ? const {7, 8, 9, 10} : const {7, 8, 9},
      ),
      PosExcelSheet(
        name: '4_Produk_Terlaris',
        headers: s4Headers,
        rows: s4Rows,
        currencyColumns: includeCost ? const {5, 6, 7} : const {5},
      ),
      PosExcelSheet(
        name: '5_Kas_Keluar_Masuk',
        headers: const ['Waktu (WIB)', 'ID', 'Kategori', 'Keterangan', 'Kasir', 'Nominal (Rp)', 'Ref Kulakan'],
        rows: s5Rows,
        currencyColumns: const {5},
      ),
      PosExcelSheet(
        name: '6_Tutup_Shift',
        headers: const [
          'Waktu Buka',
          'Waktu Tutup',
          'ID Shift',
          'Kasir',
          'Modal Awal',
          'Tunai Jual',
          'Kas Masuk',
          'Kas Keluar',
          'Wajib Laci',
          'Fisik Laci',
          'Selisih',
          'Status',
          'QRIS',
          'Transfer',
          'Setor Office',
          'Omset Durian',
          'Catatan',
        ],
        rows: s6Rows,
        currencyColumns: const {4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15},
      ),
      PosExcelSheet(
        name: '7_Kulakan_Supplier',
        headers: s7Headers,
        rows: s7Rows,
        currencyColumns: includeCost ? const {6, 7, 8, 9} : const {},
      ),
      PosExcelSheet(
        name: '8_Buah_Keluar_Masuk',
        headers: const [
          'Nama Produk',
          'Kategori',
          'Satuan',
          'Masuk Kulakan',
          'Terjual Kasir',
          'Rusak/Susut',
          'Dapur/Bahan/CFD',
          'Net Periode',
          'Stok Saat Ini',
          'Status',
        ],
        rows: s8Rows,
      ),
      PosExcelSheet(
        name: '9_Dapur_Jus_Potong_Parsel',
        headers: const ['Waktu (WIB)', 'ID', 'Menu Hasil', 'Jumlah', 'Keterangan', 'Komposisi Bahan', 'Staf'],
        rows: s9Rows,
      ),
      PosExcelSheet(
        name: '10_Buah_Rusak_Susut',
        headers: s10Headers,
        rows: s10Rows,
        currencyColumns: includeCost ? const {4} : const {},
      ),
      PosExcelSheet(
        name: '11_Pemakaian_Bahan',
        headers: const ['Waktu (WIB)', 'ID', 'Nama Bahan', 'Jumlah', 'Keterangan', 'Staf'],
        rows: s11Rows,
      ),
      PosExcelSheet(
        name: '12_Stok_Aset_Saat_Ini',
        headers: s12Headers,
        rows: s12Rows,
        currencyColumns: includeCost ? const {7, 8, 9, 10} : const {7, 8},
      ),
      PosExcelSheet(
        name: '13_Database_Member',
        headers: const ['ID', 'Kode Member', 'Nama', 'No WA', 'Tipe', 'Tier', 'Poin', 'Kunjungan', 'Total Belanja'],
        rows: s13Rows,
        currencyColumns: const {8},
      ),
      PosExcelSheet(
        name: '14_Catatan_VOID',
        headers: const ['Jenis Data', 'Waktu (WIB)', 'ID', 'Ringkasan', 'Nominal (Rp)', 'Alasan VOID', 'Petugas'],
        rows: s14Rows,
        currencyColumns: const {4},
      ),
    ]);
  }

  /// Bangun laporan Khusus Nutri Durian (4 sheet `.xlsx`, isolasi proporsional nota campur!).
  static Uint8List buildDurianReportBytes({
    required String branchName,
    required PosReportPeriod period,
    required List<PosTransaction> periodTxs,
    required List<PosWasteLog> periodWaste,
    required List<PosDurianHold> periodHolds,
    required bool includeCost,
  }) {
    final recap = PosDurianRecap.compute(periodTxs);
    final durianWaste = periodWaste.where((w) => w.isTrueWaste && w.isDurian).toList();
    final wasteLoss = durianWaste.fold<int>(0, (s, w) => s + w.lossCost);

    final summaryRows = <List<dynamic>>[
      ['Cabang', branchName],
      ['Periode', period.label],
      ['Waktu Cetak (WIB)', formatDateTimeId(DateTime.now())],
      ['Total Transaksi Mengandung Durian', recap.txCount],
      ['Nota Campur (Durian + Buah Lain)', recap.mixedTxCount],
      ['Omset Bersih Durian (Proporsional)', recap.totalNet],
      if (includeCost) ['Total HPP Durian', recap.totalCost],
      if (includeCost) ['Laba Kotor Durian', recap.totalProfit],
      ['Estimasi Rugi Durian Rusak/Garansi', includeCost ? wasteLoss : 0],
      ['Porsi Pembayaran Tunai', recap.cash],
      ['Porsi Pembayaran QRIS', recap.qris],
      ['Porsi Pembayaran Transfer', recap.transfer],
      ['Porsi Piutang Belum Lunas', recap.piutang],
    ];

    final txHeaders = [
      'Waktu',
      'No Nota',
      'Pelanggan',
      'Tipe Nota',
      'Item Durian',
      'Metode Bayar',
      'Omset Durian',
      if (includeCost) 'HPP Durian',
      if (includeCost) 'Laba Kotor Durian',
    ];
    final txRows = <List<dynamic>>[];
    for (final tx in periodTxs) {
      if (tx.isCancelled) continue;
      final durItems = tx.items.where((i) => i.isDurian).toList();
      if (durItems.isEmpty) continue;
      final isMixed = durItems.length < tx.items.length;
      final grossAll = tx.items.fold<int>(0, (s, i) => s + i.subtotal);
      final grossDur = durItems.fold<int>(0, (s, i) => s + i.subtotal);
      final ratio = (!isMixed || grossAll <= 0) ? 1.0 : (grossDur / grossAll);
      final durNet = (tx.total * ratio).round();
      final durCost = durItems.fold<double>(0, (s, i) => s + i.totalLineCost).round();
      final durFee = (tx.platformFee * ratio).round();
      final durProfit = durNet - durCost - durFee;
      final labelItems = durItems.map((i) => '${i.name} (${formatQtyUnit(i.qty, i.unit)})').join('; ');
      txRows.add([
        formatDateTimeId(tx.date),
        tx.id,
        tx.customerName,
        isMixed ? 'Nota Campur' : 'Durian Murni',
        labelItems,
        tx.paymentMethod,
        durNet,
        if (includeCost) durCost,
        if (includeCost) durProfit,
      ]);
    }

    final wasteHeaders = [
      'Waktu',
      'Produk Durian',
      'Qty',
      if (includeCost) 'Estimasi Rugi',
      'Alasan',
      'Petugas',
    ];
    final wasteRows = durianWaste
        .map((w) => [
              formatDateTimeId(w.date),
              w.productName,
              formatQtyUnit(w.qty, w.unit),
              if (includeCost) w.lossCost,
              w.displayReason,
              w.staffName,
            ])
        .toList();

    final holdRows = periodHolds
        .map((h) => [
              formatDateTimeId(h.createdAt),
              h.isRetur ? 'Garansi / Retur' : 'Keep / Titip',
              h.customerName,
              h.customerPhone,
              h.itemLabel,
              h.totalPrice,
              h.paymentStatus,
              h.pickupEst,
              h.isActive ? 'Aktif' : 'Selesai',
              h.note,
            ])
        .toList();

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: 'Ringkasan_Durian',
        headers: const ['Keterangan', 'Nilai'],
        rows: summaryRows,
        currencyColumns: const {1},
      ),
      PosExcelSheet(
        name: 'Nota_Durian',
        headers: txHeaders,
        rows: txRows,
        currencyColumns: includeCost ? const {6, 7, 8} : const {6},
      ),
      PosExcelSheet(
        name: 'Susut_Rusak_Durian',
        headers: wasteHeaders,
        rows: wasteRows,
        currencyColumns: includeCost ? const {3} : const {},
      ),
      PosExcelSheet(
        name: 'Keep_Garansi_Durian',
        headers: const [
          'Waktu',
          'Tipe',
          'Pelanggan',
          'No WA',
          'Jenis Durian',
          'Nominal',
          'Status Bayar',
          'Est. Ambil',
          'Status',
          'Catatan',
        ],
        rows: holdRows,
        currencyColumns: const {5},
      ),
    ]);
  }

  /// Bangun laporan Buah Keluar-Masuk & Kartu Stok Server (`.xlsx`).
  static Uint8List buildStockFlowReportBytes({
    required String branchName,
    required PosReportPeriod period,
    required List<PosStockFlowRow> flowRows,
    required List<PosStockMovement> serverLogs,
  }) {
    final rekapRows = flowRows
        .map((r) => [
              r.name,
              r.category,
              r.unit,
              formatQtyUnit(r.inKulak, r.unit),
              formatQtyUnit(r.outSold, r.unit),
              formatQtyUnit(r.outWaste, r.unit),
              formatQtyUnit(r.outOther, r.unit),
              '${r.netPeriod >= 0 ? '+' : ''}${formatQtyUnit(r.netPeriod, r.unit)}',
              formatQtyUnit(r.currentStock, r.unit),
              r.isMinus ? 'MINUS' : (r.hasMove ? 'BERGERAK' : 'DIAM'),
            ])
        .toList();

    final logRows = serverLogs
        .map((m) => [
              formatDateTimeId(m.createdAt),
              m.productName,
              formatQtyUnit(m.stockBefore, m.unit),
              '${m.deltaQty >= 0 ? '+' : ''}${formatQtyUnit(m.deltaQty, m.unit)}',
              formatQtyUnit(m.stockAfter, m.unit),
              m.reason,
              m.refId,
              m.actor,
            ])
        .toList();

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: 'Rekap_Keluar_Masuk',
        headers: const [
          'Produk',
          'Kategori',
          'Satuan',
          'Masuk Kulakan',
          'Terjual Kasir',
          'Rusak/Waste',
          'Dapur/Bahan/CFD',
          'Net Periode',
          'Stok Saat Ini',
          'Status',
        ],
        rows: rekapRows,
      ),
      PosExcelSheet(
        name: 'Log_Mutasi_Server',
        headers: const [
          'Waktu (WIB)',
          'Produk',
          'Stok Awal',
          'Perubahan',
          'Stok Akhir',
          'Keterangan',
          'Ref ID',
          'Petugas',
        ],
        rows: logRows,
      ),
    ]);
  }

  /// Bangun laporan Keuangan Ringkas 3-Sheet (tetap tersedia untuk kompatibilitas backward & test).
  static Uint8List buildFinancialReportBytes({
    required String branchName,
    required PosReportPeriod period,
    required PosFinancialSummary summary,
    required List<PosTransaction> periodTxs,
    required List<PosExpense> periodExpenses,
    required bool includeCost,
  }) {
    return buildFull14SheetWorkbookBytes(
      branchName: branchName,
      period: period,
      summary: summary,
      valuation: const PosStockValuation(
        totalModalValue: 0,
        totalPotentialRevenue: 0,
        activeSkuCount: 0,
        positiveStockSkuCount: 0,
        minusSkuCount: 0,
      ),
      periodTxs: periodTxs,
      periodExpenses: periodExpenses,
      periodShifts: const [],
      periodPurchases: const [],
      stockFlowRows: const [],
      periodWasteLogs: const [],
      periodSupplyUsages: const [],
      products: const [],
      members: const [],
      includeCost: includeCost,
    );
  }

  /// Unduh langsung berkas `.xlsx` asli ke folder `Download/NutriFresh` di perangkat.
  static Future<NfDownloadedFile> downloadExcelBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final safeName = fileName.endsWith('.xlsx')
        ? fileName
        : '${fileName.replaceAll(RegExp(r'\.xls$'), '')}.xlsx';
    return nfDownloadDocumentBytes(
      bytes,
      fileName: safeName,
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      subFolder: 'NutriFresh',
    );
  }

  /// Simpan sementara & bagikan berkas `.xlsx` asli melalui Android Share Sheet.
  static Future<void> shareExcelBytes({
    required Uint8List bytes,
    required String fileName,
    required String shareText,
  }) async {
    final safeName = fileName.endsWith('.xlsx')
        ? fileName
        : '${fileName.replaceAll(RegExp(r'\.xls$'), '')}.xlsx';
    await nfShareDocumentBytes(
      bytes,
      fileName: safeName,
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      text: shareText,
    );
  }
}
