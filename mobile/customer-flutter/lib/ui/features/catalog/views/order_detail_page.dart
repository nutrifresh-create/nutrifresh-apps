import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'order_payment_sheet.dart';

/// Halaman Detail & Lacak Pesanan lengkap (Tahap 3 — selaras `web/index.html`):
/// - Progress stepper 5 langkah (`Diterima → Ditimbang → Konfirmasi → Diantar/Siap → Selesai`).
/// - Foto hasil timbangan, bukti bayar, & bukti pengantaran dengan lightbox zoom.
/// - Rincian lengkap item, ongkir, catatan kasir, & nama kurir.
/// - **Live Chat Pesanan** terhubung langsung ke RPC `nf_customer_send_order_chat`.
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage({
    super.key,
    required this.orderCode,
    required this.shopVm,
    required this.mood,
    this.memberPhone = '',
    this.senderName = '',
  });

  final String orderCode;
  final ShopViewModel shopVm;
  final NfCategoryMood mood;
  final String memberPhone;
  final String senderName;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  final _chatCtrl = TextEditingController();
  bool _sending = false;
  bool _approving = false;

  @override
  void dispose() {
    _chatCtrl.dispose();
    super.dispose();
  }

  OnlineOrderSummary? _findOrder() {
    for (final o in widget.shopVm.orders) {
      if (o.orderCode == widget.orderCode) return o;
    }
    return null;
  }

  Future<void> _sendChat(OnlineOrderSummary ord) async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.shopVm.sendOrderChat(
        order: ord,
        message: text,
        senderName: widget.senderName,
      );
      if (!mounted) return;
      _chatCtrl.clear();
      NfMotion.tap();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengirim pesan: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _approveCod(OnlineOrderSummary ord) async {
    setState(() => _approving = true);
    try {
      await widget.shopVm.approveCodOrder(ord, phone: widget.memberPhone);
      if (!mounted) return;
      NfMotion.success();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pesanan disetujui! Toko segera menyiapkan buah Anda.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyetujui: $e')),
      );
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  void _openLightbox(String url, String title) {
    NfMotion.light();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            title: Text(title, style: const TextStyle(fontSize: 15)),
          ),
          body: Center(
            child: InteractiveViewer(
              maxScale: 4.0,
              child: NfFruitImage(
                url: url,
                fit: BoxFit.contain,
                placeholderColor: Colors.transparent,
                accentColor: Colors.white,
                loaderSize: 40,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final solidAccent = widget.mood.accent;
    final accent = isDark ? NfColors.mint : solidAccent;

    return ListenableBuilder(
      listenable: widget.shopVm,
      builder: (context, _) {
        final ord = _findOrder();
        if (ord == null) {
          return Scaffold(
            appBar: AppBar(title: Text('#${widget.orderCode}')),
            body: const Center(child: Text('Pesanan tidak ditemukan.')),
          );
        }

        final steps = ord.deliveryMode == 'Ambil di Toko'
            ? const ['Diterima', 'Ditimbang', 'Konfirmasi', 'Siap', 'Selesai']
            : const ['Diterima', 'Ditimbang', 'Konfirmasi', 'Diantar', 'Selesai'];
        final activeStep = ord.isCancelled ? -1 : ord.progressStepIndex;

        final photos = <(String, String)>[
          if (ord.weighPhotoUrl.startsWith('http'))
            ('Foto Timbangan', ord.weighPhotoUrl),
          if (ord.paymentProofUrl.startsWith('http'))
            ('Bukti Bayar', ord.paymentProofUrl),
          if (ord.deliveryProofUrl.startsWith('http'))
            ('Bukti Pengantaran', ord.deliveryProofUrl),
        ];

        return Scaffold(
          backgroundColor: isDark ? NfColors.obsidian : NfColors.ivory,
          appBar: AppBar(
            title: Text('Pesanan #${ord.orderCode}'),
            actions: [
              IconButton(
                tooltip: 'Segarkan',
                onPressed: () =>
                    widget.shopVm.refreshOrders(phone: widget.memberPhone),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: solidAccent,
                  onRefresh: () =>
                      widget.shopVm.refreshOrders(phone: widget.memberPhone),
                  child: ListView(
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    children: [
                      // 1. Kartu status + stepper progres 5 langkah
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    ord.status,
                                    style: TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                      color: ord.isCancelled
                                          ? NfColors.danger
                                          : accent,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: solidAccent.withValues(
                                      alpha: isDark ? 0.25 : 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    ord.deliveryMode,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (!ord.isCancelled) ...[
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  for (var i = 0; i < steps.length; i++) ...[
                                    if (i > 0)
                                      Expanded(
                                        child: AnimatedContainer(
                                          duration: NfMotion.medium,
                                          height: 3,
                                          color: i <= activeStep
                                              ? solidAccent
                                              : (isDark
                                                  ? Colors.white.withValues(
                                                      alpha: 0.12,
                                                    )
                                                  : Colors.black.withValues(
                                                      alpha: 0.10,
                                                    )),
                                        ),
                                      ),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AnimatedContainer(
                                          duration: NfMotion.medium,
                                          width: 18,
                                          height: 18,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: i <= activeStep
                                                ? solidAccent
                                                : (isDark
                                                    ? NfColors.elevatedDark
                                                    : const Color(0xFFE5E7EB)),
                                          ),
                                          child: i <= activeStep
                                              ? const Icon(
                                                  Icons.check_rounded,
                                                  size: 11,
                                                  color: Colors.white,
                                                )
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  for (var i = 0; i < steps.length; i++)
                                    Text(
                                      steps[i],
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: i <= activeStep
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: i <= activeStep
                                            ? accent
                                            : (isDark
                                                ? NfColors.mutedDark
                                                : NfColors.mutedLight),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (ord.courierName.isNotEmpty) ...[
                              const Divider(height: 22),
                              Row(
                                children: [
                                  Icon(
                                    Icons.delivery_dining_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Kurir: ${ord.courierName}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (ord.address.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.location_on_outlined,
                                    size: 16,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      ord.address,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (ord.cashierNote.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: NfColors.amber
                                      .withValues(alpha: isDark ? 0.16 : 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Catatan Toko: ${ord.cashierNote}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                            if (ord.needsPayment) ...[
                              const SizedBox(height: 14),
                              NfPrimaryButton(
                                label: ord.isCod
                                    ? 'Setuju & ${ord.deliveryMode == 'Ambil di Toko' ? 'Siapkan di Toko' : 'Kirim (COD)'}'
                                    : 'Bayar Sekarang (${formatRupiah(ord.grandTotal)})',
                                height: 46,
                                accentColor: ord.isCod
                                    ? solidAccent
                                    : const Color(0xFFB45309),
                                isLoading: _approving,
                                onPressed: () => ord.isCod
                                    ? _approveCod(ord)
                                    : OrderPaymentSheet.show(
                                        context,
                                        order: ord,
                                        settings: widget.shopVm.settings,
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // 2. Foto Timbangan & Bukti
                      if (photos.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Foto Timbangan & Bukti',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 118,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: photos.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, i) {
                              final (label, url) = photos[i];
                              return NfPressScale(
                                onTap: () => _openLightbox(url, label),
                                child: SizedBox(
                                  width: 132,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        NfFruitImage(
                                          url: url,
                                          fit: BoxFit.cover,
                                          accentColor: solidAccent,
                                          loaderSize: 24,
                                        ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 5,
                                            ),
                                            color: Colors.black
                                                .withValues(alpha: 0.56),
                                            child: Text(
                                              label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],

                      // 3. Rincian item & total
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rincian Belanja (${ord.itemCount} item)',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            for (final it in ord.lineItems)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${it.qtyLabel} × ${it.name}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (it.note.isNotEmpty)
                                            Text(
                                              it.note,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isDark
                                                    ? NfColors.mutedDark
                                                    : NfColors.mutedLight,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      formatRupiah(it.subtotal),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const Divider(height: 16),
                            _TotalRow(
                              label: 'Subtotal Produk',
                              value: formatRupiah(ord.total),
                              isDark: isDark,
                            ),
                            if (ord.shippingFee > 0) ...[
                              const SizedBox(height: 4),
                              _TotalRow(
                                label: 'Ongkos Kirim',
                                value: formatRupiah(ord.shippingFee),
                                isDark: isDark,
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  ord.needsPayment
                                      ? 'Total Final'
                                      : 'Total (${ord.paymentMethod})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  formatRupiah(ord.grandTotal),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // 4. Live Chat Toko / Kasir
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chat Toko (${ord.orderChat.length})',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            if (ord.orderChat.isEmpty)
                              Text(
                                'Ada pertanyaan soal timbangan, kematangan buah, atau pengantaran? Kirim pesan langsung ke kasir.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              )
                            else
                              for (final m in ord.orderChat)
                                Align(
                                  alignment: m.isCustomer
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 7),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          MediaQuery.sizeOf(context).width *
                                              0.70,
                                    ),
                                    decoration: BoxDecoration(
                                      color: m.isCustomer
                                          ? solidAccent
                                          : (isDark
                                              ? NfColors.elevatedDark
                                              : const Color(0xFFF1F5F9)),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (!m.isCustomer)
                                          Text(
                                            m.name,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: accent,
                                            ),
                                          ),
                                        Text(
                                          m.text,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: m.isCustomer
                                                ? Colors.white
                                                : (isDark
                                                    ? Colors.white
                                                    : NfColors.inkLight),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Input kirim chat pesanan
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _chatCtrl,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendChat(ord),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Tulis pesan ke toko...',
                            filled: true,
                            fillColor: isDark
                                ? NfColors.elevatedDark
                                : NfColors.ivory,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(99),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: solidAccent,
                            padding: EdgeInsets.zero,
                            shape: const CircleBorder(),
                          ),
                          onPressed: _sending ? null : () => _sendChat(ord),
                          child: _sending
                              ? const NfFruitMorphLoader(
                                  size: 20,
                                  strokeWidth: 1.8,
                                  color: Colors.white,
                                )
                              : const Icon(Icons.send_rounded, size: 19),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    required this.isDark,
  });

  final String label;
  final String value;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
        ),
        Text(
          value,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
