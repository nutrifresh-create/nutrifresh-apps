import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Bottom sheet pembayaran yang HANYA muncul saat pesanan selesai ditimbang ("Bayar Sekarang"):
/// - QRIS Dinamis menampilkan **HANYA 1 QRIS yang aktif di pengaturan POS** (tanpa toggle Mandiri/BRI!).
/// - Transfer Bank menampilkan **2 rekening resmi NutriFresh** dari foto toko dengan tombol salin cepat.
/// - Langsung menyediakan tombol Upload Bukti Bayar (Kamera/Galeri) & Konfirmasi WA.
class OrderPaymentSheet extends StatefulWidget {
  const OrderPaymentSheet({
    super.key,
    required this.order,
    required this.settings,
    this.shopVm,
    this.memberPhone = '',
  });

  final OnlineOrderSummary order;
  final StoreSettings settings;
  final ShopViewModel? shopVm;
  final String memberPhone;

  static Future<void> show(
    BuildContext context, {
    required OnlineOrderSummary order,
    required StoreSettings settings,
    ShopViewModel? shopVm,
    String memberPhone = '',
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.50),
      builder: (_) => OrderPaymentSheet(
        order: order,
        settings: settings,
        shopVm: shopVm,
        memberPhone: memberPhone,
      ),
    );
  }

  @override
  State<OrderPaymentSheet> createState() => _OrderPaymentSheetState();
}

class _OrderPaymentSheetState extends State<OrderPaymentSheet> {
  late String _tab; // 'qris' | 'transfer'
  final _picker = ImagePicker();
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.order.paymentMethod.toLowerCase().contains('transfer')
        ? 'transfer'
        : 'qris';
  }

  Future<void> _uploadProofDirect() async {
    final vm = widget.shopVm;
    if (vm == null || _uploading) return;
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Pilih Bukti Pembayaran',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const Icon(Icons.photo_library_rounded),
                  title: const Text('Pilih Screenshot dari Galeri'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt_rounded),
                  title: const Text('Foto Bukti dari Kamera'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (src == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final file = await _picker.pickImage(
        source: src,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 65,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await vm.uploadOrderProof(
        order: widget.order,
        bytes: bytes,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfMotion.success();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bukti pembayaran terkirim! Kasir segera memverifikasi.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengunggah bukti: $e')),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    NfMotion.success();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label disalin: $value')),
    );
  }

  Future<void> _confirmViaWa() async {
    final rawWa = widget.settings.waNumber.replaceAll(RegExp(r'\D'), '');
    final phone = rawWa.isEmpty
        ? '6289508011241'
        : (rawWa.startsWith('0') ? '62${rawWa.substring(1)}' : rawWa);
    final text = Uri.encodeComponent(
      'Halo NutriFresh, saya ingin mengirim bukti pembayaran untuk pesanan '
      '#${widget.order.orderCode} sejumlah ${formatRupiah(widget.order.grandTotal)}.',
    );
    await launchUrl(
      Uri.parse('https://wa.me/$phone?text=$text'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final ord = widget.order;
    final amount = ord.grandTotal;
    final activePayload =
        QrisEngine.buildDynamicPayload(widget.settings.activeQrisPayload, amount);
    final activeBankLbl = widget.settings.activeQrisBankLabel;

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pembayaran Pesanan',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          'Kode #${ord.orderCode}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: NfColors.forest.withValues(alpha: isDark ? 0.45 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total Final Tagihan',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      formatRupiah(amount),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isDark ? NfColors.mint : NfColors.forest,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Pilih tampilan QRIS (sesuai setting POS) atau Transfer Rekening dengan sliding pill halus
              NfSlidingSegment(
                options: const ['qris', 'transfer'],
                labels: const ['QRIS Dinamis', 'Transfer Bank'],
                selected: _tab,
                onSelect: (v) => setState(() => _tab = v),
              ),
              const SizedBox(height: 16),
              if (_tab == 'qris') ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight,
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: (widget.settings.qrisActiveBank == 'bri'
                                  ? const Color(0xFF1D4ED8)
                                  : NfColors.forest)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'QRIS Resmi • $activeBankLbl',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: widget.settings.qrisActiveBank == 'bri'
                                ? (isDark
                                    ? const Color(0xFF93C5FD)
                                    : const Color(0xFF1D4ED8))
                                : (isDark ? NfColors.mint : NfColors.forest),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: QrImageView(
                          data: activePayload,
                          version: QrVersions.auto,
                          size: 204,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Nominal otomatis terkunci ${formatRupiah(amount)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Mengikuti metode QRIS yang sedang aktif di kasir POS.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              isDark ? NfColors.mutedDark : NfColors.mutedLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                for (final acc in widget.settings.bankAccounts)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                acc.bankName,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: acc.bankName.contains('BRI')
                                      ? (isDark
                                          ? const Color(0xFF93C5FD)
                                          : const Color(0xFF1D4ED8))
                                      : (isDark
                                          ? NfColors.mint
                                          : NfColors.forest),
                                ),
                              ),
                              const SizedBox(height: 3),
                              SelectableText(
                                acc.formattedNumber,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'a.n. ${acc.accountHolder}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        NfPressScale(
                          onTap: () => _copyText(
                            acc.accountNumber,
                            'No. Rek ${acc.bankName}',
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isDark ? NfColors.forest : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? NfColors.mint.withValues(alpha: 0.4)
                                    : NfColors.hairlineLight,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.copy_rounded,
                                  size: 15,
                                  color: isDark ? NfColors.mint : NfColors.forest,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Salin',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color:
                                        isDark ? NfColors.mint : NfColors.forest,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Transfer tepat ${formatRupiah(amount)}, lalu kirim bukti bayar ke WhatsApp toko agar pesanan segera diproses.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (widget.shopVm != null) ...[
                NfPrimaryButton(
                  label: 'Upload Bukti Bayar Sekarang',
                  isLoading: _uploading,
                  onPressed: _uploadProofDirect,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _confirmViaWa,
                  icon: const Icon(Icons.chat_rounded, size: 17),
                  label: const Text('Atau Konfirmasi via WhatsApp'),
                ),
              ] else
                NfPrimaryButton(
                  label: 'Kirim Bukti Bayar via WhatsApp',
                  onPressed: _confirmViaWa,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
