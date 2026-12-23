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
  const _XlsxSheet(this.name, this.rows);
  final String name;
  final List<List<dynamic>> rows;
}

/// Mesin Ekspor Excel OOXML Asli (`.xlsx`) untuk NutriFresh Office:
/// 1. Laporan Office Lengkap Multi-Sheet (Keuangan 5 Sheet + HR 3 Sheet sesuai RBAC)
/// 2. Laporan Khusus Nutri Durian (3 Sheet proporsional murni)
/// Langsung diunduh ke folder `Download/NutriFresh/`.
class OfficeReportExporter {
  OfficeReportExporter._();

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

  static Uint8List _buildWorkbook(List<_XlsxSheet> sheets) {
    final zip = _SimpleZipBuilder();
    final ctOverrides = StringBuffer();
    final wbSheets = StringBuffer();
    final wbRels = StringBuffer();

    for (var i = 0; i < sheets.length; i++) {
      final n = i + 1;
      final sName = _safeSheetName(sheets[i].name, n);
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

      final sb = StringBuffer()
        ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
        ..write('<sheetData>');
      final rows = sheets[i].rows;
      for (var r = 0; r < rows.length; r++) {
        final rn = r + 1;
        sb.write('<row r="$rn">');
        final cells = rows[r];
        for (var c = 0; c < cells.length; c++) {
          final ref = '${_colName(c)}$rn';
          final val = cells[c];
          final style = r == 0 ? ' s="1"' : '';
          if (val is num) {
            sb.write('<c r="$ref"$style><v>$val</v></c>');
          } else {
            sb.write('<c r="$ref" t="inlineStr"$style><is><t>${_esc('${val ?? ''}')}</t></is></c>');
          }
        }
        sb.write('</row>');
      }
      sb.write('</sheetData></worksheet>');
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
      '<fonts count="2">'
      '<font><sz val="10"/><name val="Calibri"/></font>'
      '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="3">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF0F766E"/></patternFill></fill>'
      '</fills>'
      '<borders count="1"><border/></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
      '</cellXfs>'
      '</styleSheet>',
    );

    return zip.build();
  }

  /// Bangun Workbook Lengkap NutriFresh Office (5 Sheet Keuangan + 3 Sheet HR sesuai RBAC).
  static Uint8List buildOfficeCompleteWorkbookBytes({
    required String ym,
    required String branchLabel,
    required OfficeMonthlyFinancials fin,
    required List<OfficeCashbookEntry> cashbook,
    required List<OfficeDebt> debts,
    required List<OfficeAsset> assets,
    required List<OfficeHrRequest> hrRequests,
    required List<OfficePayrollEntry> payroll,
    required List<OfficeEmployee> employees,
    required bool includeFinance,
    required bool includeHr,
  }) {
    final sheets = <_XlsxSheet>[];

    if (includeFinance) {
      // Sheet 1: Laba Rugi & Neraca Mini
      sheets.add(_XlsxSheet('1_Laba_Rugi_Gabungan', [
        ['Komponen Laporan ($branchLabel — ${formatYearMonthId(ym)})', 'Nilai (Rp)', 'Keterangan'],
        ['Omset Kotor POS', fin.posOmset, '${fin.txCount} nota aktif'],
        ['  - Tunai', fin.posOmsetTunai, 'Termasuk split tunai & piutang lunas tunai'],
        ['  - QRIS', fin.posOmsetQris, 'Termasuk split QRIS'],
        ['  - Transfer / EDC', fin.posOmsetTransfer, 'Termasuk split transfer'],
        ['HPP / Modal Buah Terjual', -fin.posHpp, 'Harga pokok penjualan'],
        ['Kerugian Buah Susut / Rusak', -fin.posWasteLoss, 'Rasio ${fin.wasteRatioPct.toStringAsFixed(2)}%'],
        ['Laba Kotor Setelah Susut', fin.grossProfitAfterWaste, 'Omset - HPP - Susut'],
        ['Biaya Operasional Laci POS + Fee', -fin.posOpsTotal, 'Diluar Prive & Kulakan Cash'],
        ['Beban Operasional Kantor', -fin.monthOfficeOpExp, 'Diluar Capex Aset & Prive'],
        ['Penyusutan Aset Bulanan', -fin.monthDepTotal, 'Garis lurus otomatis'],
        ['LABA BERSIH USAHA', fin.netProfit, 'Margin ${fin.netMarginPct.toStringAsFixed(1)}%'],
        ['', '', ''],
        ['--- POSISI NERACA MINI ---', '', ''],
        ['Kas Utama Perusahaan', fin.mainCash, 'Saldo kas operasional'],
        ['Kas Cadangan / Dana Darurat', fin.reserveCash, 'Saldo simpanan cadangan'],
        ['Total Modal Stok Aktif', fin.stockCostVal, 'Potensi omset ${formatRupiah(fin.stockRevVal)}'],
        ['Nilai Buku Aset Perusahaan', fin.totalBookVal, 'Harga beli - akumulasi susut'],
        ['Total Piutang (Mitra & Karyawan)', fin.unpaidRec, 'Belum lunas'],
        ['Total Hutang Supplier', -fin.unpaidPay, 'Belum lunas'],
        ['KEKAYAAN BERSIH USAHA', fin.netWorth, 'Total Harta - Hutang'],
      ]));

      // Sheet 2: Nutri Durian Khusus
      final dur = fin.durianRecap;
      sheets.add(_XlsxSheet('2_Nutri_Durian_Khusus', [
        ['Metrik Nutri Durian (${formatYearMonthId(ym)})', 'Nilai', 'Catatan'],
        ['Total Nota Durian', dur.txCount, '${dur.mixedTxCount} nota campur dipisah proporsional'],
        ['Omset Durian Murni (Rp)', dur.totalOmset, ''],
        ['HPP Durian (Rp)', dur.totalCost, ''],
        ['Estimasi Laba Durian (Rp)', dur.totalProfit, ''],
        ['Tunai (Rp)', dur.cashOmset, ''],
        ['QRIS (Rp)', dur.qrisOmset, ''],
        ['Transfer (Rp)', dur.transferOmset, ''],
        ['Piutang (Rp)', dur.piutangOmset, ''],
        ['Volume Timbangan (Kg)', double.parse((dur.totalGrams / 1000.0).toStringAsFixed(2)), ''],
        ['Volume Butir / Pack', dur.totalPieces, ''],
      ]));

      // Sheet 3: Kas Perusahaan
      sheets.add(_XlsxSheet('3_Kas_Perusahaan', [
        ['ID', 'Tanggal', 'Cabang', 'Jenis', 'Grup', 'Kategori', 'Keterangan', 'Nominal (Rp)', 'Status', 'Oleh'],
        for (final c in cashbook)
          [c.id, c.date, c.branchId, c.kind, c.entryGroup, c.category, c.note, c.amount, c.isVoided ? 'VOID (${c.voidReason})' : 'Aktif', c.updatedBy],
      ]));

      // Sheet 4: Hutang & Piutang
      sheets.add(_XlsxSheet('4_Hutang_Piutang', [
        ['ID', 'Cabang', 'Jenis', 'Pihak / Supplier', 'Jatuh Tempo', 'Nominal (Rp)', 'Status', 'Sumber', 'Catatan'],
        for (final d in debts)
          [d.id, d.branchId, d.debtType, d.party, d.dueDate, d.amount, d.status, d.isFromPosPurchase ? 'POS' : 'Office', d.note],
      ]));

      // Sheet 5: Aset & Penyusutan
      sheets.add(_XlsxSheet('5_Aset_Penyusutan', [
        ['ID', 'Cabang', 'Nama Aset', 'Tgl Beli', 'Masa (Bln)', 'Harga Beli (Rp)', 'Nilai Sisa (Rp)', 'Susut Bln Ini (Rp)', 'Akum. Susut (Rp)', 'Nilai Buku (Rp)'],
        for (final a in assets.where((e) => !e.isVoided))
          () {
            final dep = a.calcDepreciationForMonth(ym);
            return [a.id, a.branchId, a.name, a.purchaseDate, a.lifeMonths, a.cost, a.salvage, dep.monthly, dep.accumulated, dep.bookValue];
          }(),
      ]));
    }

    if (includeHr) {
      // Sheet 6: HRD Cuti/Lembur/Kasbon
      sheets.add(_XlsxSheet('6_HRD_Cuti_Lembur', [
        ['ID', 'Tanggal', 'Karyawan', 'Jenis', 'Status', 'Jam', 'Nominal Kasbon (Rp)', 'Status Cair', 'Catatan'],
        for (final r in hrRequests)
          [r.id, r.reqDate, r.empName, r.reqType, r.status, r.hours, r.cashAmount, r.disbursementStatus, r.note],
      ]));

      // Sheet 7: Payroll Bulanan
      sheets.add(_XlsxSheet('7_Payroll_Bulanan', [
        ['Periode', 'Karyawan', 'Gaji Pokok (Rp)', 'Tunjangan (Rp)', 'Pot. Kasbon (Rp)', 'Gaji Bersih (Rp)', 'Status', 'Dibayar Oleh', 'Ref'],
        for (final p in payroll.where((e) => e.ym == ym))
          [p.ym, p.empName, p.baseSalary, p.allowance, p.kasbonDeducted, p.netPay, p.paymentStatus, p.paidBy, p.transferRef],
      ]));

      // Sheet 8: Master Karyawan
      sheets.add(_XlsxSheet('8_Master_Karyawan', [
        ['ID', 'Nama', 'Email', 'No HP', 'Jabatan', 'Cabang', 'Tipe', 'Status', 'Tgl Masuk'],
        for (final e in employees)
          [e.id, e.name, e.email, e.phone, e.role, e.branch, e.employmentType, e.status, e.joinDate],
      ]));
    }

    if (sheets.isEmpty) {
      sheets.add(_XlsxSheet('Ringkasan', [
        ['Info'],
        ['Tidak ada data yang diizinkan untuk peran ini.'],
      ]));
    }

    return _buildWorkbook(sheets);
  }

  /// Bangun Workbook Khusus Nutri Durian (3 Sheet OOXML asli).
  static Uint8List buildDurianWorkbookBytes({
    required String ym,
    required String branchLabel,
    required OfficeDurianRecap recap,
  }) {
    final sheets = <_XlsxSheet>[
      _XlsxSheet('1_Ringkasan_Durian', [
        ['Metrik Nutri Durian ($branchLabel — ${formatYearMonthId(ym)})', 'Nilai'],
        ['Total Nota Durian', recap.txCount],
        ['Nota Campur (Dipisah Proporsional)', recap.mixedTxCount],
        ['Omset Durian Murni (Rp)', recap.totalOmset],
        ['HPP Durian (Rp)', recap.totalCost],
        ['Estimasi Laba Durian (Rp)', recap.totalProfit],
        ['Tunai (Rp)', recap.cashOmset],
        ['QRIS (Rp)', recap.qrisOmset],
        ['Transfer (Rp)', recap.transferOmset],
        ['Piutang (Rp)', recap.piutangOmset],
        ['Total Berat (Kg)', double.parse((recap.totalGrams / 1000.0).toStringAsFixed(2))],
        ['Total Butir / Pack', recap.totalPieces],
      ]),
      _XlsxSheet('2_Penjualan_Durian_Murni', [
        ['No Nota', 'Waktu', 'Kasir', 'Pelanggan', 'Metode', 'Tipe', 'Rincian Durian', 'Omset Murni (Rp)', 'HPP (Rp)', 'Est. Laba (Rp)'],
        for (final r in recap.txRows)
          [r.txId, r.dateStr, r.cashier, r.customerName, r.paymentMethod, r.isMixed ? 'Campur' : 'Murni', r.itemsSummary, r.durianNet, r.durianCost, r.durianProfit],
      ]),
      _XlsxSheet('3_Rekap_Per_Produk', [
        ['Varian Durian', 'Satuan', 'Total Qty', 'Omset (Rp)', 'HPP (Rp)', 'Laba (Rp)'],
        for (final it in recap.topItems)
          [it.name, it.unit, formatQtyUnit(it.qty, it.unit), it.omset, it.cost, it.profit],
      ]),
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
