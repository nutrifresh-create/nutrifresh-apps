import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Nota / Resi Digital resmi NutriFresh yang terhubung langsung ke RPC `nf_get_public_receipt`
/// (menampilkan ID Transaksi Kasir, Stempel LUNAS/VOID, Kasir, Poin, & Kembalian) + Simpan/Bagikan PNG.
class DigitalReceiptSheet extends StatefulWidget {
  const DigitalReceiptSheet({
    super.key,
    required this.order,
    required this.settings,
    this.shopVm,
  });

  final OnlineOrderSummary order;
  final StoreSettings settings;
  final ShopViewModel? shopVm;

  static Future<void> show(
    BuildContext context, {
    required OnlineOrderSummary order,
    required StoreSettings settings,
    ShopViewModel? shopVm,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => DigitalReceiptSheet(
        order: order,
        settings: settings,
        shopVm: shopVm,
      ),
    );
  }

  @override
  State<DigitalReceiptSheet> createState() => _DigitalReceiptSheetState();
}

class _DigitalReceiptSheetState extends State<DigitalReceiptSheet> {
  final GlobalKey _captureKey = GlobalKey();
  bool _sharing = false;
  bool _loadingOfficial = false;
  Map<String, dynamic> _official = const {};

  @override
  void initState() {
    super.initState();
    _loadOfficialReceipt();
  }

  Future<void> _loadOfficialReceipt() async {
    final vm = widget.shopVm;
    if (vm == null || widget.order.receiptToken.isEmpty) return;
    setState(() => _loadingOfficial = true);
    try {
      final res = await vm.fetchPublicReceipt(widget.order);
      if (!mounted) return;
      if (res.isNotEmpty) {
        setState(() => _official = res);
      }
    } catch (_) {
      // Tetap tampilkan ringkasan lokal bila jaringan sementara offline.
    } finally {
      if (mounted) setState(() => _loadingOfficial = false);
    }
  }

  Future<void> _sharePng() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    ui.Image? image;
    try {
      final ctx = _captureKey.currentContext;
      if (ctx == null) return;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      image = await boundary.toImage(pixelRatio: 2.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final bytes = data.buffer.asUint8List();
      final safeCode = widget.order.orderCode
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final tmp = File(
        '${Directory.systemTemp.path}/Resi_NutriFresh_$safeCode.png',
      );
      await tmp.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(tmp.path)],
        text: 'Resi Digital NutriFresh #${widget.order.orderCode}',
      );
    } catch (e) {
      if (mounted) {
        NfToast.show(context, 'Gagal membagikan resi: $e', isError: true);
      }
    } finally {
      image?.dispose();
      if (mounted) setState(() => _sharing = false);
    }
  }

  static int _asInt(dynamic v) =>
      v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : const Color(0xFFF3F5F2);

    // Ekstrak data nota kasir resmi bila sudah tersedia dari `nf_get_public_receipt`.
    final tx = _official['transaction'] is Map
        ? Map<String, dynamic>.from(_official['transaction'] as Map)
        : (_official['receipt'] is Map
            ? Map<String, dynamic>.from(_official['receipt'] as Map)
            : _official);
    final linkedTxId =
        '${tx['linkedTxId'] ?? tx['txId'] ?? tx['tx_id'] ?? _official['linkedTxId'] ?? ''}'
            .trim();
    final cashierName =
        '${tx['cashier'] ?? tx['cashierName'] ?? tx['cashier_name'] ?? ''}'
            .trim();
    final isVoid = tx['isVoid'] == true ||
        tx['is_void'] == true ||
        o.isCancelled;
    final isPaid = !isVoid &&
        (tx['isPaid'] == true ||
            tx['paid'] == true ||
            o.isCompleted ||
            linkedTxId.isNotEmpty);
    final cashPaid = _asInt(tx['cash'] ?? tx['cashPaid'] ?? tx['amountPaid']);
    final changeRp = _asInt(tx['change'] ?? tx['changeRp']);
    final ptsEarned = _asInt(tx['pointsEarned'] ?? tx['points_earned']);
    final ptsAfter = _asInt(tx['pointsAfter'] ?? tx['points_after']);
    final preDiscountSubtotal = o.total + o.discountRp;
    final formattedDate = NfTime.formatDateTime(o.createdAt);

    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.80,
          minChildSize: 0.55,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.receipt_long_rounded,
                      color: isDark ? NfColors.mint : NfColors.forest,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Resi Digital #${o.orderCode}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (_loadingOfficial)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: NfFruitMorphLoader(
                          size: 20,
                          strokeWidth: 1.8,
                          color: isDark ? NfColors.mint : NfColors.forest,
                        ),
                      ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SafeArea(
                  top: false,
                  child: ListView(
                    controller: scrollCtrl,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(18),
                    children: [
                      RepaintBoundary(
                        key: _captureKey,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Image.asset(
                                  'assets/images/logo.png',
                                  width: 48,
                                  height: 48,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'NUTRIFRESH',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: NfColors.forest,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.4,
                                ),
                              ),
                              Text(
                                widget.settings.shopAddress,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.black54,
                                  fontSize: 11,
                                ),
                              ),
                              if (isPaid || isVoid) ...[
                                const SizedBox(height: 10),
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isVoid
                                              ? NfColors.danger
                                              : NfColors.forest)
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: (isVoid
                                                ? NfColors.danger
                                                : NfColors.forest)
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      isVoid
                                          ? 'DIBATALKAN / VOID'
                                          : 'RESMI • LUNAS',
                                      style: TextStyle(
                                        color: isVoid
                                            ? NfColors.danger
                                            : NfColors.forest,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              const Divider(color: Colors.black12),
                              _RcRow('Kode Pesanan', '#${o.orderCode}'),
                              if (linkedTxId.isNotEmpty)
                                _RcRow('No. Nota Kasir', linkedTxId),
                              _RcRow('Status', o.status),
                              _RcRow('Metode', o.paymentMethod),
                              _RcRow('Pengiriman', o.deliveryMode),
                              if (cashierName.isNotEmpty)
                                _RcRow('Kasir', cashierName),
                              if (formattedDate.isNotEmpty)
                                _RcRow('Waktu', formattedDate),
                              const Divider(color: Colors.black12, height: 20),
                              for (final it in o.lineItems)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${it.qtyLabel} × ${it.name}',
                                          style: const TextStyle(
                                            color: Colors.black87,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatRupiah(it.subtotal),
                                        style: const TextStyle(
                                          color: Colors.black87,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const Divider(color: Colors.black12, height: 20),
                              _RcRow(
                                'Subtotal',
                                formatRupiah(preDiscountSubtotal),
                              ),
                              if (o.discountRp > 0)
                                _RcRow(
                                  'Diskon ${o.voucherCode}'.trim(),
                                  '-${formatRupiah(o.discountRp)}',
                                ),
                              if (o.shippingFee > 0)
                                _RcRow('Ongkir', formatRupiah(o.shippingFee)),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'TOTAL',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    formatRupiah(o.grandTotal),
                                    style: const TextStyle(
                                      color: NfColors.forest,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                              if (cashPaid > 0) ...[
                                const SizedBox(height: 6),
                                _RcRow('Dibayar', formatRupiah(cashPaid)),
                                if (changeRp > 0)
                                  _RcRow('Kembalian', formatRupiah(changeRp)),
                              ],
                              if (ptsEarned > 0 || ptsAfter > 0) ...[
                                const Divider(color: Colors.black12, height: 18),
                                if (ptsEarned > 0)
                                  _RcRow('Poin Didapat', '+$ptsEarned Poin'),
                                if (ptsAfter > 0)
                                  _RcRow('Saldo Poin', '$ptsAfter Poin'),
                              ],
                              const SizedBox(height: 14),
                              const Text(
                                'Terima kasih telah berbelanja buah segar di NutriFresh!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.black45,
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: o.orderCode),
                                );
                                NfMotion.success();
                                NfToast.show(
                                  context,
                                  'Kode pesanan disalin.',
                                  isSuccess: true,
                                );
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('Salin Kode'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: NfPrimaryButton(
                              label: 'Simpan / Bagikan',
                              height: 44,
                              accentColor: NfColors.forest,
                              isLoading: _sharing,
                              onPressed: _sharePng,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RcRow extends StatelessWidget {
  const _RcRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.black54, fontSize: 11.5),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
