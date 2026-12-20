import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';

/// Bottom sheet pembayaran yang HANYA muncul saat pesanan selesai ditimbang ("Bayar Sekarang"):
/// - QRIS Dinamis menampilkan **HANYA 1 QRIS yang aktif di pengaturan POS** (tanpa toggle Mandiri/BRI!).
/// - Transfer Bank menampilkan **2 rekening resmi NutriFresh** dari foto toko dengan tombol salin cepat.
class OrderPaymentSheet extends StatefulWidget {
  const OrderPaymentSheet({
    super.key,
    required this.order,
    required this.settings,
  });

  final OnlineOrderSummary order;
  final StoreSettings settings;

  static Future<void> show(
    BuildContext context, {
    required OnlineOrderSummary order,
    required StoreSettings settings,
  }) {
    NfMotion.light();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.50),
      builder: (_) => OrderPaymentSheet(order: order, settings: settings),
    );
  }

  @override
  State<OrderPaymentSheet> createState() => _OrderPaymentSheetState();
}

class _OrderPaymentSheetState extends State<OrderPaymentSheet> {
  late String _tab; // 'qris' | 'transfer'

  @override
  void initState() {
    super.initState();
    _tab = widget.order.paymentMethod.toLowerCase().contains('transfer')
        ? 'transfer'
        : 'qris';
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
              // Pilih tampilan QRIS (sesuai setting POS) atau Transfer Rekening
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    for (final entry in const [
                      ('qris', 'QRIS Dinamis'),
                      ('transfer', 'Transfer Bank'),
                    ])
                      Expanded(
                        child: NfPressScale(
                          onTap: () => setState(() => _tab = entry.$1),
                          child: AnimatedContainer(
                            duration: NfMotion.fast,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _tab == entry.$1
                                  ? (isDark ? NfColors.forest : Colors.white)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              entry.$2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _tab == entry.$1
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: _tab == entry.$1
                                    ? (isDark ? Colors.white : NfColors.forest)
                                    : (isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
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
