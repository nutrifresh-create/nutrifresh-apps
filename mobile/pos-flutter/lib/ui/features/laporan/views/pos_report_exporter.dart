import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/services/nf_file_share.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../domain/models/pos_models.dart';

/// Satu lembar kerja Excel (SpreadsheetML 2003 XML — terbuka rapi di Excel, Google Sheets & WPS).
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

/// Mesin Ekspor Laporan Excel (.xls multi-sheet) & CSV (UTF-8 BOM) untuk NutriFresh POS Flutter.
/// - Mematuhi RBAC ketat: kolom HPP / Modal / Laba / Prive hanya ditulis bila `includeCost == true`.
/// - Memperbaiki Web Bug #4: Prive & Kulakan Cash dipisah di bagian informasi kas dan tidak mengurangi Laba Bersih!
class PosReportExporter {
  PosReportExporter._();

  static String _xmlEsc(dynamic v) => '$v'
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _safeSheetName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), '_').trim();
    if (cleaned.isEmpty) return 'Sheet';
    return cleaned.length > 31 ? cleaned.substring(0, 31) : cleaned;
  }

  /// Bangun dokumen multi-sheet Excel XML (`application/vnd.ms-excel`).
  static Uint8List buildExcelWorkbookBytes(List<PosExcelSheet> sheets) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<?mso-application progid="Excel.Sheet"?>')
      ..writeln('<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet"')
      ..writeln(' xmlns:o="urn:schemas-microsoft-com:office:office"')
      ..writeln(' xmlns:x="urn:schemas-microsoft-com:office:excel"')
      ..writeln(' xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">')
      ..writeln(' <Styles>')
      ..writeln('  <Style ss:ID="Default" ss:Name="Normal">')
      ..writeln('   <Font ss:FontName="Calibri" ss:Size="10" ss:Color="#1F2937"/>')
      ..writeln('  </Style>')
      ..writeln('  <Style ss:ID="Header">')
      ..writeln('   <Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#FFFFFF"/>')
      ..writeln('   <Interior ss:Color="#0F766E" ss:Pattern="Solid"/>')
      ..writeln('  </Style>')
      ..writeln('  <Style ss:ID="Currency">')
      ..writeln('   <NumberFormat ss:Format="#,##0"/>')
      ..writeln('  </Style>')
      ..writeln(' </Styles>');

    for (final s in sheets) {
      buf
        ..writeln(' <Worksheet ss:Name="${_xmlEsc(_safeSheetName(s.name))}">')
        ..writeln('  <Table>');
      // Header Row
      buf.writeln('   <Row>');
      for (final h in s.headers) {
        buf.writeln('    <Cell ss:StyleID="Header"><Data ss:Type="String">${_xmlEsc(h)}</Data></Cell>');
      }
      buf.writeln('   </Row>');

      // Data Rows
      for (final r in s.rows) {
        buf.writeln('   <Row>');
        for (var c = 0; c < s.headers.length; c++) {
          final val = c < r.length ? r[c] : '';
          if (val is num) {
            final styleAttr = s.currencyColumns.contains(c) ? ' ss:StyleID="Currency"' : '';
            buf.writeln('    <Cell$styleAttr><Data ss:Type="Number">$val</Data></Cell>');
          } else {
            buf.writeln('    <Cell><Data ss:Type="String">${_xmlEsc(val)}</Data></Cell>');
          }
        }
        buf.writeln('   </Row>');
      }
      buf
        ..writeln('  </Table>')
        ..writeln(' </Worksheet>');
    }
    buf.writeln('</Workbook>');
    return Uint8List.fromList(utf8.encode(buf.toString()));
  }

  /// Bangun laporan Khusus Nutri Durian (4 sheet, isolasi proporsional nota campur!).
  static Uint8List buildDurianReportBytes({
    required String branchName,
    required PosReportPeriod period,
    required List<PosTransaction> periodTxs,
    required List<PosWasteLog> periodWaste,
    required List<PosDurianHold> periodHolds,
    required bool includeCost,
  }) {
    final recap = PosDurianRecap.compute(periodTxs);
    final durWaste = periodWaste.where((w) => !w.isVoided && w.isDurian).toList();
    final wasteLoss = durWaste.fold<int>(0, (s, w) => s + w.lossCost);

    final summaryRows = <List<dynamic>>[
      ['Cabang', branchName],
      ['Periode Laporan', period.label],
      ['Total Nota Mengandung Durian', recap.txCount],
      ['Nota Campur Buah Lain (Dipisah Murni)', recap.mixedTxCount],
      ['Omset Durian Murni (Rp)', recap.totalNet],
      ['Pembayaran Tunai Durian (Rp)', recap.cash],
      ['Pembayaran QRIS Durian (Rp)', recap.qris],
      ['Pembayaran Transfer/Debit Durian (Rp)', recap.transfer],
      ['Piutang Durian Belum Lunas (Rp)', recap.piutang],
      ['Catatan Buah Rusak Durian', durWaste.length],
      if (includeCost) ...[
        ['Total HPP Modal Durian (Rp)', recap.totalCost],
        ['Laba Kotor Durian (Rp)', recap.totalProfit],
        ['Nilai Kerugian Waste Durian (Rp)', wasteLoss],
        ['Estimasi Laba Bersih Durian (Rp)', recap.totalProfit - wasteLoss],
      ],
    ];

    final itemHeaders = <String>[
      'No',
      'Waktu',
      'ID Nota',
      'Kasir',
      'Pelanggan',
      'Metode Bayar',
      'Status Pemisahan',
      'Nama Item Durian',
      'Qty / Berat',
      'Harga Satuan (Rp)',
      'Omset Durian Murni (Rp)',
      if (includeCost) 'HPP Durian (Rp)',
      if (includeCost) 'Laba Kotor Durian (Rp)',
      'Total Nota Asli (Rp)',
    ];

    final itemRows = <List<dynamic>>[];
    final skuAgg = <String, ({String name, String unit, double qty, int net, int cost})>{};
    var rowNo = 0;

    for (final tx in periodTxs) {
      if (tx.isCancelled) continue;
      final durItems = tx.items.where((i) => i.isDurian).toList();
      if (durItems.isEmpty) continue;
      final isMixed = durItems.length < tx.items.length;
      final grossAll = tx.items.fold<int>(0, (s, i) => s + i.subtotal);
      final grossDur = durItems.fold<int>(0, (s, i) => s + i.subtotal);
      final txRatio = (!isMixed || grossAll <= 0) ? 1.0 : (grossDur / grossAll);
      final durTxNet = (tx.total * txRatio).round();

      for (final it in durItems) {
        rowNo++;
        final itemShare = grossDur > 0 ? (it.subtotal / grossDur) : (1.0 / durItems.length);
        final itemNet = (durTxNet * itemShare).round();
        final itemCost = it.totalLineCost.round();
        itemRows.add([
          rowNo,
          formatDateTimeId(tx.date),
          tx.id,
          tx.cashier,
          tx.customerName,
          tx.paymentMethod,
          isMixed ? 'Nota Campur (Dipisah Proporsional)' : 'Nota Khusus Durian',
          it.name,
          formatQtyUnit(it.qty, it.unit),
          it.price.round(),
          itemNet,
          if (includeCost) itemCost,
          if (includeCost) itemNet - itemCost,
          tx.total,
        ]);

        final prev = skuAgg[it.name];
        skuAgg[it.name] = (
          name: it.name,
          unit: it.unit,
          qty: (prev?.qty ?? 0) + it.qty,
          net: (prev?.net ?? 0) + itemNet,
          cost: (prev?.cost ?? 0) + itemCost,
        );
      }
    }

    final skuHeaders = <String>[
      'No',
      'Produk Durian',
      'Satuan',
      'Total Terjual',
      'Omset Durian Murni (Rp)',
      if (includeCost) 'Total HPP (Rp)',
      if (includeCost) 'Laba Kotor (Rp)',
    ];
    final skuList = skuAgg.values.toList()..sort((a, b) => b.net.compareTo(a.net));
    final skuRows = <List<dynamic>>[
      for (var i = 0; i < skuList.length; i++)
        [
          i + 1,
          skuList[i].name,
          skuList[i].unit,
          formatQtyUnit(skuList[i].qty, skuList[i].unit),
          skuList[i].net,
          if (includeCost) skuList[i].cost,
          if (includeCost) skuList[i].net - skuList[i].cost,
        ],
    ];

    final holdRows = <List<dynamic>>[
      for (var i = 0; i < periodHolds.length; i++)
        [
          i + 1,
          formatDateTimeId(periodHolds[i].createdAt),
          periodHolds[i].isRetur ? 'Garansi / Retur' : 'Titip / Keep',
          periodHolds[i].customerName,
          periodHolds[i].customerPhone,
          periodHolds[i].itemLabel,
          periodHolds[i].totalPrice,
          periodHolds[i].paymentStatus,
          periodHolds[i].isActive ? 'Aktif di Toko' : 'Selesai',
          periodHolds[i].note,
        ],
    ];

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: 'Ringkasan_Durian',
        headers: const ['Indikator Laporan Durian', 'Nilai / Keterangan'],
        rows: summaryRows,
        currencyColumns: const {1},
      ),
      PosExcelSheet(
        name: 'Penjualan_Durian_Murni',
        headers: itemHeaders,
        rows: itemRows,
        currencyColumns: includeCost ? const {9, 10, 11, 12, 13} : const {9, 10, 11},
      ),
      PosExcelSheet(
        name: 'Rekap_Per_Produk',
        headers: skuHeaders,
        rows: skuRows,
        currencyColumns: includeCost ? const {4, 5, 6} : const {4},
      ),
      if (holdRows.isNotEmpty)
        PosExcelSheet(
          name: 'Keep_Retur_Garansi',
          headers: const [
            'No',
            'Waktu',
            'Tipe',
            'Pelanggan',
            'No. WA',
            'Item Durian',
            'Nominal (Rp)',
            'Pembayaran',
            'Status',
            'Catatan',
          ],
          rows: holdRows,
          currencyColumns: const {6},
        ),
    ]);
  }

  /// Bangun laporan Buah Keluar-Masuk (Rekap Per Buah + Mutasi Rinci Server).
  static Uint8List buildStockFlowReportBytes({
    required List<PosStockFlowRow> flowRows,
    required List<PosStockMovement> serverLogs,
  }) {
    final activeRows =
        flowRows.where((r) => r.hasMove || r.isMinus || r.currentStock != 0).toList();
    final recapRows = <List<dynamic>>[
      for (var i = 0; i < activeRows.length; i++)
        [
          i + 1,
          activeRows[i].category,
          activeRows[i].name,
          activeRows[i].unit,
          formatQtyUnit(activeRows[i].inKulak, activeRows[i].unit),
          formatQtyUnit(activeRows[i].outSold, activeRows[i].unit),
          formatQtyUnit(activeRows[i].outWaste + activeRows[i].outOther, activeRows[i].unit),
          '${activeRows[i].netPeriod > 0 ? '+' : ''}${formatQtyUnit(activeRows[i].netPeriod, activeRows[i].unit)}',
          formatQtyUnit(activeRows[i].currentStock, activeRows[i].unit),
          activeRows[i].isMinus
              ? 'STOK MINUS (BELUM KULAK)'
              : (activeRows[i].currentStock == 0 ? 'HABIS' : 'AMAN'),
        ],
    ];

    final logRows = <List<dynamic>>[
      for (var i = 0; i < serverLogs.length; i++)
        [
          i + 1,
          formatDateTimeId(serverLogs[i].createdAt),
          serverLogs[i].productName,
          serverLogs[i].reason,
          serverLogs[i].refId.isEmpty ? '-' : serverLogs[i].refId,
          serverLogs[i].actor,
          formatQtyUnit(serverLogs[i].stockBefore, serverLogs[i].unit),
          '${serverLogs[i].deltaQty >= 0 ? '+' : ''}${formatQtyUnit(serverLogs[i].deltaQty, serverLogs[i].unit)}',
          formatQtyUnit(serverLogs[i].stockAfter, serverLogs[i].unit),
        ],
    ];

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: 'Buah_Keluar_Masuk',
        headers: const [
          'No',
          'Kategori',
          'Nama Buah',
          'Satuan Dasar',
          'Masuk Kulak',
          'Keluar Terjual',
          'Rusak / Lain',
          'Selisih Net Periode',
          'Stok Saat Ini',
          'Status',
        ],
        rows: recapRows,
      ),
      if (logRows.isNotEmpty)
        PosExcelSheet(
          name: 'Mutasi_Rinci_Server',
          headers: const [
            'No',
            'Waktu',
            'Nama Buah',
            'Keterangan',
            'No. Ref',
            'Petugas',
            'Stok Sebelum',
            'Perubahan',
            'Saldo Akhir',
          ],
          rows: logRows,
        ),
    ]);
  }

  /// Bangun Laporan Keuangan Lengkap (Strict RBAC + Bebas Double-Count Prive/Kulakan Cash!).
  static Uint8List buildFinancialReportBytes({
    required String branchName,
    required PosReportPeriod period,
    required List<PosTransaction> txs,
    required List<PosExpense> expenses,
    required List<PosWasteLog> wasteLogs,
    required List<PosCfdSession> cfdSessions,
    required bool includeCost,
  }) {
    final fin = PosFinancialSummary.compute(
      txs: txs,
      expenses: expenses,
      wasteLogs: wasteLogs,
      cfdSessions: cfdSessions,
    );

    final summaryRows = <List<dynamic>>[
      ['Cabang', branchName],
      ['Periode Laporan', period.label],
      ['Jumlah Transaksi Lunas', fin.txCount],
      ['Total Omset Penjualan (Rp)', fin.omsetGross],
      ['  - Penjualan Tunai (Rp)', fin.cashSales],
      ['  - Penjualan QRIS (Rp)', fin.qrisSales],
      ['  - Penjualan Transfer / Debit (Rp)', fin.transferSales],
      ['  - Piutang Belum Lunas (Rp)', fin.piutangUnpaid],
      ['Omset Event CFD Selesai (Rp)', fin.cfdGross],
      ['Beban Operasional Kas Toko (Rp)', fin.operatingExpenses],
      ['Kulakan Cash dari Laci (Info Kas, Non-Beban Ganda)', fin.kulakanCashTotal],
      if (includeCost) ...[
        ['Total HPP Modal Terjual (Rp)', fin.totalHpp],
        ['Potongan Biaya Platform Ojol/Market (Rp)', fin.platformFees],
        ['Laba Kotor Toko (Rp)', fin.grossProfit],
        ['Laba Bersih Event CFD (Rp)', fin.cfdNetProfit],
        ['Kerugian Buah Rusak / Waste (Rp)', fin.wasteLossCost],
        ['LABA BERSIH OPERASIONAL (Rp)', fin.netProfit],
        ['Prive / Tarik Untung Owner (Non-Beban Laba)', fin.priveTotal],
      ],
    ];

    final txRows = <List<dynamic>>[
      for (var i = 0; i < txs.length; i++)
        [
          i + 1,
          formatDateTimeId(txs[i].date),
          txs[i].id,
          txs[i].status == 'cancelled' ? 'VOID' : 'LUNAS',
          txs[i].cashier,
          txs[i].customerName,
          txs[i].salesChannel,
          txs[i].paymentMethod,
          txs[i].items.length,
          txs[i].total,
          if (includeCost) txs[i].totalCost,
          if (includeCost) txs[i].grossProfit,
        ],
    ];

    final visibleExpenses =
        expenses.where((e) => includeCost || !e.isPrive).toList();
    final expRows = <List<dynamic>>[
      for (var i = 0; i < visibleExpenses.length; i++)
        [
          i + 1,
          formatDateTimeId(visibleExpenses[i].date),
          visibleExpenses[i].id,
          visibleExpenses[i].category,
          visibleExpenses[i].description,
          visibleExpenses[i].cashier,
          visibleExpenses[i].amount,
          visibleExpenses[i].isVoided ? 'VOID' : 'AKTIF',
        ],
    ];

    return buildExcelWorkbookBytes([
      PosExcelSheet(
        name: 'Ringkasan_Keuangan',
        headers: const ['Indikator Keuangan', 'Nilai / Keterangan'],
        rows: summaryRows,
        currencyColumns: const {1},
      ),
      PosExcelSheet(
        name: 'Riwayat_Transaksi',
        headers: [
          'No',
          'Waktu',
          'ID Nota',
          'Status',
          'Kasir',
          'Pelanggan',
          'Channel',
          'Metode Bayar',
          'Jml Item',
          'Total (Rp)',
          if (includeCost) 'HPP (Rp)',
          if (includeCost) 'Laba Kotor (Rp)',
        ],
        rows: txRows,
        currencyColumns: includeCost ? const {9, 10, 11} : const {9},
      ),
      PosExcelSheet(
        name: 'Kas_Keluar_Masuk',
        headers: const [
          'No',
          'Waktu',
          'ID',
          'Kategori',
          'Keterangan',
          'Petugas',
          'Nominal (Rp)',
          'Status',
        ],
        rows: expRows,
        currencyColumns: const {6},
      ),
    ]);
  }

  /// Bagikan file `.xls` lewat sheet native Android/iOS atau unduh langsung di Web.
  static Future<void> shareExcelBytes({
    required Uint8List bytes,
    required String baseFileName,
    required String shareMessage,
  }) =>
      nfShareDocumentBytes(
        bytes,
        fileName: '$baseFileName.xls',
        mimeType: 'application/vnd.ms-excel',
        text: shareMessage,
      );
}
