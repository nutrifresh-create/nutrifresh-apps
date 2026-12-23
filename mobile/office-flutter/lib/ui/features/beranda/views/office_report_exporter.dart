import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/services/nf_file_share.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../domain/models/office_models.dart';

/// Generator ZIP STORED (tanpa kompresi) murni Dart untuk berkas Excel OOXML `.xlsx` asli.
class _ZipEntry {
  _ZipEntry(this.name, this.data);
  final String name;
  final Uint8List data;
}

class _SimpleZipBuilder {
  final List<_ZipEntry> _entries = [];

  void addString(String path, String content) {
    _entries.add(_ZipEntry(path, Uint8List.fromList(utf8.encode(content))));
  }

  static final List<int> _crcTable = _buildCrcTable();
  static List<int> _buildCrcTable() {
    final t = List<int>.filled(256, 0);
    for (var i = 0; i < 256; i++) {
      var c = i;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      t[i] = c & 0xFFFFFFFF;
    }
    return t;
  }

  static int _crc32(Uint8List data) {
    var c = 0xFFFFFFFF;
    for (var i = 0; i < data.length; i++) {
      c = _crcTable[(c ^ data[i]) & 0xFF] ^ (c >>> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static void _u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  static void _u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);

  Uint8List build() {
    final out = BytesBuilder();
    final central = BytesBuilder();
    final offsets = <int>[];

    for (final e in _entries) {
      offsets.add(out.length);
      final nameBytes = Uint8List.fromList(utf8.encode(e.name));
      final crc = _crc32(e.data);
      final sz = e.data.length;

      _u32(out, 0x04034B50);
      _u16(out, 20);
      _u16(out, 0);
      _u16(out, 0);
      _u16(out, 0);
      _u16(out, 0);
      _u32(out, crc);
      _u32(out, sz);
      _u32(out, sz);
      _u16(out, nameBytes.length);
      _u16(out, 0);
      out.add(nameBytes);
      out.add(e.data);

      _u32(central, 0x02014B50);
      _u16(central, 20);
      _u16(central, 20);
      _u16(central, 0);
      _u16(central, 0);
      _u16(central, 0);
      _u16(central, 0);
      _u32(central, crc);
      _u32(central, sz);
      _u32(central, sz);
      _u16(central, nameBytes.length);
      _u16(central, 0);
      _u16(central, 0);
      _u16(central, 0);
      _u16(central, 0);
      _u32(central, 0);
      _u32(central, offsets.last);
      central.add(nameBytes);
    }

    final cdOffset = out.length;
    final cdBytes = central.toBytes();
    out.add(cdBytes);

    _u32(out, 0x06054B50);
    _u16(out, 0);
    _u16(out, 0);
    _u16(out, _entries.length);
    _u16(out, _entries.length);
    _u32(out, cdBytes.length);
    _u32(out, cdOffset);
    _u16(out, 0);
    return out.toBytes();
  }
}

class _XlsxSheet {
  const _XlsxSheet({
    required this.name,
    required this.title,
    required this.subtitle,
    required this.headers,
    required this.rows,
    this.headerStyleId = 13,
    this.currencyCols = const {},
    this.centerCols = const {},
    this.statusCols = const {},
    this.highlightRows = const {},
  });

  final String name;
  final String title;
  final String subtitle;
  final List<String> headers;
  final List<List<dynamic>> rows;
  final int headerStyleId; // 13=Teal, 14=Amber, 15=Blue, 16=Violet, 17=Slate
  final Set<int> currencyCols;
  final Set<int> centerCols;
  final Set<int> statusCols;
  final Set<int> highlightRows; // 0-based index di dalam `rows`
}

/// Mesin Ekspor Excel OOXML Profesional (`.xlsx`) murni Dart untuk NutriFresh Office:
/// - Styling eksekutif 1:1 Web: Banner Judul/Subtitle merged, warna header per sheet,
///   format Rupiah `#,##0` rata kanan, lebar kolom otomatis, border tipis, zebra row, & warna status.
/// - 1. Laporan Office Lengkap Multi-Sheet (Keuangan 5 Sheet + HR 3 Sheet sesuai RBAC ketat).
/// - 2. Laporan Khusus Nutri Durian (3 Sheet proporsional murni 17 kolom per-item + Susut Durian).
class OfficeReportExporter {
  OfficeReportExporter._();

  // Indeks cellXfs di styles.xml
  static const int _sNorm = 0;
  static const int _sCurr = 1;
  static const int _sCenter = 2;
  static const int _sZebra = 3;
  static const int _sZebraCurr = 4;
  static const int _sZebraCenter = 5;
  static const int _sTitle = 6;
  static const int _sSubtitle = 7;
  static const int _sHighlight = 8;
  static const int _sHighlightCurr = 9;
  static const int _sStatusOk = 10;
  static const int _sStatusErr = 11;
  static const int _sStatusWarn = 12;
  static const int _sHeadTeal = 13;
  static const int _sHeadAmber = 14;
  static const int _sHeadBlue = 15;
  static const int _sHeadViolet = 16;
  static const int _sHeadSlate = 17;

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _colName(int col) {
    var c = col;
    final buf = StringBuffer();
    while (c >= 0) {
      buf.writeCharCode(65 + (c % 26));
      c = (c ~/ 26) - 1;
    }
    return buf.toString().split('').reversed.join();
  }

  static String _safeSheetName(String raw, int idx) {
    final cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), '_').trim();
    final trimmed = cleaned.length > 31 ? cleaned.substring(0, 31) : cleaned;
    return trimmed.isEmpty ? 'Sheet$idx' : trimmed;
  }

  static int? _statusStyleFor(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('lunas') ||
        s.contains('dibayar') ||
        s.contains('disetujui') ||
        s.contains('sudah ditransfer') ||
        s == 'aktif') {
      return _sStatusOk;
    }
    if (s.contains('void') || s.contains('ditolak') || s.contains('non-aktif') || s.contains('belum lunas')) {
      return _sStatusErr;
    }
    if (s.contains('menunggu') || s.contains('diajukan') || s.contains('draft') || s.contains('campur')) {
      return _sStatusWarn;
    }
    return null;
  }

  static Uint8List _buildWorkbook(List<_XlsxSheet> sheets) {
    final zip = _SimpleZipBuilder();
    final ctOverrides = StringBuffer();
    final wbSheets = StringBuffer();
    final wbRels = StringBuffer();

    for (var i = 0; i < sheets.length; i++) {
      final n = i + 1;
      final sheet = sheets[i];
      final sName = _safeSheetName(sheet.name, n);
      ctOverrides.write(
        '<Override PartName="/xl/worksheets/sheet$n.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
      wbSheets.write('<sheet name="${_esc(sName)}" sheetId="$n" r:id="rId$n"/>');
      wbRels.write(
        '<Relationship Id="rId$n" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet$n.xml"/>',
      );

      final colCount = sheet.headers.isNotEmpty ? sheet.headers.length : 1;
      final widths = List<double>.generate(colCount, (c) => (sheet.headers[c].length + 4).toDouble());
      for (final r in sheet.rows) {
        for (var c = 0; c < colCount && c < r.length; c++) {
          final v = r[c];
          final len = v is num ? ('${v.round()}'.length + 5) : '${v ?? ''}'.length;
          final w = (len + 3).toDouble();
          if (w > widths[c]) widths[c] = w;
        }
      }

      final sb = StringBuffer()
        ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
        ..write('<cols>');
      for (var c = 0; c < colCount; c++) {
        final w = widths[c].clamp(10.0, 42.0).toStringAsFixed(1);
        sb.write('<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
      }
      sb.write('</cols><sheetData>');

      // Baris 1: Banner Judul
      sb.write('<row r="1" ht="26" customHeight="1">');
      for (var c = 0; c < colCount; c++) {
        final ref = '${_colName(c)}1';
        if (c == 0) {
          sb.write('<c r="$ref" t="inlineStr" s="$_sTitle"><is><t>${_esc(sheet.title)}</t></is></c>');
        } else {
          sb.write('<c r="$ref" s="$_sTitle"/>');
        }
      }
      sb.write('</row>');

      // Baris 2: Banner Subtitle (Periode, Cabang, Peran, Waktu Cetak)
      sb.write('<row r="2" ht="19" customHeight="1">');
      for (var c = 0; c < colCount; c++) {
        final ref = '${_colName(c)}2';
        if (c == 0) {
          sb.write('<c r="$ref" t="inlineStr" s="$_sSubtitle"><is><t>${_esc(sheet.subtitle)}</t></is></c>');
        } else {
          sb.write('<c r="$ref" s="$_sSubtitle"/>');
        }
      }
      sb.write('</row>');

      // Baris 3: Spacer
      sb.write('<row r="3" ht="8" customHeight="1"/>');

      // Baris 4: Header Kolom
      sb.write('<row r="4" ht="24" customHeight="1">');
      for (var c = 0; c < colCount; c++) {
        final ref = '${_colName(c)}4';
        sb.write('<c r="$ref" t="inlineStr" s="${sheet.headerStyleId}"><is><t>${_esc(sheet.headers[c])}</t></is></c>');
      }
      sb.write('</row>');

      // Baris 5+: Data
      for (var r = 0; r < sheet.rows.length; r++) {
        final rn = r + 5;
        final cells = sheet.rows[r];
        final isHighlight = sheet.highlightRows.contains(r);
        final isZebra = r.isOdd;
        sb.write('<row r="$rn" ht="${isHighlight ? 22 : 19}" customHeight="1">');
        for (var c = 0; c < colCount; c++) {
          final ref = '${_colName(c)}$rn';
          final val = c < cells.length ? cells[c] : '';
          final isCurr = sheet.currencyCols.contains(c) && val is num;
          final isCenter = sheet.centerCols.contains(c);
          int style;
          if (isHighlight) {
            style = isCurr ? _sHighlightCurr : _sHighlight;
          } else if (sheet.statusCols.contains(c) && val is String && val.isNotEmpty) {
            style = _statusStyleFor(val) ?? (isZebra ? _sZebraCenter : _sCenter);
          } else if (isCurr) {
            style = isZebra ? _sZebraCurr : _sCurr;
          } else if (isCenter) {
            style = isZebra ? _sZebraCenter : _sCenter;
          } else {
            style = isZebra ? _sZebra : _sNorm;
          }

          if (val is num) {
            sb.write('<c r="$ref" s="$style"><v>$val</v></c>');
          } else {
            sb.write('<c r="$ref" t="inlineStr" s="$style"><is><t>${_esc('${val ?? ''}')}</t></is></c>');
          }
        }
        sb.write('</row>');
      }

      final lastCol = _colName(colCount - 1);
      sb.write('</sheetData>');
      if (colCount > 1) {
        sb.write('<mergeCells count="2">'
            '<mergeCell ref="A1:${lastCol}1"/>'
            '<mergeCell ref="A2:${lastCol}2"/>'
            '</mergeCells>');
      }
      sb.write('</worksheet>');
      zip.addString('xl/worksheets/sheet$n.xml', sb.toString());
    }

    zip.addString(
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '$ctOverrides</Types>',
    );
    zip.addString(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>',
    );
    zip.addString(
      'xl/workbook.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets>$wbSheets</sheets></workbook>',
    );
    zip.addString(
      'xl/_rels/workbook.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$wbRels'
      '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>',
    );
    zip.addString(
      'xl/styles.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="1">'
      '<numFmt numFmtId="164" formatCode="#,##0;-#,##0;&quot;-&quot;"/>'
      '</numFmts>'
      '<fonts count="8">'
      '<font><sz val="10"/><color rgb="FF0F172A"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><b/><sz val="13"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '<font><i/><sz val="9.5"/><color rgb="FF475569"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10.5"/><color rgb="FF0F766E"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FF15803D"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FFDC2626"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FFB45309"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="14">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>' // 2 zebra
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F172A"/></patternFill></fill>' // 3 title
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F5F9"/></patternFill></fill>' // 4 subtitle
      '<fill><patternFill patternType="solid"><fgColor rgb="FFECFDF5"/></patternFill></fill>' // 5 highlight
      '<fill><patternFill patternType="solid"><fgColor rgb="FFDCFCE7"/></patternFill></fill>' // 6 ok
      '<fill><patternFill patternType="solid"><fgColor rgb="FFFEE2E2"/></patternFill></fill>' // 7 err
      '<fill><patternFill patternType="solid"><fgColor rgb="FFFEF3C7"/></patternFill></fill>' // 8 warn
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/></patternFill></fill>' // 9 head teal
      '<fill><patternFill patternType="solid"><fgColor rgb="FFB45309"/></patternFill></fill>' // 10 head amber
      '<fill><patternFill patternType="solid"><fgColor rgb="FF1D4ED8"/></patternFill></fill>' // 11 head blue
      '<fill><patternFill patternType="solid"><fgColor rgb="FF6D28D9"/></patternFill></fill>' // 12 head violet
      '<fill><patternFill patternType="solid"><fgColor rgb="FF334155"/></patternFill></fill>' // 13 head slate
      '</fills>'
      '<borders count="2">'
      '<border/>'
      '<border>'
      '<left style="thin"><color rgb="FFE2E8F0"/></left>'
      '<right style="thin"><color rgb="FFE2E8F0"/></right>'
      '<top style="thin"><color rgb="FFE2E8F0"/></top>'
      '<bottom style="thin"><color rgb="FFE2E8F0"/></bottom>'
      '</border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="18">'
      // 0 norm
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>'
      // 1 curr
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      // 2 center
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 3 zebra
      '<xf numFmtId="0" fontId="0" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>'
      // 4 zebra curr
      '<xf numFmtId="164" fontId="0" fillId="2" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      // 5 zebra center
      '<xf numFmtId="0" fontId="0" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 6 title
      '<xf numFmtId="0" fontId="2" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      // 7 subtitle
      '<xf numFmtId="0" fontId="3" fillId="4" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>'
      // 8 highlight text
      '<xf numFmtId="0" fontId="4" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>'
      // 9 highlight curr
      '<xf numFmtId="164" fontId="4" fillId="5" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf>'
      // 10 status ok
      '<xf numFmtId="0" fontId="5" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 11 status err
      '<xf numFmtId="0" fontId="6" fillId="7" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 12 status warn
      '<xf numFmtId="0" fontId="7" fillId="8" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 13 head teal
      '<xf numFmtId="0" fontId="1" fillId="9" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 14 head amber
      '<xf numFmtId="0" fontId="1" fillId="10" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 15 head blue
      '<xf numFmtId="0" fontId="1" fillId="11" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 16 head violet
      '<xf numFmtId="0" fontId="1" fillId="12" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      // 17 head slate
      '<xf numFmtId="0" fontId="1" fillId="13" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>'
      '</cellXfs>'
      '</styleSheet>',
    );

    return zip.build();
  }

  static List<List<dynamic>> _buildDurianItemRows(OfficeDurianRecap dur) {
    return [
      for (var i = 0; i < dur.itemRows.length; i++)
        () {
          final it = dur.itemRows[i];
          return [
            i + 1,
            it.txId,
            formatDateTimeStrId(it.dateStr),
            it.branchId,
            it.cashier,
            it.customerName,
            it.buyerMode,
            it.paymentMethod,
            it.isMixed ? 'Campur' : 'Murni',
            it.itemName,
            formatQtyUnit(it.qty, it.unit),
            it.unitPrice,
            it.isCustomPrice ? 'Harga Kasir/Nego' : 'Standar',
            it.itemDiscount,
            it.itemNetOmset,
            it.itemCost,
            it.itemProfit,
            it.origTxTotal,
          ];
        }(),
    ];
  }

  static const List<String> _durianItemHeaders = [
    'No',
    'No Nota',
    'Waktu (WIB)',
    'Cabang',
    'Kasir',
    'Pelanggan',
    'Mode Pembeli',
    'Metode Bayar',
    'Tipe Nota',
    'Nama Item Durian',
    'Qty / Berat',
    'Harga Satuan (Rp)',
    'Tipe Harga',
    'Diskon Item (Rp)',
    'Omset Murni (Rp)',
    'HPP (Rp)',
    'Est. Laba (Rp)',
    'Total Nota Asli (Rp)',
  ];

  /// Bangun Workbook Lengkap NutriFresh Office (5 Sheet Keuangan + 3 Sheet HR sesuai RBAC ketat).
  static Uint8List buildOfficeCompleteWorkbookBytes({
    required String ym,
    required String branchLabel,
    String roleLabel = 'OWNER',
    required OfficeMonthlyFinancials fin,
    required List<OfficeCashbookEntry> cashbook,
    required List<OfficeDebt> debts,
    required List<OfficeAsset> assets,
    required List<OfficeHrRequest> hrRequests,
    List<OfficePayrollCalc> payrollCalcs = const [],
    List<OfficePayrollEntry> payroll = const [],
    required List<OfficeEmployee> employees,
    required bool includeFinance,
    required bool includeHr,
    bool includePayroll = false,
  }) {
    final sheets = <_XlsxSheet>[];
    final periodLbl = formatYearMonthId(ym);
    final printedAt = formatDateTimeId(DateTime.now());
    final sub = 'Periode: $periodLbl  |  Cabang: $branchLabel  |  Peran: ${roleLabel.toUpperCase()}  |  Dicetak: $printedAt';

    if (includeFinance) {
      // Sheet 1: Laba Rugi & Neraca Mini
      sheets.add(_XlsxSheet(
        name: '1_Laba_Rugi_Gabungan',
        title: 'LAPORAN LABA RUGI & NERACA MINI — NUTRIFRESH OFFICE',
        subtitle: sub,
        headerStyleId: _sHeadTeal,
        headers: const ['Komponen Laporan', 'Nilai (Rp)', 'Keterangan'],
        currencyCols: const {1},
        highlightRows: const {0, 6, 10, 19},
        rows: [
          ['Omset Kotor POS', fin.posOmset, '${fin.txCount} nota aktif'],
          ['  • Tunai', fin.posOmsetTunai, 'Termasuk split tunai & piutang lunas tunai'],
          ['  • QRIS', fin.posOmsetQris, 'Termasuk split QRIS'],
          ['  • Transfer / EDC / Debit', fin.posOmsetTransfer, 'Termasuk split transfer & piutang lunas bank'],
          ['HPP / Modal Buah Terjual', -fin.posHpp, 'Harga pokok penjualan'],
          ['Kerugian Buah Susut / Rusak', -fin.posWasteLoss, 'Rasio ${fin.wasteRatioPct.toStringAsFixed(2)}% dari omset'],
          ['LABA KOTOR SETELAH SUSUT', fin.grossProfitAfterWaste, 'Omset - HPP - Susut'],
          ['Biaya Operasional Laci POS + Fee', -fin.posOpsTotal, 'Diluar Prive & Kulakan Cash'],
          ['Beban Operasional Kantor', -fin.monthOfficeOpExp, 'Diluar Capex Aset & Prive'],
          ['Penyusutan Aset Bulanan', -fin.monthDepTotal, 'Garis lurus otomatis'],
          ['LABA BERSIH USAHA', fin.netProfit, 'Margin bersih ${fin.netMarginPct.toStringAsFixed(1)}%'],
          ['', '', ''],
          ['--- POSISI NERACA MINI (REAL-TIME) ---', '', ''],
          ['Kas Utama Perusahaan', fin.mainCash, 'Saldo kas operasional'],
          ['Kas Cadangan / Dana Darurat', fin.reserveCash, 'Saldo simpanan cadangan'],
          ['Total Modal Stok Aktif', fin.stockCostVal, 'Potensi omset ${formatRupiah(fin.stockRevVal)}'],
          ['Nilai Buku Aset Perusahaan', fin.totalBookVal, 'Harga beli - akumulasi susut'],
          ['Total Piutang (Mitra & Karyawan)', fin.unpaidRec, 'Belum lunas'],
          ['Total Hutang Supplier', -fin.unpaidPay, 'Belum lunas'],
          ['KEKAYAAN BERSIH USAHA', fin.netWorth, 'Total Harta - Total Hutang'],
        ],
      ));

      // Sheet 2: Nutri Durian Khusus (Per-Item 18 kolom 1:1 Web!)
      final dur = fin.durianRecap;
      final durRows = _buildDurianItemRows(dur);
      sheets.add(_XlsxSheet(
        name: '2_Nutri_Durian_Khusus',
        title: 'RINCIAN PENJUALAN NUTRI DURIAN MURNI (PROPORSIONAL)',
        subtitle: '$sub  |  Omset: ${formatRupiah(dur.totalOmset)}  |  Susut Durian: ${formatRupiah(dur.wasteLoss)}  |  Laba Bersih: ${formatRupiah(dur.profitAfterWaste)}',
        headerStyleId: _sHeadAmber,
        headers: _durianItemHeaders,
        currencyCols: const {11, 13, 14, 15, 16, 17},
        centerCols: const {0, 3, 6, 7, 8, 12},
        statusCols: const {8},
        rows: durRows.isEmpty
            ? [
                [1, '-', '-', branchLabel, '-', 'Belum ada transaksi Durian pada periode ini', '-', '-', 'Murni', '-', '-', 0, '-', 0, 0, 0, 0, 0],
              ]
            : durRows,
      ));

      // Sheet 3: Kas Perusahaan (Bersih bulan aktif non-VOID)
      final totalIn = cashbook.where((c) => !c.isVoided && c.isInflowToMainCash).fold<int>(0, (s, c) => s + c.amount);
      final totalOut = cashbook.where((c) => !c.isVoided && !c.isInflowToMainCash).fold<int>(0, (s, c) => s + c.amount);
      sheets.add(_XlsxSheet(
        name: '3_Kas_Perusahaan',
        title: 'BUKU KAS PERUSAHAAN (NON-VOID PERIODE AKTIF)',
        subtitle: '$sub  |  Kas Masuk: ${formatRupiah(totalIn)}  |  Kas Keluar: ${formatRupiah(totalOut)}',
        headerStyleId: _sHeadBlue,
        headers: const ['ID', 'Tanggal', 'Cabang', 'Jenis', 'Grup', 'Kategori', 'Keterangan', 'Nominal (Rp)', 'Status', 'Oleh'],
        currencyCols: const {7},
        centerCols: const {1, 2, 3, 4, 8},
        statusCols: const {8},
        rows: [
          for (final c in cashbook)
            [
              c.id,
              c.date,
              c.branchId,
              c.kind,
              c.entryGroup,
              c.category,
              c.note,
              c.amount,
              c.isVoided ? 'VOID (${c.voidReason})' : 'Aktif',
              c.updatedBy,
            ],
        ],
      ));

      // Sheet 4: Hutang & Piutang
      sheets.add(_XlsxSheet(
        name: '4_Hutang_Piutang',
        title: 'BUKU HUTANG SUPPLIER & PIUTANG MITRA',
        subtitle: sub,
        headerStyleId: _sHeadBlue,
        headers: const ['ID', 'Cabang', 'Jenis', 'Pihak / Supplier', 'Jatuh Tempo', 'Nominal (Rp)', 'Status', 'Sumber', 'Catatan'],
        currencyCols: const {5},
        centerCols: const {1, 2, 4, 6, 7},
        statusCols: const {6},
        rows: [
          for (final d in debts)
            [
              d.id,
              d.branchId,
              d.debtType,
              d.party,
              d.dueDate,
              d.amount,
              d.status,
              d.isFromPosPurchase ? 'POS' : 'Office',
              d.note,
            ],
        ],
      ));

      // Sheet 5: Aset & Penyusutan
      final activeAssets = assets.where((e) => !e.isVoided).toList();
      sheets.add(_XlsxSheet(
        name: '5_Aset_Penyusutan',
        title: 'DAFTAR ASET TETAP & PENYUSUTAN GARIS LURUS',
        subtitle: sub,
        headerStyleId: _sHeadViolet,
        headers: const [
          'ID',
          'Cabang',
          'Nama Aset',
          'Tgl Beli',
          'Masa (Bln)',
          'Harga Beli (Rp)',
          'Nilai Sisa (Rp)',
          'Susut Bln Ini (Rp)',
          'Akum. Susut (Rp)',
          'Nilai Buku (Rp)',
        ],
        currencyCols: const {5, 6, 7, 8, 9},
        centerCols: const {1, 3, 4},
        rows: [
          for (final a in activeAssets)
            () {
              final dep = a.calcDepreciationForMonth(ym);
              return [
                a.id,
                a.branchId,
                a.name,
                a.purchaseDate,
                a.lifeMonths,
                a.cost,
                a.salvage,
                dep.monthly,
                dep.accumulated,
                dep.bookValue,
              ];
            }(),
        ],
      ));
    }

    if (includeHr) {
      // Sheet 6: HRD Cuti/Lembur/Kasbon (dengan Durasi / Nilai!)
      sheets.add(_XlsxSheet(
        name: '6_HRD_Cuti_Lembur',
        title: 'REKAP PENGAJUAN HR (CUTI, IZIN, SAKIT, LEMBUR, KASBON)',
        subtitle: sub,
        headerStyleId: _sHeadSlate,
        headers: const [
          'ID',
          'Tanggal',
          'Karyawan',
          'Jenis',
          'Durasi / Nilai',
          'Status',
          'Jam Lembur',
          'Nominal Kasbon (Rp)',
          'Status Cair',
          'Catatan',
        ],
        currencyCols: const {7},
        centerCols: const {1, 3, 4, 5, 6, 8},
        statusCols: const {5, 8},
        rows: [
          for (final r in hrRequests)
            [
              r.id,
              r.reqDate,
              r.empName,
              r.reqType,
              r.durationLabel,
              r.status,
              r.hours,
              r.cashAmount,
              r.disbursementStatus.isEmpty ? '-' : r.disbursementStatus,
              r.note,
            ],
        ],
      ));
    }

    if (includeHr || includePayroll) {
      // Sheet 7: Payroll Bulanan (12 kolom lengkap + semua karyawan Draft!)
      final payRows = <List<dynamic>>[];
      if (payrollCalcs.isNotEmpty) {
        for (var i = 0; i < payrollCalcs.length; i++) {
          final p = payrollCalcs[i];
          payRows.add([
            i + 1,
            p.employee.name,
            p.hadir,
            p.telat,
            p.lemburJam,
            p.baseSalary,
            p.allowance,
            p.overtimeBonus,
            p.lateCut,
            p.kasbonRp,
            p.netPay,
            p.paymentStatus,
            p.paidBy.isEmpty ? '-' : p.paidBy,
            p.transferRef.isEmpty ? '-' : p.transferRef,
          ]);
        }
      } else {
        final rawMonth = payroll.where((e) => e.ym == ym).toList();
        for (var i = 0; i < rawMonth.length; i++) {
          final p = rawMonth[i];
          payRows.add([
            i + 1,
            p.empName,
            0,
            0,
            0,
            p.baseSalary,
            p.allowance,
            0,
            0,
            p.kasbonDeducted,
            p.netPay,
            p.paymentStatus,
            p.paidBy.isEmpty ? '-' : p.paidBy,
            p.transferRef.isEmpty ? '-' : p.transferRef,
          ]);
        }
      }
      final totalNetPay = payRows.fold<int>(0, (s, r) => s + asInt(r[10]));
      final highlightIdx = <int>{};
      if (payRows.isNotEmpty) {
        highlightIdx.add(payRows.length);
        payRows.add([
          '',
          'TOTAL PAYROLL PERIODE $periodLbl',
          '',
          '',
          '',
          payRows.fold<int>(0, (s, r) => s + asInt(r[5])),
          payRows.fold<int>(0, (s, r) => s + asInt(r[6])),
          payRows.fold<int>(0, (s, r) => s + asInt(r[7])),
          payRows.fold<int>(0, (s, r) => s + asInt(r[8])),
          payRows.fold<int>(0, (s, r) => s + asInt(r[9])),
          totalNetPay,
          '',
          '',
          '',
        ]);
      }
      sheets.add(_XlsxSheet(
        name: '7_Payroll_Bulanan',
        title: 'REKAP PAYROLL & GAJI KARYAWAN — $periodLbl',
        subtitle: sub,
        headerStyleId: _sHeadViolet,
        headers: const [
          'No',
          'Karyawan',
          'Hadir (Hari)',
          'Telat (Kali)',
          'Lembur (Jam)',
          'Gaji Pokok (Rp)',
          'Tunjangan (Rp)',
          'Bonus Lembur (Rp)',
          'Pot. Telat (Rp)',
          'Pot. Kasbon (Rp)',
          'Gaji Bersih (Rp)',
          'Status Bayar',
          'Dibayar Oleh',
          'Ref Transfer',
        ],
        currencyCols: const {5, 6, 7, 8, 9, 10},
        centerCols: const {0, 2, 3, 4, 11},
        statusCols: const {11},
        highlightRows: highlightIdx,
        rows: payRows,
      ));
    }

    if (includeHr) {
      // Sheet 8: Master Karyawan (lengkap dengan Domisili & Kontak Darurat!)
      sheets.add(_XlsxSheet(
        name: '8_Master_Karyawan',
        title: 'DATA MASTER KARYAWAN NUTRIFRESH',
        subtitle: sub,
        headerStyleId: _sHeadSlate,
        headers: const [
          'ID',
          'Nama',
          'Email',
          'No HP',
          'Jabatan',
          'Cabang',
          'Tipe',
          'Status',
          'Tgl Masuk',
          'Domisili',
          'Kontak Darurat',
        ],
        centerCols: const {6, 7, 8},
        statusCols: const {7},
        rows: [
          for (final e in employees)
            [
              e.id,
              e.name,
              e.email,
              e.phone,
              e.role,
              e.branch,
              e.employmentType,
              e.status,
              e.joinDate,
              e.address,
              e.emergencyContact,
            ],
        ],
      ));
    }

    if (sheets.isEmpty) {
      sheets.add(_XlsxSheet(
        name: 'Ringkasan',
        title: 'NUTRIFRESH OFFICE',
        subtitle: sub,
        headers: const ['Info'],
        rows: const [
          ['Tidak ada data yang diizinkan untuk peran ini.'],
        ],
      ));
    }

    return _buildWorkbook(sheets);
  }

  /// Bangun Workbook Khusus Nutri Durian (3 Sheet OOXML Profesional + Susut Durian + 18 Kolom Per-Item).
  static Uint8List buildDurianWorkbookBytes({
    required String ym,
    required String branchLabel,
    String roleLabel = 'OWNER',
    required OfficeDurianRecap recap,
  }) {
    final periodLbl = formatYearMonthId(ym);
    final sub = 'Periode: $periodLbl  |  Cabang: $branchLabel  |  Peran: ${roleLabel.toUpperCase()}  |  Dicetak: ${formatDateTimeId(DateTime.now())}';
    final durItemRows = _buildDurianItemRows(recap);

    final sheets = <_XlsxSheet>[
      _XlsxSheet(
        name: '1_Ringkasan_Durian',
        title: 'RINGKASAN EKSEKUTIF NUTRI DURIAN',
        subtitle: sub,
        headerStyleId: _sHeadAmber,
        headers: const ['Metrik Nutri Durian', 'Nilai', 'Catatan'],
        currencyCols: const {1},
        highlightRows: const {2, 5, 7},
        rows: [
          ['Total Nota Durian', recap.txCount, 'Seluruh transaksi yang memuat item Durian'],
          ['Nota Campur (Dipisah Proporsional)', recap.mixedTxCount, 'Omset & fee dibagi sesuai proporsi subtotal'],
          ['OMSET DURIAN MURNI (Rp)', recap.totalOmset, 'Bersih setelah diskon & pembagian proporsional'],
          ['HPP / Modal Durian Terjual (Rp)', -recap.totalCost, 'Harga pokok durian terjual'],
          ['Potongan Fee Aplikasi Proporsional (Rp)', -recap.totalFee, 'Bagian fee aplikasi dari nota durian'],
          ['ESTIMASI LABA KOTOR DURIAN (Rp)', recap.totalProfit, 'Omset - HPP - Fee'],
          ['Susut / Garansi Rusak Durian (HPP)', -recap.wasteLoss, 'Kerugian durian busuk/rusak bulan ini'],
          ['ESTIMASI LABA BERSIH SETELAH SUSUT (Rp)', recap.profitAfterWaste, 'Laba Durian - Susut Durian'],
          ['Tunai (Rp)', recap.cashOmset, 'Termasuk split & piutang lunas tunai'],
          ['QRIS (Rp)', recap.qrisOmset, 'Termasuk split & piutang lunas QRIS'],
          ['Transfer / EDC / Debit (Rp)', recap.transferOmset, 'Termasuk split & piutang lunas bank'],
          ['Piutang Belum Lunas (Rp)', recap.piutangOmset, 'Tagihan durian tempo berjalan'],
          ['Total Berat Timbangan (Kg)', double.parse((recap.totalGrams / 1000.0).toStringAsFixed(2)), 'Akumulasi item satuan Gram'],
          ['Total Volume Butir / Pack', recap.totalPieces, 'Akumulasi item satuan Pcs / Butir / Pack'],
        ],
      ),
      _XlsxSheet(
        name: '2_Penjualan_Durian_Murni',
        title: 'RINCIAN PER-ITEM PENJUALAN NUTRI DURIAN',
        subtitle: sub,
        headerStyleId: _sHeadAmber,
        headers: _durianItemHeaders,
        currencyCols: const {11, 13, 14, 15, 16, 17},
        centerCols: const {0, 3, 6, 7, 8, 12},
        statusCols: const {8},
        rows: durItemRows.isEmpty
            ? [
                [1, '-', '-', branchLabel, '-', 'Belum ada penjualan Durian pada periode ini', '-', '-', 'Murni', '-', '-', 0, '-', 0, 0, 0, 0, 0],
              ]
            : durItemRows,
      ),
      _XlsxSheet(
        name: '3_Rekap_Per_Produk',
        title: 'REKAP PENJUALAN PER VARIAN DURIAN',
        subtitle: sub,
        headerStyleId: _sHeadTeal,
        headers: const ['Varian Durian', 'Satuan', 'Total Qty', 'Omset Murni (Rp)', 'HPP (Rp)', 'Fee Proporsional (Rp)', 'Est. Laba (Rp)'],
        currencyCols: const {3, 4, 5, 6},
        centerCols: const {1, 2},
        rows: [
          for (final it in recap.topItems)
            [it.name, it.unit, formatQtyUnit(it.qty, it.unit), it.omset, it.cost, it.fee, it.profit],
        ],
      ),
    ];
    return _buildWorkbook(sheets);
  }

  static Future<NfDownloadedFile> downloadExcelBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final safeName = fileName.endsWith('.xlsx') ? fileName : '$fileName.xlsx';
    return nfDownloadDocumentBytes(
      bytes,
      fileName: safeName,
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      subFolder: 'NutriFresh',
    );
  }
}
