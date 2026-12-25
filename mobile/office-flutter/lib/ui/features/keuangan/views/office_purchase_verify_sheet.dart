import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/office_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';

/// Modal **Verifikasi Kulakan Staf di NutriFresh Office** (Khusus Strict Owner):
/// - Menampilkan foto timbangan/nota (*tap to zoom*) agar Owner bisa mengecek berat krat.
/// - Koreksi **Tare / Potongan Krat (Kg)** dengan preset cepat (`0`, `0.7`, `1.2`, `1.5`) ->
///   selisihnya langsung memotong stok bersih **tanpa** masuk laporan Waste.
/// - Input Harga Beli (**Per Satuan** atau **Total Rp**), tampilkan perbandingan
///   **HPP Batch Baru vs HPP Rata-Rata**, sekaligus **ubah Harga Jual & cek Margin %** di baris yang sama.
/// - Pelunasan sisa tagihan (otomatis dikurangi Cash Laci staf bila ada): **Lunas TF Owner**,
///   **Catat Tempo**, atau **Split TF + Tempo**.
class OfficePurchaseVerifySheet extends StatefulWidget {
  const OfficePurchaseVerifySheet({
    super.key,
    required this.vm,
    required this.purchase,
  });

  final OfficeViewModel vm;
  final OfficePurchase purchase;

  static Future<bool?> show(
    BuildContext context, {
    required OfficeViewModel vm,
    required OfficePurchase purchase,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => OfficePurchaseVerifySheet(vm: vm, purchase: purchase),
      );

  @override
  State<OfficePurchaseVerifySheet> createState() => _OfficePurchaseVerifySheetState();
}

class _OfficePurchaseVerifySheetState extends State<OfficePurchaseVerifySheet> {
  final List<TextEditingController> _tareCtrls = [];
  final List<TextEditingController> _priceCtrls = [];
  final List<TextEditingController> _sellCtrls = [];
  final List<bool> _byTotal = [];
  String _settleMode = 'tf'; // 'tf' | 'tempo' | 'split'
  bool _recordCashbook = true;
  final _tfCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  bool _saving = false;

  static double _parseDec(String s) {
    final clean = s.trim().replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    return double.tryParse(clean) ?? 0.0;
  }

  OfficePosProduct? _findProduct(String id) {
    for (final p in widget.vm.posInventory) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    for (final it in widget.purchase.effectiveItems) {
      final isGram = it.unit.toLowerCase() == 'gram';
      final initTare = isGram ? (it.tareBaseQty / 1000.0) : 0.0;
      _tareCtrls.add(
        TextEditingController(
          text: initTare == 0
              ? '0'
              : initTare.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), ''),
        ),
      );
      final prod = _findProduct(it.productId);
      _priceCtrls.add(
        TextEditingController(
          text: (prod != null && prod.cost > 0) ? formatIntThousands(prod.cost) : '',
        ),
      );
      _sellCtrls.add(
        TextEditingController(
          text: (prod != null && prod.price > 0) ? formatIntThousands(prod.price) : '',
        ),
      );
      _byTotal.add(false);
    }
    final defDue = DateTime.now().add(const Duration(days: 7));
    _dueCtrl.text =
        '${defDue.year}-${defDue.month.toString().padLeft(2, '0')}-${defDue.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    for (final c in _tareCtrls) {
      c.dispose();
    }
    for (final c in _priceCtrls) {
      c.dispose();
    }
    for (final c in _sellCtrls) {
      c.dispose();
    }
    _tfCtrl.dispose();
    _dueCtrl.dispose();
    super.dispose();
  }

  double _netBaseAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    if (it.unit.toLowerCase() != 'gram') return it.baseQty;
    final gross = it.effectiveGrossBaseQty;
    final tareBase = (_parseDec(_tareCtrls[i].text).clamp(0.0, 999999.0) * 1000.0);
    return (gross - tareBase - it.rejectBaseQty).clamp(0.0, 99999999.0);
  }

  int _subtotalAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    final entered = parseFormattedInt(_priceCtrls[i].text);
    if (entered <= 0) return 0;
    if (_byTotal[i]) return entered;
    final qtyUnit = _netBaseAt(i) / unitDivisor(it.unit);
    return (qtyUnit * entered).round();
  }

  double _unitCostAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    final qtyUnit = _netBaseAt(i) / unitDivisor(it.unit);
    if (qtyUnit <= 0) return 0;
    if (!_byTotal[i]) return parseFormattedInt(_priceCtrls[i].text).toDouble();
    return _subtotalAt(i) / qtyUnit;
  }

  int get _grandTotal {
    var s = 0;
    for (var i = 0; i < widget.purchase.effectiveItems.length; i++) {
      s += _subtotalAt(i);
    }
    return s;
  }

  void _openZoom(String url, String title) {
    if (url.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.network(url, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    final items = widget.purchase.effectiveItems;
    final updated = <OfficePurchaseItem>[];
    final sellUpdates = <String, int>{};

    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final isGram = it.unit.toLowerCase() == 'gram';
      final net = _netBaseAt(i);
      if (net <= 0) {
        OfficeToast.show(context, 'Berat/qty bersih ${it.productName} harus > 0.', isWarning: true);
        return;
      }
      final sub = _subtotalAt(i);
      final uc = _unitCostAt(i);
      if (sub <= 0) {
        OfficeToast.show(context, 'Isi harga beli ${it.productName} terlebih dahulu.', isWarning: true);
        return;
      }
      final tareBase = isGram ? (_parseDec(_tareCtrls[i].text).clamp(0.0, 999999.0) * 1000.0) : 0.0;
      updated.add(
        it.copyWith(
          baseQty: net,
          tareBaseQty: tareBase,
          unitCost: uc,
          subtotal: sub,
          includesCrate: false,
          detailNote: isGram && tareBase > 0
              ? 'Tare ${formatQtyUnit(tareBase, it.unit)} (Verifikasi Office)'
              : 'Verifikasi Office',
        ),
      );
      final newSell = parseFormattedInt(_sellCtrls[i].text);
      if (newSell > 0) sellUpdates[it.productId] = newSell;
    }

    final tot = updated.fold<int>(0, (s, e) => s + e.subtotal);
    final rem = (tot - widget.purchase.cashFromDrawer).clamp(0, tot);
    final tfVal = _settleMode == 'tf'
        ? rem
        : (_settleMode == 'tempo' ? 0 : parseFormattedInt(_tfCtrl.text).clamp(0, rem));

    setState(() => _saving = true);
    try {
      await widget.vm.verifyPendingPurchase(
        purchase: widget.purchase,
        updatedItems: updated,
        sellingPriceUpdates: sellUpdates,
        transferByOwner: tfVal,
        dueDate: _dueCtrl.text,
        recordCashbookForTransfer: _recordCashbook,
      );
      if (!mounted) return;
      NfMotion.success();
      OfficeToast.show(
        context,
        'Kulakan ${widget.purchase.supplierName} terverifikasi! HPP & Harga Jual otomatis sinkron ke POS.',
        isSuccess: true,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final pur = widget.purchase;
    final tot = _grandTotal;
    final rem = (tot - pur.cashFromDrawer).clamp(0, tot);
    final tfVal = _settleMode == 'tf'
        ? rem
        : (_settleMode == 'tempo' ? 0 : parseFormattedInt(_tfCtrl.text).clamp(0, rem));
    final tempoVal = (rem - tfVal).clamp(0, rem);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.62,
      builder: (_, sc) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Column(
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
                const SizedBox(height: 8),
                Row(
                  children: [
                    const OfficeSquircleIcon(
                      icon: Icons.price_check_rounded,
                      color: Color(0xFFD97706),
                      size: 38,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verifikasi Kulakan • ${pur.supplierName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Diterima ${pur.staffName} • ${formatDateTimeStrId(pur.dateIso)}${pur.invoiceNo != '-' ? ' • ${pur.invoiceNo}' : ''}',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              controller: sc,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                if (pur.invoicePhotoUrl.isNotEmpty ||
                    pur.paymentProofUrl.isNotEmpty ||
                    pur.rejectPhotoUrl.isNotEmpty) ...[
                  if (pur.invoicePhotoUrl.isNotEmpty)
                    InkWell(
                      onTap: () => _openZoom(pur.invoicePhotoUrl, 'Foto Timbangan / Surat Jalan'),
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.network(
                              pur.invoicePhotoUrl,
                              height: 175,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.zoom_in_rounded, color: Colors.white, size: 14),
                                  SizedBox(width: 4),
                                  Text(
                                    'Ketuk untuk Perbesar Foto Timbangan',
                                    style: TextStyle(color: Colors.white, fontSize: 10.4, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (pur.paymentProofUrl.isNotEmpty || pur.rejectPhotoUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (pur.paymentProofUrl.isNotEmpty)
                          OfficePillChip(
                            label: 'Lihat Bukti Bayar',
                            icon: Icons.receipt_rounded,
                            selected: false,
                            compact: true,
                            color: const Color(0xFF0284C7),
                            onTap: () => _openZoom(pur.paymentProofUrl, 'Bukti Pembayaran'),
                          ),
                        if (pur.rejectPhotoUrl.isNotEmpty)
                          OfficePillChip(
                            label: 'Lihat Foto Rijek',
                            icon: Icons.report_problem_rounded,
                            selected: false,
                            compact: true,
                            color: NfColors.danger,
                            onTap: () => _openZoom(pur.rejectPhotoUrl, 'Foto Buah Rijek'),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                ],

                if (pur.rejectNote.isNotEmpty) ...[
                  OfficeCard(
                    padding: const EdgeInsets.all(10),
                    radius: 12,
                    tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.08),
                    child: Text(
                      'Catatan Staf: ${pur.rejectNote}',
                      style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                for (var i = 0; i < pur.effectiveItems.length; i++)
                  Builder(
                    builder: (_) {
                      final it = pur.effectiveItems[i];
                      final isGram = it.unit.toLowerCase() == 'gram';
                      final unitLbl = it.priceUnitLabel;
                      final net = _netBaseAt(i);
                      final delta = net - it.baseQty;
                      final uc = _unitCostAt(i);
                      final prod = _findProduct(it.productId);
                      final avgCost = prod != null && uc > 0
                          ? OfficePurchase.computeMovingAverageCost(
                              currentStockBase: prod.stock + delta,
                              oldUnitCost: prod.cost.toDouble(),
                              incomingBaseQty: net,
                              incomingUnitCost: uc,
                              unit: it.unit,
                            )
                          : uc;
                      final sell = parseFormattedInt(_sellCtrls[i].text);
                      final marginPct = (sell > 0 && uc > 0)
                          ? (((sell - uc) / sell) * 100).toStringAsFixed(0)
                          : null;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: OfficeCard(
                          padding: const EdgeInsets.all(12),
                          radius: 16,
                          borderColor: it.includesCrate
                              ? const Color(0xFFD97706).withValues(alpha: 0.55)
                              : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      it.productName,
                                      style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  OfficeStatusBadge(
                                    label: 'Netto ${formatQtyUnit(net, it.unit)}',
                                    color: const Color(0xFF0F766E),
                                    compact: true,
                                  ),
                                ],
                              ),
                              if (isGram) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Bruto Timbang: ${formatQtyUnit(it.effectiveGrossBaseQty, it.unit)}${it.includesCrate ? " • ⚠️ Staf tandai masih dengan krat!" : ""}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: it.includesCrate ? const Color(0xFFB45309) : muted,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _tareCtrls[i],
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setState(() {}),
                                        decoration: const InputDecoration(
                                          labelText: 'Potongan Krat / Tare (Kg)',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    for (final pr in const [0.0, 0.7, 1.2, 1.5])
                                      Padding(
                                        padding: const EdgeInsets.only(left: 4),
                                        child: OfficePillChip(
                                          label: pr == 0 ? '0' : '$pr',
                                          selected: (_parseDec(_tareCtrls[i].text) - pr).abs() < 0.01,
                                          compact: true,
                                          color: const Color(0xFF0284C7),
                                          onTap: () => setState(() => _tareCtrls[i].text = pr == 0 ? '0' : '$pr'),
                                        ),
                                      ),
                                  ],
                                ),
                                if (delta.abs() >= 1)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Koreksi stok otomatis: ${delta > 0 ? "+" : ""}${formatQtyUnit(delta, it.unit)} (bersih, tidak masuk Waste)',
                                      style: const TextStyle(
                                        fontSize: 10.6,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF0284C7),
                                      ),
                                    ),
                                  ),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  OfficePillChip(
                                    label: 'Per $unitLbl',
                                    selected: !_byTotal[i],
                                    compact: true,
                                    color: const Color(0xFF0F766E),
                                    onTap: () => setState(() => _byTotal[i] = false),
                                  ),
                                  const SizedBox(width: 6),
                                  OfficePillChip(
                                    label: 'Total Nota (Rp)',
                                    selected: _byTotal[i],
                                    compact: true,
                                    color: const Color(0xFF0F766E),
                                    onTap: () => setState(() => _byTotal[i] = true),
                                  ),
                                  const Spacer(),
                                  if (marginPct != null)
                                    OfficeStatusBadge(
                                      label: 'Margin $marginPct%',
                                      color: const Color(0xFF15803D),
                                      compact: true,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _priceCtrls[i],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: const [NfThousandsInputFormatter()],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: _byTotal[i] ? 'Total Beli *' : 'Harga Beli / $unitLbl *',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                      style: const TextStyle(fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _sellCtrls[i],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: const [NfThousandsInputFormatter()],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: 'Harga Jual / $unitLbl',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                      style: const TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ),
                              if (uc > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Subtotal: ${formatRupiah(_subtotalAt(i))} • HPP Baru: ${formatRupiah(uc)} • HPP Rata2: ${formatRupiah(avgCost)}/$unitLbl',
                                    style: const TextStyle(
                                      fontSize: 10.8,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F766E),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                OfficeCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Total Kulakan: ${formatRupiah(tot)}',
                        style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900),
                      ),
                      if (pur.cashFromDrawer > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            'Sudah dibayar Cash Laci Toko (Staf): -${formatRupiah(pur.cashFromDrawer)} → Sisa Owner: ${formatRupiah(rem)}',
                            style: const TextStyle(
                              fontSize: 11.4,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          OfficePillChip(
                            label: 'Lunas TF Owner',
                            selected: _settleMode == 'tf',
                            compact: true,
                            color: const Color(0xFF0284C7),
                            onTap: () => setState(() => _settleMode = 'tf'),
                          ),
                          OfficePillChip(
                            label: 'Catat Tempo',
                            selected: _settleMode == 'tempo',
                            compact: true,
                            color: NfColors.danger,
                            onTap: () => setState(() => _settleMode = 'tempo'),
                          ),
                          OfficePillChip(
                            label: 'Split TF + Tempo',
                            selected: _settleMode == 'split',
                            compact: true,
                            color: const Color(0xFF7C3AED),
                            onTap: () => setState(() => _settleMode = 'split'),
                          ),
                        ],
                      ),
                      if (_settleMode == 'split') ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tfCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [NfThousandsInputFormatter()],
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Nominal TF Owner Sekarang',
                            prefixText: 'Rp ',
                            isDense: true,
                          ),
                        ),
                      ],
                      if (tfVal > 0) ...[
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () => setState(() => _recordCashbook = !_recordCashbook),
                          child: Row(
                            children: [
                              Icon(
                                _recordCashbook
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 19,
                                color: _recordCashbook ? const Color(0xFF0F766E) : muted,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Catat TF Owner (${formatRupiah(tfVal)}) sebagai Beban di Buku Kas Office',
                                  style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (tempoVal > 0) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _dueCtrl,
                          readOnly: true,
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(const Duration(days: 7)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime(2032),
                            );
                            if (d != null && mounted) {
                              setState(() {
                                _dueCtrl.text =
                                    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                              });
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Jatuh Tempo Hutang Supplier (${formatRupiah(tempoVal)}) *',
                            prefixIcon: const Icon(Icons.event_rounded, size: 18),
                            isDense: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          Container(
            padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.viewInsetsOf(context).bottom + 14),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              border: Border(
                top: BorderSide(color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08)),
              ),
            ),
            child: OfficeGradientButton(
              label: 'Simpan Harga, HPP & Harga Jual (${formatRupiah(tot)})',
              icon: Icons.check_circle_rounded,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              loading: _saving,
              onTap: _saving ? () {} : _submit,
            ),
          ),
        ],
      ),
    );
  }
}
