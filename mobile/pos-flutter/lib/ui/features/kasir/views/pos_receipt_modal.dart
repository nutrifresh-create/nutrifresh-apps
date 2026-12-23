import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_invoice_pdf.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Modal Resi Digital, Cetak Ulang Thermal Bluetooth & Bagikan Resi PNG ke WhatsApp.
class PosReceiptModal extends StatefulWidget {
  const PosReceiptModal({
    super.key,
    required this.vm,
    required this.tx,
    this.isReprint = false,
  });

  final PosViewModel vm;
  final PosTransaction tx;
  final bool isReprint;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosTransaction tx,
    bool isReprint = false,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosReceiptModal(vm: vm, tx: tx, isReprint: isReprint),
    );
  }

  @override
  State<PosReceiptModal> createState() => _PosReceiptModalState();
}

class _PosReceiptModalState extends State<PosReceiptModal> {
  final _captureKey = GlobalKey();
  late final TextEditingController _waPhoneCtrl;
  bool _printing = false;
  bool _sharing = false;
  bool _exportingPdf = false;

  @override
  void initState() {
    super.initState();
    _waPhoneCtrl = TextEditingController(text: widget.tx.customerPhone);
  }

  @override
  void dispose() {
    _waPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendDirectWa() async {
    final phone62 = phoneToWa62(_waPhoneCtrl.text.trim());
    if (phone62.length < 10) {
      PosToast.show(context, 'Masukkan nomor WhatsApp pelanggan minimal 10 digit.', isWarning: true);
      return;
    }
    final tx = widget.tx;
    final itemsTxt = tx.items.map((it) {
      if (it.isShippingItem) return '• ${it.name}: ${formatRupiah(it.subtotal)}';
      return '• ${it.name} (${formatQtyUnit(it.qty, it.unit)}): ${formatRupiah(it.subtotal)}';
    }).join('\n');
    final msg = [
      'Halo ${tx.customerName}, terima kasih sudah berbelanja di *${widget.vm.settings.storeName}* 🍏',
      '',
      '🧾 *Nota:* ${tx.id}',
      '💳 *Bayar:* ${tx.paymentMethod}',
      itemsTxt,
      '',
      '💰 *TOTAL: ${formatRupiah(tx.total)}*',
      '',
      'Lihat Resi Digital Anda:',
      _verifyUrl,
    ].join('\n');
    final uri = Uri.parse('https://wa.me/$phone62?text=${Uri.encodeComponent(msg)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      PosToast.show(context, 'WhatsApp tidak tersedia di perangkat ini.', isWarning: true);
    }
  }

  String get _verifyUrl =>
      '${PosConfig.webOrigin}/?resi=${widget.tx.id}&k=${widget.tx.receiptToken}';

  Future<void> _printBt() async {
    setState(() => _printing = true);
    try {
      await widget.vm.printSalesReceipt(widget.tx);
      if (mounted) PosToast.show(context, 'Struk dikirim ke printer thermal!');
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _sharePng() async {
    setState(() => _sharing = true);
    try {
      final boundary =
          _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('Gagal menangkap tampilan struk.');
      final img = await boundary.toImage(pixelRatio: 2.6);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('Gagal mengonversi PNG.');
      final bytes = bd.buffer.asUint8List();
      final tx = widget.tx;
      await nfSharePngBytes(
        bytes,
        fileName: 'Resi_${tx.id}.png',
        text:
            'Halo ${tx.customerName}, berikut struk belanja Anda di ${widget.vm.settings.storeName} (${formatRupiah(tx.total)}).\nCek resi digital: $_verifyUrl',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal bagikan resi: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _shareInvoicePdf() async {
    setState(() => _exportingPdf = true);
    try {
      final bytes = await PosInvoicePdf.buildTransactionInvoice(
        tx: widget.tx,
        settings: widget.vm.settings,
        branchName: widget.vm.activeBranch.name,
      );
      final fname = 'Invoice_NutriFresh_${widget.tx.id}.pdf';
      final shareText =
          'Invoice Resmi ${widget.vm.settings.storeName} — #${widget.tx.id} (${formatRupiah(widget.tx.total)})';
      final saved = await nfDownloadDocumentBytes(
        bytes,
        fileName: fname,
        mimeType: 'application/pdf',
      );
      if (mounted) {
        NfMotion.success();
        await showPosDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: shareText,
          title: 'Invoice A4 PDF Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal buat Invoice A4 PDF: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final tx = widget.tx;
    final vm = widget.vm;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const NfStrokeCheckmark(size: 42, color: Color(0xFF15803D), filledBadge: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.isOfflinePending
                          ? 'Tersimpan Offline (Antre Sinkron)'
                          : (widget.isReprint
                              ? 'Detail & Cetak Ulang Struk'
                              : 'Transaksi Berhasil!'),
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      '${tx.id} • ${formatDateTimeId(tx.date)}',
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Kertas Struk Digital siap tangkap PNG
          RepaintBoundary(
            key: _captureKey,
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: DefaultTextStyle(
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset('assets/images/logo.png', height: 42),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      vm.settings.storeName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      vm.activeBranch.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                    ),
                    const Divider(height: 20, color: Color(0xFFCBD5E1)),
                    _kv('No. Nota', tx.id),
                    _kv('Kasir', tx.cashier),
                    _kv('Pelanggan', '${tx.customerName} (${tx.buyerMode.toUpperCase()})'),
                    _kv('Pembayaran', tx.paymentMethod),
                    const Divider(height: 18, color: Color(0xFFCBD5E1)),
                    for (final item in tx.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: item.isShippingItem
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(fontWeight: FontWeight.w800),
                                      ),
                                      Text(
                                        formatRupiah(item.subtotal),
                                        style: const TextStyle(fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                  if (item.itemNote.isNotEmpty)
                                    Text(
                                      '* ${item.itemNote}',
                                      style: const TextStyle(
                                        fontSize: 10.8,
                                        fontStyle: FontStyle.italic,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${formatQtyUnit(item.qty, item.unit)} × ${formatRupiah(item.price)}/${formatPriceUnitLabel(item.unit)}',
                                        style: const TextStyle(fontSize: 11.2, color: Color(0xFF64748B)),
                                      ),
                                      Text(
                                        formatRupiah(item.subtotal),
                                        style: const TextStyle(fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                  if (item.itemNote.isNotEmpty)
                                    Text(
                                      '* ${item.itemNote}',
                                      style: const TextStyle(
                                        fontSize: 10.8,
                                        fontStyle: FontStyle.italic,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    const Divider(height: 18, color: Color(0xFFCBD5E1)),
                    _kv('Subtotal', formatRupiah(tx.subtotalItems)),
                    if (tx.memberDiscount > 0)
                      _kv('Diskon Member', '-${formatRupiah(tx.memberDiscount)}'),
                    if (tx.voucherDiscount > 0)
                      _kv('Voucher (${tx.voucherCode})', '-${formatRupiah(tx.voucherDiscount)}'),
                    if (tx.pointsRedeemDiscount > 0)
                      _kv('Tukar ${tx.pointsRedeemed} Poin', '-${formatRupiah(tx.pointsRedeemDiscount)}'),
                    if (tx.overallDiscount > 0)
                      _kv('Diskon Nota', '-${formatRupiah(tx.overallDiscount)}'),
                    const Divider(height: 18, thickness: 1.4, color: Color(0xFF0F766E)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'TOTAL',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          formatRupiah(tx.total),
                          style: const TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (tx.paymentMethod == 'Tunai') ...[
                      _kv('Tunai Diterima', formatRupiah(tx.cash)),
                      _kv('Kembalian', formatRupiah(tx.change)),
                    ] else if (tx.paymentMethod == 'Split') ...[
                      if (tx.splitQris > 0) _kv('Split QRIS', formatRupiah(tx.splitQris)),
                      if (tx.splitTransfer > 0) _kv('Split Transfer/Debit', formatRupiah(tx.splitTransfer)),
                      if (tx.splitCash > 0) _kv('Split Tunai', formatRupiah(tx.splitCash)),
                    ] else if (tx.paymentMethod == 'Piutang') ...[
                      _kv('Status Piutang', tx.piutangStatus == 'lunas' ? 'LUNAS' : 'BELUM LUNAS'),
                      if (tx.piutangDueDate.isNotEmpty) _kv('Jatuh Tempo', tx.piutangDueDate),
                    ],
                    if (tx.buyerMode == 'member' &&
                        (tx.pointsEarned > 0 || tx.pointsRedeemed > 0)) ...[
                      const Divider(height: 16, color: Color(0xFFCBD5E1)),
                      _kv('Poin Didapat', '+${tx.pointsEarned} pt'),
                      _kv('Saldo Poin Member', '${tx.pointsAfter} pt'),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      vm.settings.receiptFooterText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),
          // Kirim Resi Langsung ke WhatsApp Pelanggan
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _waPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'No. WA Pelanggan (08...)',
                    prefixIcon: Icon(Icons.phone_outlined, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _sendDirectWa,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  minimumSize: const Size(116, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('Kirim WA', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PosGradientButton(
                  label: 'Cetak Thermal',
                  icon: Icons.print_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  loading: _printing,
                  onTap: _printBt,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PosGradientButton(
                  label: 'Resi WA / PNG',
                  icon: Icons.share_rounded,
                  colors: const [Color(0xFF0284C7), Color(0xFF4F46E5)],
                  loading: _sharing,
                  onTap: _sharePng,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _exportingPdf ? null : _shareInvoicePdf,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: const Color(0xFF0F766E),
                    side: BorderSide(color: const Color(0xFF0F766E).withValues(alpha: 0.45)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: Text(
                    _exportingPdf ? 'Membuat PDF...' : 'Invoice A4 PDF',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: _verifyUrl));
                    if (context.mounted) {
                      PosToast.show(context, 'Link resi digital disalin.');
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text('Salin Link Resi', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
              foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Selesai', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(fontSize: 11.6, color: Color(0xFF64748B))),
            Flexible(
              child: Text(
                v,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
}
