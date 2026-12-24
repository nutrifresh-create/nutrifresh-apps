import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';

/// Generator resmi Slip Gaji PDF A4 berlogo NutriFresh & angka Terbilang Indonesia.
class OfficePayslipPdfGenerator {
  OfficePayslipPdfGenerator._();

  static Future<Uint8List> buildPdfBytes({
    required OfficePayrollCalc calc,
    required OfficeStoreSettings settings,
    Uint8List? logoBytesOverride,
  }) async {
    Uint8List? logoBytes = logoBytesOverride;
    if (logoBytes == null) {
      try {
        final bd = await rootBundle.load('assets/images/logo.png');
        logoBytes = bd.buffer.asUint8List();
      } catch (_) {}
    }

    final doc = pw.Document(
      title: 'Slip Gaji ${calc.employee.name} (${calc.ym})',
      author: settings.storeName,
    );

    final emerald = PdfColor.fromHex('#0F766E');
    final darkInk = PdfColor.fromHex('#0F172A');
    final muted = PdfColor.fromHex('#475569');
    final border = PdfColor.fromHex('#CBD5E1');
    final softBg = PdfColor.fromHex('#F1F5F9');
    final mintBg = PdfColor.fromHex('#ECFDF5');
    final danger = PdfColor.fromHex('#B91C1C');

    final periodLabel = formatYearMonthId(calc.ym);
    final totalIncome = calc.baseSalary + calc.allowance + calc.overtimeBonus;
    final totalDeduction = calc.lateCut + calc.kasbonRp;
    final statusText = calc.isPaid ? 'DIBAYAR (LUNAS)' : (calc.paymentStatus == 'Diajukan' ? 'DIAJUKAN KE BENDAHARA' : 'DRAFT');
    final printedAt = formatDateTimeId(DateTime.now());
    final lemburLabel = calc.lemburJam == calc.lemburJam.roundToDouble()
        ? '${calc.lemburJam.toInt()} jam'
        : '${calc.lemburJam.toStringAsFixed(1)} jam';

    pw.Widget kvRow(String label, String value, {bool bold = false, PdfColor? valueColor}) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 4.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Text(
                label,
                style: pw.TextStyle(
                  fontSize: 10,
                  color: bold ? darkInk : muted,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: bold ? 10.5 : 10,
                color: valueColor ?? darkInk,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // KOP SURAT NUTRIFRESH
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: mintBg,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: emerald, width: 1.2),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  if (logoBytes != null) ...[
                    pw.Container(
                      width: 52,
                      height: 52,
                      padding: const pw.EdgeInsets.all(4),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.white,
                        borderRadius: pw.BorderRadius.circular(10),
                      ),
                      child: pw.Image(pw.MemoryImage(logoBytes), fit: pw.BoxFit.contain),
                    ),
                    pw.SizedBox(width: 12),
                  ],
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          settings.storeName.toUpperCase(),
                          style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: emerald),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          settings.shopAddress.isNotEmpty
                              ? settings.shopAddress
                              : 'Jl. Rinjani, Sidanegara, Cilacap Tengah',
                          style: pw.TextStyle(fontSize: 9, color: muted),
                        ),
                        pw.Text(
                          'WA: ${settings.waNumber}  •  nutrifresh.my.id',
                          style: pw.TextStyle(fontSize: 8.8, color: muted),
                        ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'SLIP GAJI RESMI',
                        style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: darkInk),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text('Periode: $periodLabel', style: pw.TextStyle(fontSize: 9.5, color: muted)),
                      pw.SizedBox(height: 4),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: pw.BoxDecoration(
                          color: calc.isPaid ? emerald : PdfColor.fromHex('#D97706'),
                          borderRadius: pw.BorderRadius.circular(99),
                        ),
                        child: pw.Text(
                          statusText,
                          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // BIODATA KARYAWAN & RINGKASAN KEHADIRAN
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: softBg,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: border, width: 0.8),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('IDENTITAS KARYAWAN', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: muted)),
                        pw.SizedBox(height: 4),
                        pw.Text(calc.employee.name, style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold, color: darkInk)),
                        pw.Text('Jabatan : ${calc.employee.role.isNotEmpty ? calc.employee.role : "Karyawan"}', style: pw.TextStyle(fontSize: 9.2, color: muted)),
                        pw.Text('Cabang  : ${calc.employee.branch}', style: pw.TextStyle(fontSize: 9.2, color: muted)),
                        if (calc.employee.email.isNotEmpty)
                          pw.Text('Email   : ${calc.employee.email}', style: pw.TextStyle(fontSize: 8.8, color: muted)),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('RINGKASAN KEHADIRAN ($periodLabel)', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: muted)),
                        pw.SizedBox(height: 4),
                        pw.Text('Total Hadir GPS : ${calc.hadir} Hari', style: pw.TextStyle(fontSize: 9.2, color: darkInk)),
                        pw.Text('Terlambat       : ${calc.telat} Kali', style: pw.TextStyle(fontSize: 9.2, color: calc.telat > 0 ? danger : darkInk)),
                        pw.Text('Lembur Disetujui: $lemburLabel', style: pw.TextStyle(fontSize: 9.2, color: emerald)),
                        if (calc.scheduledWork > 0)
                          pw.Text('Jadwal Kerja    : ${calc.scheduledWork} Hari (Mangkir: ${calc.mangkir}x)', style: pw.TextStyle(fontSize: 9, color: muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // RINCIAN PENDAPATAN & POTONGAN (2 KOLOM)
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: border, width: 0.8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: [
                        pw.Text('PENERIMAAN', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: emerald)),
                        pw.Divider(color: border, height: 10),
                        kvRow('Gaji Pokok', formatRupiah(calc.baseSalary)),
                        kvRow('Tunjangan', formatRupiah(calc.allowance)),
                        kvRow('Bonus Lembur ($lemburLabel)', formatRupiah(calc.overtimeBonus)),
                        pw.Divider(color: border, height: 12),
                        kvRow('Total Penerimaan', formatRupiah(totalIncome), bold: true, valueColor: emerald),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: border, width: 0.8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: [
                        pw.Text('POTONGAN', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: danger)),
                        pw.Divider(color: border, height: 10),
                        kvRow('Potongan Telat (${calc.telat}x)', formatRupiah(calc.lateCut)),
                        kvRow('Potongan Kasbon', formatRupiah(calc.kasbonRp)),
                        kvRow(' ', ' '),
                        pw.Divider(color: border, height: 12),
                        kvRow('Total Potongan', formatRupiah(totalDeduction), bold: true, valueColor: danger),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 16),

            // GAJI BERSIH & TERBILANG
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: emerald,
                borderRadius: pw.BorderRadius.circular(10),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'GAJI BERSIH DITERIMA (TAKE HOME PAY)',
                        style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                      ),
                      pw.Text(
                        formatRupiah(calc.netPay),
                        style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#115E59'),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      'Terbilang: # ${numberToTerbilang(calc.netPay)} #',
                      style: pw.TextStyle(fontSize: 9.4, fontStyle: pw.FontStyle.italic, color: PdfColors.white),
                    ),
                  ),
                ],
              ),
            ),

            if (calc.isPaid && (calc.transferRef.isNotEmpty || calc.paidBy.isNotEmpty)) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Referensi Pembayaran: ${calc.transferRef.isNotEmpty ? calc.transferRef : "-"}  •  Diproses oleh: ${calc.paidBy.isNotEmpty ? calc.paidBy : "Bendahara/Owner"}',
                style: pw.TextStyle(fontSize: 9, color: muted),
              ),
            ],

            pw.Spacer(),

            // TANDA TANGAN
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  children: [
                    pw.Text('Disetujui Oleh,', style: pw.TextStyle(fontSize: 9.5, color: muted)),
                    pw.SizedBox(height: 44),
                    pw.Container(width: 150, height: 0.8, color: darkInk),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      calc.paidBy.isNotEmpty ? calc.paidBy : 'Owner / Bendahara NutriFresh',
                      style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: darkInk),
                    ),
                  ],
                ),
                pw.Column(
                  children: [
                    pw.Text('Diterima Oleh,', style: pw.TextStyle(fontSize: 9.5, color: muted)),
                    pw.SizedBox(height: 44),
                    pw.Container(width: 150, height: 0.8, color: darkInk),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      calc.employee.name,
                      style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: darkInk),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Divider(color: border, height: 1),
            pw.SizedBox(height: 6),
            pw.Text(
              'Dokumen resmi dihasilkan secara otomatis oleh NutriFresh Office • Dicetak $printedAt',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 8, color: muted),
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }
}

/// Preview Slip Gaji + tombol Unduh PDF A4 langsung ke `Download/NutriFresh/`.
Future<void> showPayslipPreviewSheet(
  BuildContext context, {
  required OfficePayrollCalc calc,
  required OfficeStoreSettings settings,
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _PayslipPreviewSheet(calc: calc, settings: settings),
  );
}

class _PayslipPreviewSheet extends StatefulWidget {
  const _PayslipPreviewSheet({required this.calc, required this.settings});
  final OfficePayrollCalc calc;
  final OfficeStoreSettings settings;

  @override
  State<_PayslipPreviewSheet> createState() => _PayslipPreviewSheetState();
}

class _PayslipPreviewSheetState extends State<_PayslipPreviewSheet> {
  bool _exporting = false;

  Future<void> _downloadPdf() async {
    setState(() => _exporting = true);
    try {
      final bytes = await OfficePayslipPdfGenerator.buildPdfBytes(
        calc: widget.calc,
        settings: widget.settings,
      );
      final safeName = widget.calc.employee.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = await nfDownloadDocumentBytes(
        bytes,
        fileName: 'Slip_Gaji_${safeName}_${widget.calc.ym}.pdf',
        mimeType: 'application/pdf',
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await showOfficeDownloadSuccessSheet(
        context,
        file: file,
        bytes: bytes,
        title: 'Slip Gaji PDF A4 Tersimpan!',
        shareText: 'Slip Gaji ${widget.calc.employee.name} (${formatYearMonthId(widget.calc.ym)}) — ${formatRupiah(widget.calc.netPay)}',
      );
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal membuat PDF: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.calc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final lemburLbl = c.lemburJam == c.lemburJam.roundToDouble()
        ? '${c.lemburJam.toInt()}j'
        : '${c.lemburJam.toStringAsFixed(1)}j';

    Widget line(String l, String v, {Color? col, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.5),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(l, style: TextStyle(fontSize: 12.6, color: bold ? null : muted, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
              Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: col)),
            ],
          ),
        );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: const Color(0xFF7C3AED).withValues(alpha: 0.25)),
                ),
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.receipt_long_rounded, color: Color(0xFF7C3AED), size: 22),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Slip Gaji Resmi', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                    Text(
                      'Periode ${formatYearMonthId(c.ym)} • ${c.isPaid ? 'DIBAYAR' : c.paymentStatus.toUpperCase()}',
                      style: TextStyle(fontSize: 11.4, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 14),
          OfficeCard(
            padding: const EdgeInsets.all(14),
            tintColor: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.16 : 0.06),
            borderColor: const Color(0xFF7C3AED).withValues(alpha: 0.25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.employee.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 2),
                Text('${c.employee.role} • ${c.employee.branch}', style: TextStyle(fontSize: 11.5, color: muted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OfficeStatusBadge(label: 'Hadir ${c.hadir} Hari', color: const Color(0xFF0F766E), compact: true),
                    if (c.scheduledWork > 0 || c.scheduledOff > 0)
                      OfficeStatusBadge(label: 'Jadwal ${c.scheduledWork} • Libur ${c.scheduledOff}', color: const Color(0xFF475569), compact: true),
                    OfficeStatusBadge(label: 'Telat ${c.telat}x', color: const Color(0xFFDC2626), compact: true),
                    OfficeStatusBadge(label: 'Lembur $lemburLbl', color: const Color(0xFF7C3AED), compact: true),
                    if (c.mangkir > 0)
                      OfficeStatusBadge(label: 'Mangkir ${c.mangkir}x', color: const Color(0xFFB45309), compact: true),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OfficeCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line('Gaji Pokok', formatRupiah(c.baseSalary)),
                line('Tunjangan', formatRupiah(c.allowance)),
                line('Bonus Lembur ($lemburLbl)', '+ ${formatRupiah(c.overtimeBonus)}', col: const Color(0xFF15803D)),
                const Divider(height: 16),
                line('Potongan Telat (${c.telat}x)', '- ${formatRupiah(c.lateCut)}', col: NfColors.danger),
                line('Potongan Kasbon', '- ${formatRupiah(c.kasbonRp)}', col: NfColors.danger),
                const Divider(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Gaji Bersih Diterima', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                    Text(
                      formatRupiah(c.netPay),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Terbilang: ${numberToTerbilang(c.netPay)}',
                  style: TextStyle(fontSize: 11.2, fontStyle: FontStyle.italic, color: muted),
                ),
                if (c.isPaid && (c.transferRef.isNotEmpty || c.paidBy.isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15803D).withValues(alpha: isDark ? 0.18 : 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Ref: ${c.transferRef.isNotEmpty ? c.transferRef : "-"} • Diproses: ${c.paidBy.isNotEmpty ? c.paidBy : "Bendahara/Owner"}',
                      style: const TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: Color(0xFF15803D)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          OfficeGradientButton(
            label: 'Unduh Slip Gaji PDF A4',
            icon: Icons.picture_as_pdf_rounded,
            colors: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
            loading: _exporting,
            onTap: _downloadPdf,
          ),
        ],
      ),
    );
  }
}
