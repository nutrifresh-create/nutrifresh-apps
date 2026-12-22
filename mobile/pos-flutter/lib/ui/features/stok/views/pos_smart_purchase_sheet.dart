import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_form_sheet.dart';

class _PetiRow {
  _PetiRow({this.tare = '5'});
  String gross = '';
  String tare;

  double get netKg {
    final g = double.tryParse(gross.replaceAll(',', '.')) ?? 0;
    final t = double.tryParse(tare.replaceAll(',', '.')) ?? 0;
    return (g - t).clamp(0.0, 999999.0);
  }
}

/// Modal Kulakan & Bongkar Barang 3 Pola — 1 Layar Penuh Persis Web POS (`smartPurchaseModal`):
/// - Semua menu langsung terlihat dalam 1 halaman rapi (Supplier + Info Rekening/Salin/WA,
///   No. Nota, Tanggal Datang, 3 Pola Impor/Multi-Peti/Reguler, Pemilih Produk Penuh A–Z + Produk Baru,
///   Daftar Multi-Item, Split Bayar Cash/TF/Tempo + Jatuh Tempo, Foto Kamera/Galeri/Hapus, Catatan Rijek,
///   & Riwayat Kulakan Cepat) dengan tombol-tombol ringkas & compact.
/// - Keamanan RBAC: HPP/Unit & modal tetap disembunyikan 100% dari non-Owner (`canSeeHpp`).
class PosSmartPurchaseSheet extends StatefulWidget {
  const PosSmartPurchaseSheet({
    super.key,
    required this.vm,
    this.initialProduct,
  });

  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) {
    return NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (_) => PosSmartPurchaseSheet(vm: vm, initialProduct: initialProduct),
    );
  }

  @override
  State<PosSmartPurchaseSheet> createState() => _PosSmartPurchaseSheetState();
}

class _PosSmartPurchaseSheetState extends State<PosSmartPurchaseSheet> {
  static const Color _accent = Color(0xFFD97706);

  // Info Faktur & Supplier
  String _supplierName = 'Pasar Induk / Petani Umum';
  final _invoiceNoCtrl = TextEditingController();
  DateTime _purchaseDate = DateTime.now();

  // Mode 3 Pola ('import' | 'local' | 'regular') & Produk Aktif
  String _mode = 'regular';
  PosProduct? _selected;

  // Pola 1: Impor Karton
  final _impCartonsCtrl = TextEditingController(text: '1');
  final _impPriceCartonCtrl = TextEditingController();
  final _impNetKgCtrl = TextEditingController();

  // Pola 2: Petani Lokal Multi-Peti
  final List<_PetiRow> _petiRows = [_PetiRow()];
  String _shrinkType = 'percent'; // 'percent' | 'kg' | 'none'
  final _shrinkValCtrl = TextEditingController(text: '5');
  final _localPriceKgCtrl = TextEditingController();
  final _localRoundedCtrl = TextEditingController();
  bool _manualRounded = false;

  // Pola 3: Reguler / Kemasan / Roll
  final _regQtyCtrl = TextEditingController();
  String _regUnitMode = 'Kg'; // 'Kg' | 'Gram' | satuan produk
  final _regCostCtrl = TextEditingController();

  // Daftar barang faktur multi-item
  final List<PosPurchaseItem> _draftItems = [];

  // Pembayaran Split & Bukti Foto
  final _cashDrawerCtrl = TextEditingController(text: '0');
  final _transferOwnerCtrl = TextEditingController(text: '0');
  final _dueDateCtrl = TextEditingController();
  final _rejectNoteCtrl = TextEditingController();
  Uint8List? _invoicePhoto;
  Uint8List? _proofPhoto;
  Uint8List? _rejectPhoto;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && p.stock < 0)) ??
        firstOrNullOf(widget.vm.products.where((p) => p.active));
    final activeSups = widget.vm.suppliers.where((s) => !s.archived).toList();
    if (activeSups.isNotEmpty) {
      _supplierName = activeSups.first.name;
    }
    _autoDetectModeForProduct(_selected);
    _prefillProductCost();
  }

  void _autoDetectModeForProduct(PosProduct? p) {
    if (p == null) return;
    final cat = p.category.toLowerCase();
    if (cat.contains('impor')) {
      _mode = 'import';
    } else if (cat.contains('lokal') || cat.contains('durian')) {
      _mode = 'local';
    } else {
      _mode = 'regular';
    }
  }

  void _prefillProductCost() {
    final p = _selected;
    if (p == null) return;
    _regUnitMode = p.unit.toLowerCase() == 'gram' ? 'Kg' : p.unit;
    if (p.cost > 0 && widget.vm.canSeeHpp) {
      _regCostCtrl.text = '${p.cost.round()}';
      _localPriceKgCtrl.text = '${p.cost.round()}';
    } else {
      _regCostCtrl.clear();
      _localPriceKgCtrl.clear();
    }
    if (p.stock < 0) {
      final absVal =
          p.unit.toLowerCase() == 'gram' ? (p.stock.abs() / 1000.0) : p.stock.abs();
      final qtyStr = absVal == absVal.roundToDouble()
          ? '${absVal.round()}'
          : absVal.toStringAsFixed(2);
      _regQtyCtrl.text = qtyStr;
      _impNetKgCtrl.text = qtyStr;
    } else {
      _regQtyCtrl.clear();
      _impNetKgCtrl.clear();
    }
  }

  PosSupplier? get _activeSupplierObj => firstOrNullOf(
        widget.vm.suppliers.where((s) => !s.archived && s.name == _supplierName),
      );

  @override
  void dispose() {
    _invoiceNoCtrl.dispose();
    _impCartonsCtrl.dispose();
    _impPriceCartonCtrl.dispose();
    _impNetKgCtrl.dispose();
    _shrinkValCtrl.dispose();
    _localPriceKgCtrl.dispose();
    _localRoundedCtrl.dispose();
    _regQtyCtrl.dispose();
    _regCostCtrl.dispose();
    _cashDrawerCtrl.dispose();
    _transferOwnerCtrl.dispose();
    _dueDateCtrl.dispose();
    _rejectNoteCtrl.dispose();
    super.dispose();
  }

  double get _localGrossAfterTareKg =>
      _petiRows.fold<double>(0, (s, r) => s + r.netKg);

  PosPurchaseItem? _computeDraftPreview() {
    final p = _selected;
    if (p == null) return null;
    final isGram = p.unit.toLowerCase() == 'gram';
    final div = unitDivisor(p.unit);

    if (_mode == 'import') {
      final cartons = parseFormattedDecimal(_impCartonsCtrl.text);
      final pricePerCarton = parseFormattedInt(_impPriceCartonCtrl.text).toDouble();
      final netInput = parseFormattedDecimal(_impNetKgCtrl.text);
      final baseQty =
          isGram ? (netInput * 1000).roundToDouble() : netInput.roundToDouble();
      final subtotal = (cartons * pricePerCarton).round();
      final unitCost =
          baseQty > 0 ? (subtotal / (baseQty / div)).roundToDouble() : 0.0;
      return PosPurchaseItem(
        productId: p.id,
        productName: p.name,
        unit: p.unit,
        mode: 'import',
        baseQty: baseQty,
        unitCost: unitCost,
        subtotal: subtotal,
        detailNote:
            '${cartons.toStringAsFixed(cartons == cartons.roundToDouble() ? 0 : 1)} Karton @${formatRupiah(pricePerCarton)} → ${formatQtyUnit(baseQty, p.unit)}',
      );
    }

    if (_mode == 'local') {
      final grossAfterTareKg = _localGrossAfterTareKg;
      final shrinkVal = parseFormattedDecimal(_shrinkValCtrl.text);
      var finalKg = grossAfterTareKg;
      if (_shrinkType == 'percent' && shrinkVal > 0) {
        finalKg = (grossAfterTareKg * (1 - shrinkVal / 100.0)).clamp(0.0, 999999.0);
      } else if (_shrinkType == 'kg' && shrinkVal > 0) {
        finalKg = (grossAfterTareKg - shrinkVal).clamp(0.0, 999999.0);
      }
      final priceKg = parseFormattedInt(_localPriceKgCtrl.text).toDouble();
      final rawSub = (finalKg * priceKg).round();
      final autoRounded = (rawSub ~/ 1000) * 1000;
      final subtotal = _manualRounded
          ? parseFormattedInt(_localRoundedCtrl.text)
          : (autoRounded > 0 ? autoRounded : rawSub);
      final baseQty =
          isGram ? (finalKg * 1000).roundToDouble() : finalKg.roundToDouble();
      final unitCost =
          baseQty > 0 ? (subtotal / (baseQty / div)).roundToDouble() : priceKg;
      final shrinkTxt = _shrinkType == 'percent'
          ? '-${shrinkVal.toStringAsFixed(shrinkVal == shrinkVal.roundToDouble() ? 0 : 1)}%'
          : (_shrinkType == 'kg' ? '-${shrinkVal.toStringAsFixed(1)}kg' : 'tanpa susut');
      return PosPurchaseItem(
        productId: p.id,
        productName: p.name,
        unit: p.unit,
        mode: 'local',
        baseQty: baseQty,
        unitCost: unitCost,
        subtotal: subtotal,
        detailNote:
            '${_petiRows.length} peti (${grossAfterTareKg.toStringAsFixed(1)}kg, $shrinkTxt → ${finalKg.toStringAsFixed(2)}kg @${formatRupiah(priceKg)})',
      );
    }

    // Pola 3: Reguler / Kemasan / Roll
    final rawQty = (isGram && _regUnitMode == 'Gram')
        ? parseFormattedInt(_regQtyCtrl.text).toDouble()
        : parseFormattedDecimal(_regQtyCtrl.text);
    final baseQty = (isGram && _regUnitMode == 'Kg')
        ? (rawQty * 1000).roundToDouble()
        : rawQty.roundToDouble();
    final unitCost = parseFormattedInt(_regCostCtrl.text).toDouble();
    final subtotal = ((baseQty / div) * unitCost).round();
    return PosPurchaseItem(
      productId: p.id,
      productName: p.name,
      unit: p.unit,
      mode: 'regular',
      baseQty: baseQty,
      unitCost: unitCost,
      subtotal: subtotal,
      detailNote: '${formatQtyUnit(baseQty, p.unit)} @${formatRupiah(unitCost)}',
    );
  }

  int get _grandTotal {
    if (_draftItems.isNotEmpty) {
      return _draftItems.fold<int>(0, (s, it) => s + it.subtotal);
    }
    final p = _computeDraftPreview();
    return (p != null && p.baseQty > 0 && p.subtotal > 0) ? p.subtotal : 0;
  }

  void _addCurrentItem() {
    final it = _computeDraftPreview();
    if (it == null || it.baseQty <= 0) {
      PosToast.show(context, 'Isi jumlah / berat masuk lebih dari 0 dahulu.', isWarning: true);
      return;
    }
    if (it.subtotal <= 0) {
      PosToast.show(context, 'Isi harga beli agar subtotal > Rp 0.', isWarning: true);
      return;
    }
    NfMotion.tap();
    final prevCash = asInt(_cashDrawerCtrl.text);
    final prevTf = asInt(_transferOwnerCtrl.text);
    final prevGrand = _draftItems.fold<int>(0, (s, x) => s + x.subtotal);
    final wasTransfer = prevGrand > 0 && prevTf == prevGrand && prevCash == 0;
    final wasTempo = prevGrand > 0 && prevCash == 0 && prevTf == 0;

    setState(() {
      _draftItems.add(it);
      _impNetKgCtrl.clear();
      _impPriceCartonCtrl.clear();
      _petiRows
        ..clear()
        ..add(_PetiRow());
      _localPriceKgCtrl.clear();
      _localRoundedCtrl.clear();
      _manualRounded = false;
      _regQtyCtrl.clear();
      _regCostCtrl.clear();
      _applyPaymentPreset(wasTransfer ? 'transfer' : (wasTempo ? 'tempo' : 'cash'));
    });
    PosToast.show(context, '${it.productName} ditambahkan ke faktur.');
  }

  void _applyPaymentPreset(String kind) {
    final g = _grandTotal;
    if (kind == 'cash') {
      _cashDrawerCtrl.text = formatIntThousands(g);
      _transferOwnerCtrl.text = '0';
    } else if (kind == 'transfer') {
      _cashDrawerCtrl.text = '0';
      _transferOwnerCtrl.text = formatIntThousands(g);
    } else {
      _cashDrawerCtrl.text = '0';
      _transferOwnerCtrl.text = '0';
    }
  }

  Future<void> _pickPhotoDirect(String kind, ImageSource source) async {
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(source: source, maxWidth: 1200, imageQuality: 78);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (kind == 'invoice') _invoicePhoto = b;
        if (kind == 'proof') _proofPhoto = b;
        if (kind == 'reject') _rejectPhoto = b;
      });
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ambil foto: $e', isError: true);
    }
  }

  Future<void> _pickPurchaseDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: now.subtract(const Duration(days: 90)),
      lastDate: now.add(const Duration(days: 2)),
    );
    if (picked != null && mounted) {
      setState(() => _purchaseDate = picked);
    }
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 180)),
    );
    if (picked != null && mounted) {
      setState(() {
        _dueDateCtrl.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  /// Pemilih Produk/Bahan Penuh (SEMUA 91+ item, tidak pernah terpotong 25!)
  Future<void> _openFullProductPicker() async {
    var search = '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    final chosen = await NfMotion.showSmoothSheet<PosProduct>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final ql = search.trim().toLowerCase();
          final items = widget.vm.products.where((p) {
            if (ql.isEmpty) return true;
            return p.name.toLowerCase().contains(ql) ||
                p.category.toLowerCase().contains(ql) ||
                p.barcode.toLowerCase().contains(ql);
          }).toList()
            ..sort((a, b) {
              if ((a.stock < 0) != (b.stock < 0)) return a.stock < 0 ? -1 : 1;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.80,
            maxChildSize: 0.94,
            minChildSize: 0.50,
            builder: (_, sc) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                  child: Column(
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: muted.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Pilih Buah / Bahan (${items.length})',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        autofocus: true,
                        onChanged: (v) => setS(() => search = v),
                        decoration: const InputDecoration(
                          hintText: 'Ketik nama buah, bahan (wrapping), atau PLU...',
                          prefixIcon: Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: sc,
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final prod = items[i];
                      final isSel = _selected?.id == prod.id;
                      final isMin = prod.stock < 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: NfPressScale(
                          scale: 0.985,
                          onTap: () => Navigator.pop(ctx, prod),
                          child: PosCard(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                            radius: 13,
                            borderColor: isSel
                                ? _accent
                                : (isMin ? NfColors.danger.withValues(alpha: 0.45) : null),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        prod.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                                      ),
                                      Text(
                                        '${prod.category}${prod.barcode.isNotEmpty ? ' • PLU ${prod.barcode}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 10.4, color: muted),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PosStatusBadge(
                                  label: isMin
                                      ? 'MINUS ${formatQtyUnit(prod.stock, prod.unit)}'
                                      : formatQtyUnit(prod.stock, prod.unit),
                                  color: isMin
                                      ? NfColors.danger
                                      : (prod.isCriticalStock
                                          ? _accent
                                          : const Color(0xFF15803D)),
                                  compact: true,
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
            ),
          );
        },
      ),
    );

    if (chosen != null && mounted) {
      setState(() {
        _selected = chosen;
        _autoDetectModeForProduct(chosen);
        _prefillProductCost();
      });
    }
  }

  Future<void> _openAddNewProductQuick() async {
    final beforeIds = widget.vm.products.map((e) => e.id).toSet();
    final created = await PosProductFormSheet.show(context, vm: widget.vm);
    if (created == true && mounted) {
      final newlyAdded = firstOrNullOf(
        widget.vm.products.where((e) => !beforeIds.contains(e.id)),
      );
      if (newlyAdded != null) {
        setState(() {
          _selected = newlyAdded;
          _autoDetectModeForProduct(newlyAdded);
          _prefillProductCost();
        });
      }
    }
  }

  Future<void> _openRecentPurchasesHistory() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final list = widget.vm.purchases.take(20).toList();
    final canSeeHpp = widget.vm.canSeeHpp;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.70,
        maxChildSize: 0.90,
        minChildSize: 0.45,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(ctx).bottom + 24),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                const PosSquircleIcon(
                  icon: Icons.history_rounded,
                  color: _accent,
                  size: 34,
                  iconSize: 18,
                  radius: 10,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Riwayat Kulakan Terbaru',
                        style: TextStyle(fontSize: 14.8, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${list.length} faktur terakhir di cabang ini',
                        style: TextStyle(fontSize: 10.8, color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (list.isEmpty)
              const PosEmptyCard(
                icon: Icons.local_shipping_outlined,
                title: 'Belum ada riwayat kulakan',
                subtitle: 'Faktur yang Anda simpan akan langsung tampil di sini.',
                color: _accent,
              )
            else
              for (final pur in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PosCard(
                    padding: const EdgeInsets.all(10),
                    radius: 14,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      pur.supplierName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  PosStatusBadge(
                                    label: pur.status == 'voided'
                                        ? 'VOID'
                                        : (pur.paymentStatus.toLowerCase() == 'tempo'
                                            ? 'TEMPO'
                                            : 'LUNAS'),
                                    color: pur.status == 'voided'
                                        ? NfColors.danger
                                        : (pur.paymentStatus.toLowerCase() == 'tempo'
                                            ? const Color(0xFFD97706)
                                            : const Color(0xFF15803D)),
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${pur.productName} (${formatQtyUnit(pur.qty, pur.unit)})${pur.items.length > 1 ? ' +${pur.items.length - 1} item' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${formatShortDateId(pur.date)} • ${pur.staffName}${pur.invoiceNo != '-' && pur.invoiceNo.isNotEmpty ? ' • ${pur.invoiceNo}' : ''}',
                                style: TextStyle(fontSize: 10.2, color: muted),
                              ),
                            ],
                          ),
                        ),
                        if (canSeeHpp) ...[
                          const SizedBox(width: 8),
                          Text(
                            formatRupiah(pur.totalCost),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: _accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _addQuickSupplierDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          14,
          18,
          MediaQuery.viewInsetsOf(ctx).bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tambah Supplier Baru', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nama Supplier / Petani *', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'No. WhatsApp (opsional)', isDense: true),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Simpan Supplier',
              icon: Icons.check_rounded,
              height: 42,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      try {
        final s = await widget.vm.addQuickSupplier(
          name: nameCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
        );
        if (mounted) {
          setState(() => _supplierName = s.name);
          PosToast.show(context, 'Supplier "${s.name}" ditambahkan!');
        }
      } catch (e) {
        if (mounted) PosToast.show(context, '$e', isError: true);
      }
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  Future<void> _submit() async {
    final itemsToSave = List<PosPurchaseItem>.from(_draftItems);
    if (itemsToSave.isEmpty) {
      final preview = _computeDraftPreview();
      if (preview != null && preview.baseQty > 0 && preview.subtotal > 0) {
        itemsToSave.add(preview);
      } else {
        PosToast.show(
          context,
          'Tambahkan minimal 1 barang (jumlah & harga beli > 0) terlebih dahulu.',
          isWarning: true,
        );
        return;
      }
    }
    final grand = itemsToSave.fold<int>(0, (s, it) => s + it.subtotal);
    var cash = asInt(_cashDrawerCtrl.text);
    var tf = asInt(_transferOwnerCtrl.text);
    // Bila user langsung klik Simpan tanpa sempat atur split bayar & tanggal jatuh tempo kosong, anggap Lunas Cash Laci
    if (cash == 0 && tf == 0 && _dueDateCtrl.text.trim().isEmpty && _draftItems.isEmpty) {
      cash = grand;
    }
    final tempo = (grand - cash - tf).clamp(0, grand);
    if (tempo > 0 && _dueDateCtrl.text.trim().isEmpty) {
      PosToast.show(
        context,
        'Karena ada sisa Tempo (${formatRupiah(tempo)}), pilih Tanggal Jatuh Tempo dahulu.',
        isWarning: true,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = await widget.vm.submitSmartPurchase(
        items: itemsToSave,
        supplierName: _supplierName,
        invoiceNo: _invoiceNoCtrl.text.trim(),
        purchaseDate: _purchaseDate,
        cashFromDrawer: cash,
        transferByOwner: tf,
        dueDate: _dueDateCtrl.text.trim(),
        rejectNote: _rejectNoteCtrl.text.trim(),
        invoicePhotoBytes: _invoicePhoto,
        proofPhotoBytes: _proofPhoto,
        rejectPhotoBytes: _rejectPhoto,
      );
      if (mounted) {
        PosToast.show(
          context,
          'Faktur ${saved.id} (${saved.items.length} item) masuk stok! Total ${formatRupiah(saved.totalCost)}',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _miniActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    bool filled = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NfPressScale(
      scale: 0.95,
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: isDark ? 0.22 : 0.10),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: filled ? color : color.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: filled ? Colors.white : color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.6,
                  fontWeight: FontWeight.w800,
                  color: filled ? Colors.white : color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final canSeeHpp = widget.vm.canSeeHpp;

    final p = _selected;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final preview = _computeDraftPreview();
    final activeSup = _activeSupplierObj;

    final supNames = <String>{
      'Pasar Induk / Petani Umum',
      ...widget.vm.suppliers.where((s) => !s.archived).map((s) => s.name),
      _supplierName,
    }.toList();

    final grand = _grandTotal;
    final cash = asInt(_cashDrawerCtrl.text);
    final tf = asInt(_transferOwnerCtrl.text);
    final tempo = (grand - cash - tf).clamp(0, grand);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.62,
      builder: (_, scrollCtrl) => Column(
        children: [
          // Header Compact
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Row(
                  children: [
                    const PosSquircleIcon(
                      icon: Icons.local_shipping_rounded,
                      color: _accent,
                      size: 34,
                      iconSize: 18,
                      radius: 10,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Kulakan & Bongkar Barang (3 Pola)',
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Impor Karton • Multi-Peti + Susut • Reguler / Roll',
                            style: TextStyle(fontSize: 10.6, color: muted),
                          ),
                        ],
                      ),
                    ),
                    _miniActionBtn(
                      icon: Icons.history_rounded,
                      label: 'Riwayat',
                      color: const Color(0xFF0F766E),
                      onTap: _openRecentPurchasesHistory,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Isi 1 Layar Lengkap (Persis Web POS — Semua Menu Langsung Ada!)
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(14, 4, 14, bottomInset + 18),
              children: [
                // ==========================================================
                // 1. INFO FAKTUR & SUPPLIER (SAMA PERSIS WEB POS!)
                // ==========================================================
                PosCard(
                  padding: const EdgeInsets.all(11),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('sup_$_supplierName'),
                              initialValue: _supplierName,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Supplier / Petani *',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              ),
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                              items: supNames
                                  .map((n) => DropdownMenuItem(
                                        value: n,
                                        child: Text(n, overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _supplierName = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          _miniActionBtn(
                            icon: Icons.person_add_alt_1_rounded,
                            label: 'Baru',
                            color: const Color(0xFF0F766E),
                            onTap: _addQuickSupplierDialog,
                          ),
                        ],
                      ),
                      if (activeSup != null && activeSup.hasDetailStrip) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.20 : 0.08),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: const Color(0xFF0284C7).withValues(alpha: 0.28),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (activeSup.picName.isNotEmpty || activeSup.address.isNotEmpty)
                                Text(
                                  [
                                    if (activeSup.picName.isNotEmpty) 'PIC: ${activeSup.picName}',
                                    if (activeSup.address.isNotEmpty) activeSup.address,
                                  ].join(' • '),
                                  style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700),
                                ),
                              if (activeSup.bankAccount.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${activeSup.bankName.isNotEmpty ? activeSup.bankName : 'Bank'}: ${activeSup.bankAccount}${activeSup.bankHolder.isNotEmpty ? ' a.n. ${activeSup.bankHolder}' : ''}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF0369A1),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _miniActionBtn(
                                      icon: Icons.copy_rounded,
                                      label: 'Salin Rek',
                                      color: const Color(0xFF0284C7),
                                      filled: true,
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: activeSup.bankAccount));
                                        PosToast.show(context, 'Rekening ${activeSup.name} disalin!');
                                      },
                                    ),
                                  ],
                                ),
                              ],
                              if (activeSup.phone.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                _miniActionBtn(
                                  icon: Icons.chat_rounded,
                                  label: 'Chat WA ${activeSup.phone}',
                                  color: const Color(0xFF15803D),
                                  onTap: () => launchUrl(
                                    Uri.parse('https://wa.me/${activeSup.phone}'),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 6,
                            child: TextField(
                              controller: _invoiceNoCtrl,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'No. Nota / Surat Jalan',
                                hintText: 'INV-LMU / Nota',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            flex: 5,
                            child: InkWell(
                              onTap: _pickPurchaseDate,
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Tanggal Datang',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  suffixIcon: Icon(Icons.calendar_today_rounded, size: 15),
                                ),
                                child: Text(
                                  formatShortDateId(_purchaseDate),
                                  style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // ==========================================================
                // 2. TAMBAH ITEM KE FAKTUR (3 POLA + FULL SEARCHABLE PICKER)
                // ==========================================================
                PosCard(
                  padding: const EdgeInsets.all(11),
                  radius: 16,
                  tintColor: _accent.withValues(alpha: isDark ? 0.12 : 0.05),
                  borderColor: _accent.withValues(alpha: 0.28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Switcher 3 Pola Ringkas (persis urutan Web POS!)
                      Row(
                        children: [
                          for (final m in const [
                            (id: 'import', label: '1. Impor Box'),
                            (id: 'local', label: '2. Multi-Peti'),
                            (id: 'regular', label: '3. Reguler'),
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: NfPressScale(
                                  scale: 0.96,
                                  onTap: () {
                                    NfMotion.tap();
                                    setState(() => _mode = m.id);
                                  },
                                  child: AnimatedContainer(
                                    duration: NfMotion.d(NfMotion.fast),
                                    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: _mode == m.id
                                          ? _accent
                                          : (isDark ? NfColors.cardDark : Colors.white),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _mode == m.id
                                            ? _accent
                                            : muted.withValues(alpha: 0.28),
                                      ),
                                    ),
                                    child: Text(
                                      m.label,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w900,
                                        color: _mode == m.id
                                            ? Colors.white
                                            : (isDark ? Colors.white70 : const Color(0xFF334155)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 9),

                      // Pemilih Produk Penuh (Semua 91+ Item) + Tombol + Produk Baru
                      Row(
                        children: [
                          Expanded(
                            child: NfPressScale(
                              scale: 0.985,
                              onTap: _openFullProductPicker,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isDark ? NfColors.cardDark : Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: (p != null && p.stock < 0)
                                        ? NfColors.danger.withValues(alpha: 0.65)
                                        : _accent.withValues(alpha: 0.40),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.search_rounded,
                                      size: 17,
                                      color: (p != null && p.stock < 0) ? NfColors.danger : _accent,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p?.name ?? 'Ketuk pilih buah / bahan...',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900),
                                          ),
                                          if (p != null)
                                            Text(
                                              p.stock < 0
                                                  ? 'MINUS ${formatQtyUnit(p.stock, p.unit)} — otomatis lunas saat kulak'
                                                  : 'Stok: ${formatQtyUnit(p.stock, p.unit)} • ${p.category}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.2,
                                                color: p.stock < 0 ? NfColors.danger : muted,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.unfold_more_rounded, size: 18, color: muted),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (widget.vm.canStoreMgmt) ...[
                            const SizedBox(width: 6),
                            _miniActionBtn(
                              icon: Icons.add_rounded,
                              label: 'Produk',
                              color: const Color(0xFF15803D),
                              onTap: _openAddNewProductQuick,
                            ),
                          ],
                        ],
                      ),

                      const SizedBox(height: 9),

                      // FORM DINAMIS SESUAI POLA
                      if (_mode == 'import') ...[
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _impCartonsCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(
                                  labelText: 'Jml Karton',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 5,
                              child: TextField(
                                controller: _impPriceCartonCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Harga / Karton',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 4,
                              child: TextField(
                                controller: _impNetKgCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: isGram ? 'Bersih (Kg) *' : 'Isi (${p?.unit ?? 'Pcs'}) *',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Otomatis hitung modal HPP = Total Harga Karton ÷ Berat Bersih Timbang.',
                          style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w600),
                        ),
                      ] else if (_mode == 'local') ...[
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: isDark ? NfColors.cardDark : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _accent.withValues(alpha: 0.25)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Timbangan Peti / Karung (Kotor − Tare)',
                                      style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  _miniActionBtn(
                                    icon: Icons.add_rounded,
                                    label: 'Peti',
                                    color: _accent,
                                    onTap: () {
                                      final lastTare =
                                          _petiRows.isNotEmpty ? _petiRows.last.tare : '5';
                                      setState(() => _petiRows.add(_PetiRow(tare: lastTare)));
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              for (var i = 0; i < _petiRows.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 24,
                                        child: Text(
                                          '#${i + 1}',
                                          style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      Expanded(
                                        child: TextFormField(
                                          key: ValueKey('peti_g_${i}_${_petiRows.length}'),
                                          initialValue: _petiRows[i].gross,
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            labelText: 'Kotor (Kg)',
                                            isDense: true,
                                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                          ),
                                          onChanged: (v) => setState(() => _petiRows[i].gross = v),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: TextFormField(
                                          key: ValueKey('peti_t_${i}_${_petiRows.length}'),
                                          initialValue: _petiRows[i].tare,
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            labelText: 'Tare (Kg)',
                                            isDense: true,
                                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                          ),
                                          onChanged: (v) => setState(() => _petiRows[i].tare = v),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      SizedBox(
                                        width: 44,
                                        child: Text(
                                          '${_petiRows[i].netKg.toStringAsFixed(1)}kg',
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: _accent),
                                        ),
                                      ),
                                      if (_petiRows.length > 1)
                                        InkWell(
                                          onTap: () => setState(() => _petiRows.removeAt(i)),
                                          child: const Padding(
                                            padding: EdgeInsets.all(3),
                                            child: Icon(Icons.close_rounded, size: 15, color: NfColors.danger),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              const Divider(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Total Setelah Potong Peti (Tare):',
                                    style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w800, color: muted),
                                  ),
                                  Text(
                                    '${_localGrossAfterTareKg.toStringAsFixed(2)} kg',
                                    style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: _accent),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            Expanded(
                              flex: 6,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('sh_$_shrinkType'),
                                initialValue: _shrinkType,
                                decoration: const InputDecoration(
                                  labelText: 'Potongan Susut',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                                ),
                                style: TextStyle(
                                  fontSize: 11.6,
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'percent', child: Text('Persen (%)')),
                                  DropdownMenuItem(value: 'kg', child: Text('Manual (Kg)')),
                                  DropdownMenuItem(value: 'none', child: Text('Tanpa Potongan')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _shrinkType = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 4,
                              child: TextField(
                                controller: _shrinkValCtrl,
                                enabled: _shrinkType != 'none',
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: _shrinkType == 'kg' ? 'Susut (Kg)' : 'Susut (%)',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _localPriceKgCtrl,
                                onChanged: (_) => setState(() => _manualRounded = false),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Harga Beli / Kg',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: _localRoundedCtrl,
                                onChanged: (v) => setState(() => _manualRounded = v.trim().isNotEmpty),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Total Bulat (Opsional)',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        // Pola 3: Reguler / Roll / Pack
                        Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: TextField(
                                controller: _regQtyCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                keyboardType: (isGram && _regUnitMode == 'Gram')
                                    ? TextInputType.number
                                    : const TextInputType.numberWithOptions(decimal: true),
                                inputFormatters: (isGram && _regUnitMode == 'Gram')
                                    ? const [NfThousandsInputFormatter(maxDigits: 7)]
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Jml Masuk',
                                  hintText: '25',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 3,
                              child: isGram
                                  ? DropdownButtonFormField<String>(
                                      key: ValueKey('u_$_regUnitMode'),
                                      initialValue: _regUnitMode == 'Gram' ? 'Gram' : 'Kg',
                                      decoration: const InputDecoration(
                                        labelText: 'Satuan',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                      ),
                                      style: TextStyle(
                                        fontSize: 11.8,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                                      ),
                                      items: const [
                                        DropdownMenuItem(value: 'Kg', child: Text('Kg')),
                                        DropdownMenuItem(value: 'Gram', child: Text('Gram')),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) setState(() => _regUnitMode = v);
                                      },
                                    )
                                  : InputDecorator(
                                      decoration: const InputDecoration(
                                        labelText: 'Satuan',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                                      ),
                                      child: Text(
                                        p?.unit ?? 'Pcs',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 5,
                              child: TextField(
                                controller: _regCostCtrl,
                                onChanged: (_) => setState(() {}),
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: InputDecoration(
                                  labelText: 'Harga / ${formatPriceUnitLabel(p?.unit ?? 'Gram')}',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 9),

                      // Bar Ringkasan Item + Tombol Mini "+ Tambah ke Faktur"
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.20 : 0.08),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    preview != null && preview.baseQty > 0
                                        ? 'Masuk +${formatQtyUnit(preview.baseQty, preview.unit)} • ${formatRupiah(preview.subtotal)}'
                                        : 'Isi jumlah & harga beli di atas',
                                    style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900),
                                  ),
                                  if (preview != null && preview.baseQty > 0 && canSeeHpp)
                                    Text(
                                      'HPP Baru: ${formatRupiah(preview.unitCost)}/${formatPriceUnitLabel(preview.unit)}',
                                      style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            _miniActionBtn(
                              icon: Icons.add_shopping_cart_rounded,
                              label: 'Tambah Faktur',
                              color: _accent,
                              filled: true,
                              onTap: _addCurrentItem,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // ==========================================================
                // 3. DAFTAR BARANG DI FAKTUR INI
                // ==========================================================
                Row(
                  children: [
                    Text(
                      'Daftar Barang di Faktur (${_draftItems.length})',
                      style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                    ),
                    const Spacer(),
                    NfRollingPrice(
                      amount: grand,
                      style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900, color: _accent),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_draftItems.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: muted.withValues(alpha: 0.25)),
                    ),
                    child: Text(
                      'Isi 1 barang di atas lalu langsung klik Simpan (atau klik "+ Tambah Faktur" untuk beberapa barang dalam 1 nota).',
                      style: TextStyle(fontSize: 10.8, color: muted),
                    ),
                  )
                else
                  for (var i = 0; i < _draftItems.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: PosCard(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        radius: 12,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_draftItems[i].productName} (+${formatQtyUnit(_draftItems[i].baseQty, _draftItems[i].unit)})',
                                    style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900),
                                  ),
                                  Text(
                                    canSeeHpp
                                        ? '${_draftItems[i].detailNote} • HPP ${formatRupiah(_draftItems[i].unitCost)}'
                                        : _draftItems[i].detailNote,
                                    style: TextStyle(fontSize: 10.2, color: muted),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatRupiah(_draftItems[i].subtotal),
                              style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: _accent),
                            ),
                            InkWell(
                              onTap: () => setState(() {
                                _draftItems.removeAt(i);
                                _applyPaymentPreset('cash');
                              }),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.delete_outline_rounded, size: 17, color: NfColors.danger),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                const SizedBox(height: 10),

                // ==========================================================
                // 4. SUMBER PEMBAYARAN FAKTUR (BISA SPLIT — PERSIS WEB POS!)
                // ==========================================================
                PosCard(
                  padding: const EdgeInsets.all(11),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Sumber Pembayaran (Bisa Split)',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                            ),
                          ),
                          PosStatusBadge(
                            label: tempo > 0 ? 'TEMPO' : 'LUNAS',
                            color: tempo > 0 ? NfColors.danger : const Color(0xFF15803D),
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          _miniActionBtn(
                            icon: Icons.account_balance_rounded,
                            label: 'Lunas TF Owner',
                            color: const Color(0xFF0284C7),
                            filled: grand > 0 && tf == grand && cash == 0,
                            onTap: () => setState(() => _applyPaymentPreset('transfer')),
                          ),
                          _miniActionBtn(
                            icon: Icons.payments_rounded,
                            label: 'Lunas Cash Laci',
                            color: const Color(0xFF15803D),
                            filled: grand > 0 && cash == grand && tf == 0,
                            onTap: () => setState(() => _applyPaymentPreset('cash')),
                          ),
                          _miniActionBtn(
                            icon: Icons.hourglass_bottom_rounded,
                            label: 'Full Tempo',
                            color: NfColors.danger,
                            filled: grand > 0 && tempo == grand,
                            onTap: () => setState(() => _applyPaymentPreset('tempo')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _cashDrawerCtrl,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                              keyboardType: TextInputType.number,
                              inputFormatters: const [NfThousandsInputFormatter()],
                              decoration: const InputDecoration(
                                labelText: 'Cash Laci',
                                prefixText: 'Rp ',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _transferOwnerCtrl,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                              keyboardType: TextInputType.number,
                              inputFormatters: const [NfThousandsInputFormatter()],
                              decoration: const InputDecoration(
                                labelText: 'TF Owner',
                                prefixText: 'Rp ',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Sisa Tempo',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                fillColor: tempo > 0
                                    ? NfColors.danger.withValues(alpha: isDark ? 0.18 : 0.08)
                                    : null,
                              ),
                              child: Text(
                                formatRupiah(tempo),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.4,
                                  fontWeight: FontWeight.w900,
                                  color: tempo > 0 ? NfColors.danger : muted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (tempo > 0) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _dueDateCtrl,
                          readOnly: true,
                          onTap: _pickDueDate,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                          decoration: const InputDecoration(
                            labelText: 'Tanggal Jatuh Tempo Hutang * (Sinkron ke Office)',
                            hintText: 'Ketuk pilih tanggal jatuh tempo',
                            prefixIcon: Icon(Icons.event_rounded, size: 17, color: NfColors.danger),
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // ==========================================================
                // 5. LAMPIRAN FOTO (KAMERA & GALERI LANGSUNG) + CATATAN RIJEK
                // ==========================================================
                Row(
                  children: [
                    for (final ph in [
                      (k: 'invoice', lbl: 'Foto Nota', c: const Color(0xFF0F766E), bytes: _invoicePhoto),
                      (k: 'proof', lbl: 'Bukti TF', c: const Color(0xFF0284C7), bytes: _proofPhoto),
                      (k: 'reject', lbl: 'Buah Rijek', c: NfColors.danger, bytes: _rejectPhoto),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: isDark ? NfColors.cardDark : Colors.white,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: ph.bytes != null
                                    ? ph.c.withValues(alpha: 0.55)
                                    : muted.withValues(alpha: 0.24),
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  ph.lbl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w900, color: ph.c),
                                ),
                                const SizedBox(height: 5),
                                if (ph.bytes != null) ...[
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(
                                      ph.bytes!,
                                      height: 44,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  InkWell(
                                    onTap: () => setState(() {
                                      if (ph.k == 'invoice') _invoicePhoto = null;
                                      if (ph.k == 'proof') _proofPhoto = null;
                                      if (ph.k == 'reject') _rejectPhoto = null;
                                    }),
                                    child: const Text(
                                      'Hapus Foto',
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.w800,
                                        color: NfColors.danger,
                                      ),
                                    ),
                                  ),
                                ] else
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: () => _pickPhotoDirect(ph.k, ImageSource.camera),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(vertical: 6),
                                            decoration: BoxDecoration(
                                              color: ph.c.withValues(alpha: isDark ? 0.24 : 0.10),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Icon(Icons.camera_alt_rounded, size: 15, color: ph.c),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: InkWell(
                                          onTap: () => _pickPhotoDirect(ph.k, ImageSource.gallery),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(vertical: 6),
                                            decoration: BoxDecoration(
                                              color: muted.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Icon(Icons.photo_library_rounded, size: 15, color: muted),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _rejectNoteCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Catatan Bongkar / Klaim Rijek (Opsional)',
                    hintText: 'Mis. Muscat rijek 2 pack, sudah foto merk untuk klaim',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                ),
              ],
            ),
          ),

          // Sticky Compact Footer Bar
          Container(
            padding: EdgeInsets.fromLTRB(14, 8, 14, bottomPad + 10),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              border: Border(top: BorderSide(color: muted.withValues(alpha: 0.18))),
            ),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Batal', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NfPressScale(
                    scale: 0.98,
                    onTap: _saving ? null : _submit,
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF15803D), Color(0xFF0F766E)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_saving)
                            const NfFruitMorphLoader(size: 16, color: Colors.white, strokeWidth: 2)
                          else
                            const Icon(Icons.check_circle_rounded, color: Colors.white, size: 17),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              _saving
                                  ? 'Menyimpan Faktur...'
                                  : 'Simpan Faktur${grand > 0 ? ' • ${formatRupiah(grand)}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.2,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
