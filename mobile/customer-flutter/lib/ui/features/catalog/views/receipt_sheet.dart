import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';

/// Nota / Resi Digital resmi NutriFresh dengan fitur **Bagikan / Simpan PNG** (`RepaintBoundary` + `share_plus`).
class DigitalReceiptSheet extends StatefulWidget {
  const DigitalReceiptSheet({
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
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => DigitalReceiptSheet(order: order, settings: settings),
    );
  }

  @override
  State<DigitalReceiptSheet> createState() => _DigitalReceiptSheetState();
}

class _DigitalReceiptSheetState extends State<DigitalReceiptSheet> {
  final GlobalKey _captureKey = GlobalKey();
  bool _sharing = false;

  Future<void> _sharePng() async {
    setState(() => _sharing = true);
    try {
      final ctx = _captureKey.currentContext;
      if (ctx == null) return;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final bytes = data.buffer.asUint8List();
      final tmp = File(
        '${Directory.systemTemp.path}/Resi_NutriFresh_${widget.order.orderCode}.png',
      );
      await tmp.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(tmp.path)],
        text: 'Resi Digital NutriFresh #${widget.order.orderCode}',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membagikan resi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : const Color(0xFFF3F5F2);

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
                    const Icon(Icons.receipt_long_rounded, color: NfColors.forest),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Resi Digital #${o.orderCode}',
                        style: Theme.of(context).textTheme.titleLarge,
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
                            const SizedBox(height: 10),
                            const Divider(color: Colors.black12),
                            _RcRow('Kode', '#${o.orderCode}'),
                            _RcRow('Status', o.status),
                            _RcRow('Metode', o.paymentMethod),
                            _RcRow('Pengiriman', o.deliveryMode),
                            if (o.createdAt.isNotEmpty)
                              _RcRow(
                                'Tanggal',
                                o.createdAt.replaceFirst('T', ' ').substring(
                                      0,
                                      o.createdAt.length >= 16 ? 16 : o.createdAt.length,
                                    ),
                              ),
                            const Divider(color: Colors.black12, height: 20),
                            for (final it in o.lineItems)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                            _RcRow('Subtotal', formatRupiah(o.total)),
                            if (o.discountRp > 0)
                              _RcRow(
                                'Diskon ${o.voucherCode}',
                                '-${formatRupiah(o.discountRp)}',
                              ),
                            if (o.shippingFee > 0)
                              _RcRow('Ongkir', formatRupiah(o.shippingFee)),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Kode pesanan disalin.'),
                                ),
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
