import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Nota / Resi Digital resmi NutriFresh yang terhubung langsung ke RPC `nf_get_public_receipt`
/// (mendukung Nota Kasir POS `TRX-*` maupun Pesanan Online `NF-*`, lengkap item, diskon,
/// stempel LUNAS/VOID, kasir, poin, & kembalian) + Simpan/Bagikan PNG.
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
      await nfSharePngBytes(
        bytes,
        fileName: 'Resi_NutriFresh_$safeCode.png',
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
      v is num ? v.round() : int.tryParse('${v ?? ''}'.replaceAll(RegExp(r'[^0-9-]'), '')) ?? 0;

  static double _asDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '.')) ?? 0;

  static String _asStr(dynamic v) => v == null ? '' : '$v'.trim();

  static String _formatOfficialQty(double qty, String unit) {
    final u = unit.trim().toLowerCase();
    if (u == 'gram' || u == 'gr' || u == 'g') {
      if (qty >= 1000) {
        final kg = qty / 1000.0;
        final txt = (kg - kg.round()).abs() < 0.005
            ? '${kg.round()}'
            : kg.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '').replaceAll('.', ',');
        return '$txt Kg';
      }
      return '${qty.round()} gr';
    }
    final qTxt = (qty - qty.round()).abs() < 0.005
        ? '${qty.round()}'
        : qty.toStringAsFixed(1).replaceAll('.', ',');
    return unit.trim().isEmpty ? qTxt : '$qTxt ${unit.trim()}';
  }

  List<({String qtyLabel, String name, int subtotal, String note})> _resolveItems(
    Map<String, dynamic> tx,
    OnlineOrderSummary o,
  ) {
    final rawList = tx['items'];
    if (rawList is List && rawList.isNotEmpty) {
      final parsed = <({String qtyLabel, String name, int subtotal, String note})>[];
      for (final entry in rawList) {
        if (entry is! Map) continue;
        final m = Map<String, dynamic>.from(entry);
        final name = _asStr(m['name'] ?? m['title'] ?? m['productName']);
        if (name.isEmpty) continue;
        final qty = _asDouble(m['qty'] ?? m['quantity'] ?? 1);
        final unit = _asStr(m['unit']);
        final sub = _asInt(m['subtotal'] ?? m['total'] ?? m['lineTotal']);
        final note = _asStr(m['itemNote'] ?? m['note']);
        parsed.add((
          qtyLabel: _formatOfficialQty(qty > 0 ? qty : 1, unit),
          name: name,
          subtotal: sub,
          note: note,
        ));
      }
      if (parsed.isNotEmpty) return parsed;
    }
    return [
      for (final it in o.lineItems)
        (qtyLabel: it.qtyLabel, name: it.name, subtotal: it.subtotal, note: ''),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : const Color(0xFFF3F5F2);

    final officialNotFound = _official.isNotEmpty && _official['ok'] == false;
    final officialErrorReason = _asStr(_official['reason']);
    final kind = _asStr(_official['kind']); // 'transaction' | 'online_order'

    final storeMap = _official['store'] is Map
        ? Map<String, dynamic>.from(_official['store'] as Map)
        : const <String, dynamic>{};

    // Ekstrak data nota kasir resmi bila sudah tersedia dari `nf_get_public_receipt`.
    final tx = _official['transaction'] is Map
        ? Map<String, dynamic>.from(_official['transaction'] as Map)
        : (_official['receipt'] is Map
            ? Map<String, dynamic>.from(_official['receipt'] as Map)
            : _official);

    final officialId = _asStr(tx['id']);
    final displayCode = officialId.isNotEmpty ? officialId : o.orderCode;
    final linkedTxId = _asStr(
      tx['linkedTxId'] ?? tx['txId'] ?? tx['tx_id'] ?? _official['linkedTxId'],
    );
    final cashierName = _asStr(tx['cashier'] ?? tx['cashierName'] ?? tx['cashier_name']);
    final customerName = _asStr(tx['customerName'] ?? tx['customer_name']);

    final rawTxStatus = _asStr(tx['status'] ?? tx['orderStatus']);
    final rawStatusLow = rawTxStatus.toLowerCase();
    final isVoid = tx['isVoid'] == true ||
        tx['is_void'] == true ||
        rawStatusLow == 'cancelled' ||
        rawStatusLow == 'void' ||
        rawStatusLow.contains('batal') ||
        o.isCancelled;
    final isPaid = !isVoid &&
        (tx['isPaid'] == true ||
            tx['paid'] == true ||
            rawStatusLow == 'success' ||
            rawStatusLow == 'lunas' ||
            kind == 'transaction' ||
            o.isCompleted ||
            linkedTxId.isNotEmpty);

    final displayStatus = isVoid
        ? 'Dibatalkan / VOID'
        : (rawStatusLow == 'success'
            ? 'Lunas'
            : (rawTxStatus.isNotEmpty
                ? rawTxStatus
                : (o.status.isNotEmpty ? o.status : (isPaid ? 'Lunas' : 'Diproses'))));

    final paymentMethod = _asStr(tx['paymentMethod'] ?? tx['payment_method']).isNotEmpty
        ? _asStr(tx['paymentMethod'] ?? tx['payment_method'])
        : (o.paymentMethod.isNotEmpty ? o.paymentMethod : (kind == 'transaction' ? 'Tunai' : ''));

    final deliveryMode = _asStr(tx['deliveryMode'] ?? tx['delivery_mode']).isNotEmpty
        ? _asStr(tx['deliveryMode'] ?? tx['delivery_mode'])
        : (o.deliveryMode.isNotEmpty
            ? o.deliveryMode
            : (kind == 'transaction' ? 'Belanja di Toko' : ''));

    final items = _resolveItems(tx, o);
    final itemsSum = items.fold<int>(0, (s, e) => s + e.subtotal);

    final officialTotal = _asInt(
      tx['total'] ?? tx['finalTotal'] ?? tx['estimatedTotal'],
    );
    final officialDiscount = _asInt(tx['totalDiscount'] ?? tx['discountRp']);
    final effectiveDiscount = officialDiscount > 0 ? officialDiscount : o.discountRp;
    final effectiveShipping = _asInt(tx['shippingFee']) > 0
        ? _asInt(tx['shippingFee'])
        : o.shippingFee;
    final effectiveTotal = officialTotal > 0
        ? officialTotal
        : (o.grandTotal > 0 ? o.grandTotal : (itemsSum - effectiveDiscount + effectiveShipping).clamp(0, 999999999));

    final explicitSubtotal = _asInt(tx['subtotalItems'] ?? tx['subtotal']);
    final effectiveSubtotal = explicitSubtotal > 0
        ? explicitSubtotal
        : (itemsSum > 0
            ? itemsSum
            : (effectiveTotal + effectiveDiscount - effectiveShipping).clamp(0, 999999999));

    final cashPaid = _asInt(tx['cash'] ?? tx['cashPaid'] ?? tx['amountPaid']);
    final changeRp = _asInt(tx['change'] ?? tx['changeRp']);
    final ptsEarned = _asInt(tx['pointsEarned'] ?? tx['points_earned']);
    final ptsAfter = _asInt(tx['pointsAfter'] ?? tx['points_after']);

    final rawDate = _asStr(tx['date'] ?? tx['createdAt']).isNotEmpty
        ? _asStr(tx['date'] ?? tx['createdAt'])
        : o.createdAt;
    final formattedDate = NfTime.formatDateTime(rawDate);

    final shopAddress = _asStr(storeMap['shopAddress']).isNotEmpty
        ? _asStr(storeMap['shopAddress'])
        : widget.settings.shopAddress;
    final footerText = _asStr(storeMap['receiptFooterText']).isNotEmpty
        ? _asStr(storeMap['receiptFooterText'])
        : 'Terima kasih telah berbelanja buah segar di NutriFresh!';

    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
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
                        'Resi Digital #$displayCode',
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
                      if (officialNotFound) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: NfColors.danger.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: NfColors.danger.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: NfColors.danger,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  officialErrorReason.isNotEmpty
                                      ? officialErrorReason
                                      : 'Resi tidak ditemukan atau tautan keamanan tidak cocok.',
                                  style: const TextStyle(
                                    color: NfColors.danger,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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
                              if (shopAddress.isNotEmpty)
                                Text(
                                  shopAddress,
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
                              _RcRow(
                                kind == 'transaction' ? 'No. Nota' : 'Kode Pesanan',
                                '#$displayCode',
                              ),
                              if (linkedTxId.isNotEmpty && linkedTxId != displayCode)
                                _RcRow('No. Nota Kasir', linkedTxId),
                              if (customerName.isNotEmpty)
                                _RcRow('Pelanggan', customerName),
                              _RcRow('Status', displayStatus),
                              if (paymentMethod.isNotEmpty)
                                _RcRow('Metode', paymentMethod),
                              if (deliveryMode.isNotEmpty)
                                _RcRow('Layanan', deliveryMode),
                              if (cashierName.isNotEmpty)
                                _RcRow('Kasir', cashierName),
                              if (formattedDate.isNotEmpty)
                                _RcRow('Waktu', formattedDate),
                              const Divider(color: Colors.black12, height: 20),
                              if (_loadingOfficial && items.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 14),
                                  child: Center(
                                    child: NfFruitMorphLoader(
                                      size: 26,
                                      color: NfColors.forest,
                                      label: 'Memuat rincian nota resmi...',
                                    ),
                                  ),
                                )
                              else
                                for (final it in items)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 7),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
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
                                        if (it.note.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              '* ${it.note}',
                                              style: const TextStyle(
                                                color: Colors.black45,
                                                fontSize: 10.5,
                                                fontStyle: FontStyle.italic,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              const Divider(color: Colors.black12, height: 20),
                              _RcRow(
                                'Subtotal',
                                formatRupiah(effectiveSubtotal),
                              ),
                              if (effectiveDiscount > 0)
                                _RcRow(
                                  'Diskon ${o.voucherCode}'.trim(),
                                  '-${formatRupiah(effectiveDiscount)}',
                                ),
                              if (effectiveShipping > 0)
                                _RcRow('Ongkir', formatRupiah(effectiveShipping)),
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
                                    formatRupiah(effectiveTotal),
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
                              Text(
                                footerText,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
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
                                  ClipboardData(text: displayCode),
                                );
                                NfMotion.success();
                                NfToast.show(
                                  context,
                                  'Kode resi disalin.',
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
