import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../domain/models/pos_models.dart';
import 'qris_engine.dart';
import 'terbilang.dart';

/// Generator Nota Resmi / Invoice A4 PDF (dengan Terbilang & 2 Rekening Resmi BRI/Mandiri)
/// untuk pelanggan Instansi / PT, PO Parsel, maupun Transaksi Kasir.
class PosInvoicePdf {
  PosInvoicePdf._();

  static Future<pw.MemoryImage?> _loadLogo() async {
    try {
      final raw = await rootBundle.load('assets/images/logo.png');
      return pw.MemoryImage(raw.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  /// Bangun Invoice A4 PDF Resmi dari transaksi penjualan Kasir.
  static Future<Uint8List> buildTransactionInvoice({
    required PosTransaction tx,
    required PosStoreSettings settings,
    required String branchName,
  }) async {
    final logo = await _loadLogo();
    final doc = pw.Document(
      title: 'Invoice ${tx.id}',
      author: settings.storeName,
    );

    final rows = <List<String>>[
      for (var i = 0; i < tx.items.length; i++)
        [
          '${i + 1}',
          tx.items[i].name +
              (tx.items[i].itemNote.isNotEmpty ? '\n(${tx.items[i].itemNote})' : ''),
          formatQtyUnit(tx.items[i].qty, tx.items[i].unit),
          formatRupiah(tx.items[i].price),
          formatRupiah(tx.items[i].subtotal),
        ],
    ];

    final statusLabel = tx.isCancelled
        ? 'DIBATALKAN (VOID)'
        : (tx.isUnpaidPiutang ? 'BELUM LUNAS (PIUTANG)' : 'LUNAS');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          _buildHeader(
            logo: logo,
            settings: settings,
            branchName: branchName,
            docTitle: 'INVOICE RESMI',
            docNo: tx.id,
            dateText: formatDateTimeId(tx.date),
            statusLabel: statusLabel,
            isPaid: !tx.isUnpaidPiutang && !tx.isCancelled,
          ),
          pw.SizedBox(height: 14),
          _buildCustomerBox(
            leftTitle: 'KEPADA YTH.',
            leftLines: [
              tx.customerName,
              if (tx.customerPhone.isNotEmpty) 'WhatsApp: ${tx.customerPhone}',
              'Channel: ${tx.salesChannel}',
            ],
            rightTitle: 'DETAIL PEMBAYARAN',
            rightLines: [
              'Metode: ${tx.paymentMethod}',
              'Kasir: ${tx.cashier}',
              if (tx.referenceNote.isNotEmpty) 'Ref: ${tx.referenceNote}',
              if (tx.piutangDueDate.isNotEmpty) 'Jatuh Tempo: ${tx.piutangDueDate}',
            ],
          ),
          pw.SizedBox(height: 14),
          _buildItemsTable(rows),
          pw.SizedBox(height: 12),
          _buildSummarySection(
            subtotal: tx.subtotalItems,
            discount: tx.memberDiscount + tx.overallDiscount + tx.voucherDiscount + tx.pointsRedeemDiscount,
            prepaidDp: tx.prepaidDp,
            grandTotal: tx.total,
            netDue: tx.netDue,
            isPaid: !tx.isUnpaidPiutang && !tx.isCancelled,
          ),
          pw.SizedBox(height: 14),
          _buildBankAndSignature(settings: settings, cashierName: tx.cashier),
        ],
      ),
    );
    return doc.save();
  }

  /// Bangun Invoice A4 PDF Resmi dari PO Parsel Instansi / PT.
  static Future<Uint8List> buildParcelPoInvoice({
    required PosParcelOrder po,
    required PosStoreSettings settings,
    required String branchName,
    required String staffName,
  }) async {
    final logo = await _loadLogo();
    final doc = pw.Document(
      title: 'Invoice PO #${po.orderCode}',
      author: settings.storeName,
    );

    final rows = <List<String>>[
      for (var i = 0; i < po.items.length; i++)
        [
          '${i + 1}',
          [
            po.items[i].title,
            '(${po.items[i].deliveryMode})',
            if (po.items[i].cardMessage.isNotEmpty) 'Ucapan: "${po.items[i].cardMessage}"',
            if (po.items[i].destinations.isNotEmpty)
              'Tujuan: ${po.items[i].destinations.map((d) => d.recipientName.isNotEmpty ? '${d.recipientName} - ${d.address} (${d.qty}x)' : '${d.address} (${d.qty}x)').join('; ')}',
          ].join('\n'),
          '${po.items[i].qty} Paket',
          formatRupiah(po.items[i].unitPrice),
          formatRupiah(po.items[i].subtotal),
        ],
    ];

    final isPaid = po.remainingDue <= 0;
    final statusLabel = po.isCancelled
        ? 'DIBATALKAN'
        : (isPaid ? 'LUNAS' : '${po.paymentStatus.toUpperCase()} (SISA ${formatRupiah(po.remainingDue)})');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          _buildHeader(
            logo: logo,
            settings: settings,
            branchName: branchName,
            docTitle: 'INVOICE PO PARSEL',
            docNo: '#${po.orderCode}',
            dateText: formatDateTimeId(po.createdAt),
            statusLabel: statusLabel,
            isPaid: isPaid && !po.isCancelled,
          ),
          pw.SizedBox(height: 14),
          _buildCustomerBox(
            leftTitle: 'PEMESAN / INSTANSI',
            leftLines: [
              po.customerName,
              if (po.institution.isNotEmpty) po.institution,
              if (po.customerPhone.isNotEmpty) 'WhatsApp: ${po.customerPhone}',
            ],
            rightTitle: 'JADWAL PENGIRIMAN',
            rightLines: [
              'Tanggal: ${po.deliveryDate}',
              'Jam: ${po.deliveryTime} WIB',
              'Status: ${po.orderStatus}',
              if (po.firstAddress.isNotEmpty) 'Alamat: ${po.firstAddress}',
            ],
          ),
          pw.SizedBox(height: 14),
          _buildItemsTable(rows),
          pw.SizedBox(height: 12),
          _buildSummarySection(
            subtotal: po.totalAmount,
            discount: 0,
            prepaidDp: po.dpAmount,
            grandTotal: po.totalAmount,
            netDue: po.remainingDue,
            isPaid: isPaid,
          ),
          pw.SizedBox(height: 14),
          _buildBankAndSignature(settings: settings, cashierName: staffName),
        ],
      ),
    );
    return doc.save();
  }

  static pw.Widget _buildHeader({
    required pw.MemoryImage? logo,
    required PosStoreSettings settings,
    required String branchName,
    required String docTitle,
    required String docNo,
    required String dateText,
    required String statusLabel,
    required bool isPaid,
  }) {
    final emerald = PdfColor.fromInt(0xFF0F766E);
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 12),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: emerald, width: 2)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (logo != null) ...[
            pw.Container(
              width: 54,
              height: 54,
              padding: const pw.EdgeInsets.all(4),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(10),
              ),
              child: pw.Image(logo, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(width: 12),
          ],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  settings.storeName.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: emerald,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  branchName,
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  settings.storeAddress,
                  style: const pw.TextStyle(fontSize: 8.8, color: PdfColors.grey700),
                ),
                pw.Text(
                  'WA: ${settings.waNumber} • Jam Buka: ${settings.openHours}',
                  style: const pw.TextStyle(fontSize: 8.8, color: PdfColors.grey700),
                ),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                docTitle,
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blueGrey900,
                ),
              ),
              pw.Text(
                docNo,
                style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(
                dateText,
                style: const pw.TextStyle(fontSize: 8.8, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 4),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: pw.BoxDecoration(
                  color: isPaid ? PdfColor.fromInt(0xFFDCFCE7) : PdfColor.fromInt(0xFFFEF3C7),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Text(
                  statusLabel,
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: isPaid ? PdfColor.fromInt(0xFF15803D) : PdfColor.fromInt(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildCustomerBox({
    required String leftTitle,
    required List<String> leftLines,
    required String rightTitle,
    required List<String> rightLines,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  leftTitle,
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
                ),
                pw.SizedBox(height: 3),
                for (var i = 0; i < leftLines.length; i++)
                  pw.Text(
                    leftLines[i],
                    style: pw.TextStyle(
                      fontSize: i == 0 ? 10.5 : 9,
                      fontWeight: i == 0 ? pw.FontWeight.bold : pw.FontWeight.normal,
                    ),
                  ),
              ],
            ),
          ),
          pw.SizedBox(width: 14),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  rightTitle,
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
                ),
                pw.SizedBox(height: 3),
                for (final line in rightLines)
                  pw.Text(line, style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildItemsTable(List<List<String>> rows) {
    final emerald = PdfColor.fromInt(0xFF0F766E);
    return pw.TableHelper.fromTextArray(
      headers: const ['No', 'Deskripsi Item / Paket', 'Qty', 'Harga', 'Subtotal'],
      data: rows,
      headerStyle: pw.TextStyle(
        color: PdfColors.white,
        fontSize: 9.2,
        fontWeight: pw.FontWeight.bold,
      ),
      headerDecoration: pw.BoxDecoration(color: emerald),
      cellStyle: const pw.TextStyle(fontSize: 9),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
      columnWidths: {
        0: const pw.FixedColumnWidth(26),
        1: const pw.FlexColumnWidth(4),
        2: const pw.FixedColumnWidth(68),
        3: const pw.FixedColumnWidth(84),
        4: const pw.FixedColumnWidth(92),
      },
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.centerRight,
      },
    );
  }

  static pw.Widget _buildSummarySection({
    required int subtotal,
    required int discount,
    required int prepaidDp,
    required int grandTotal,
    required int netDue,
    required bool isPaid,
  }) {
    final emerald = PdfColor.fromInt(0xFF0F766E);
    final words = numberToTerbilang(grandTotal);
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 6,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFF0FDF4),
              border: pw.Border.all(color: PdfColor.fromInt(0xFFBBF7D0)),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'TERBILANG:',
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: emerald,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  '"$words"',
                  style: pw.TextStyle(
                    fontSize: 9.8,
                    fontStyle: pw.FontStyle.italic,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 14),
        pw.Expanded(
          flex: 5,
          child: pw.Column(
            children: [
              _kvRow('Subtotal', formatRupiah(subtotal)),
              if (discount > 0) _kvRow('Total Diskon', '-${formatRupiah(discount)}'),
              if (prepaidDp > 0) _kvRow('DP Diterima', '-${formatRupiah(prepaidDp)}'),
              pw.Divider(color: emerald, thickness: 1),
              _kvRow('TOTAL TAGIHAN', formatRupiah(grandTotal), bold: true, color: emerald),
              if (!isPaid && netDue > 0 && netDue != grandTotal)
                _kvRow('SISA TAGIHAN', formatRupiah(netDue), bold: true, color: PdfColors.red700),
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _kvRow(String k, String v, {bool bold = false, PdfColor? color}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            k,
            style: pw.TextStyle(
              fontSize: bold ? 10 : 9,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color,
            ),
          ),
          pw.Text(
            v,
            style: pw.TextStyle(
              fontSize: bold ? 10.5 : 9,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildBankAndSignature({
    required PosStoreSettings settings,
    required String cashierName,
  }) {
    final accounts = settings.bankAccounts;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 6,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'PEMBAYARAN TRANSFER RESMI',
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 4),
                for (final acc in accounts)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 3),
                    child: pw.Text(
                      '• ${acc.bankName}: ${acc.formattedNumber} a.n. ${acc.accountHolder}',
                      style: const pw.TextStyle(fontSize: 8.8),
                    ),
                  ),
                pw.SizedBox(height: 4),
                pw.Text(
                  settings.receiptFooterText,
                  style: pw.TextStyle(
                    fontSize: 8.2,
                    fontStyle: pw.FontStyle.italic,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 18),
        pw.Expanded(
          flex: 4,
          child: pw.Column(
            children: [
              pw.Text('Hormat kami,', style: const pw.TextStyle(fontSize: 9)),
              pw.SizedBox(height: 42),
              pw.Container(width: 120, height: 0.8, color: PdfColors.grey600),
              pw.SizedBox(height: 3),
              pw.Text(
                cashierName.isNotEmpty ? cashierName : settings.storeName,
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(
                settings.storeName,
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
