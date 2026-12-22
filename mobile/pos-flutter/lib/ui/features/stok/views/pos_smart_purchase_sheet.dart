import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

class _PetiRow {
  String gross = '';
  String tare = '5';

  double get netKg {
    final g = double.tryParse(gross.replaceAll(',', '.')) ?? 0;
    final t = double.tryParse(tare.replaceAll(',', '.')) ?? 0;
    return (g - t).clamp(0.0, 999999.0);
  }
}

/// Wizard Smart Purchase 3 Pola (Impor / Lokal Multi-Peti / Reguler) — 2 Langkah Rapi:
/// - Langkah 1: Pilih Produk & Input Jumlah/Harga (multi-item) + info rekonsiliasi stok minus
/// - Langkah 2: Supplier, Split Bayar (Kas Laci / Transfer Owner / Tempo Office) & Foto Bukti
/// - Memperbaiki Web Bug #3: HPP/Unit & Margin 100% disembunyikan dari non-Owner!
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
  int _step = 0; // 0 = Item & Mode, 1 = Supplier & Pembayaran
  String _mode = 'regular'; // regular | import | local
  String _prodSearch = '';
  PosProduct? _selected;

  // Input Mode Impor
  final _impCartonsCtrl = TextEditingController(text: '1');
  final _impPriceCartonCtrl = TextEditingController();
  final _impNetKgCtrl = TextEditingController();

  // Input Mode Lokal Multi-Peti
  final List<_PetiRow> _petiRows = [_PetiRow()];
  String _shrinkType = 'percent'; // percent | kg
  final _shrinkValCtrl = TextEditingController(text: '0');
  final _localPriceKgCtrl = TextEditingController();
  final _localRoundedCtrl = TextEditingController();
  bool _manualRounded = false;

  // Input Mode Reguler
  final _regQtyCtrl = TextEditingController();
  String _regUnitMode = 'Kg'; // 'Kg' | 'Gram' (hanya relevan untuk produk satuan Gram)
  final _regCostCtrl = TextEditingController();

  // Daftar barang faktur multi-item
  final List<PosPurchaseItem> _draftItems = [];

  // Langkah 2: Supplier & Pembayaran
  String _supplierName = 'Pasar Induk / Petani Umum';
  final _invoiceNoCtrl = TextEditingController();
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
    if (widget.vm.suppliers.isNotEmpty) {
      _supplierName = widget.vm.suppliers.first.name;
    }
    _prefillProductCost();
  }

  void _prefillProductCost() {
    final p = _selected;
    if (p == null) return;
    _regUnitMode = p.unit.toLowerCase() == 'gram' ? 'Kg' : p.unit;
    if (p.cost > 0 && widget.vm.canSeeHpp) {
      _regCostCtrl.text = '${p.cost.round()}';
      _localPriceKgCtrl.text = '${p.cost.round()}';
    }
    if (p.stock < 0) {
      final absVal = p.unit.toLowerCase() == 'gram' ? (p.stock.abs() / 1000.0) : p.stock.abs();
      _regQtyCtrl.text = absVal == absVal.roundToDouble()
          ? '${absVal.round()}'
          : absVal.toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _impCartonsCtrl.dispose();
    _impPriceCartonCtrl.dispose();
    _impNetKgCtrl.dispose();
    _shrinkValCtrl.dispose();
    _localPriceKgCtrl.dispose();
    _localRoundedCtrl.dispose();
    _regQtyCtrl.dispose();
    _regCostCtrl.dispose();
    _invoiceNoCtrl.dispose();
    _cashDrawerCtrl.dispose();
    _transferOwnerCtrl.dispose();
    _dueDateCtrl.dispose();
    _rejectNoteCtrl.dispose();
    super.dispose();
  }

  PosPurchaseItem? _computeDraftPreview() {
    final p = _selected;
    if (p == null) return null;
    final isGram = p.unit.toLowerCase() == 'gram';
    final div = unitDivisor(p.unit);

    if (_mode == 'import') {
      final cartons = asDouble(_impCartonsCtrl.text);
      final pricePerCarton = asDouble(_impPriceCartonCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
      final netInput = asDouble(_impNetKgCtrl.text);
      final baseQty = isGram ? (netInput * 1000).roundToDouble() : netInput.roundToDouble();
      final subtotal = (cartons * pricePerCarton).round();
      final unitCost = baseQty > 0 ? (subtotal / (baseQty / div)).roundToDouble() : 0.0;
      return PosPurchaseItem(
        productId: p.id,
        productName: p.name,
        unit: p.unit,
        mode: 'import',
        baseQty: baseQty,
        unitCost: unitCost,
        subtotal: subtotal,
        detailNote:
            '${cartons.toStringAsFixed(cartons == cartons.roundToDouble() ? 0 : 1)} Karton @${formatRupiah(pricePerCarton)} -> ${formatQtyUnit(baseQty, p.unit)}',
      );
    }

    if (_mode == 'local') {
      final grossAfterTareKg = _petiRows.fold<double>(0, (s, r) => s + r.netKg);
      final shrinkVal = asDouble(_shrinkValCtrl.text);
      var finalKg = grossAfterTareKg;
      if (_shrinkType == 'percent' && shrinkVal > 0) {
        finalKg = (grossAfterTareKg * (1 - shrinkVal / 100.0)).clamp(0.0, 999999.0);
      } else if (_shrinkType == 'kg' && shrinkVal > 0) {
        finalKg = (grossAfterTareKg - shrinkVal).clamp(0.0, 999999.0);
      }
      final priceKg = asDouble(_localPriceKgCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
      final rawSub = (finalKg * priceKg).round();
      final autoRounded = (rawSub ~/ 1000) * 1000;
      final subtotal = _manualRounded
          ? asInt(_localRoundedCtrl.text)
          : (autoRounded > 0 ? autoRounded : rawSub);
      final baseQty = isGram ? (finalKg * 1000).roundToDouble() : finalKg.roundToDouble();
      final unitCost = baseQty > 0 ? (subtotal / (baseQty / div)).roundToDouble() : priceKg;
      return PosPurchaseItem(
        productId: p.id,
        productName: p.name,
        unit: p.unit,
        mode: 'local',
        baseQty: baseQty,
        unitCost: unitCost,
        subtotal: subtotal,
        detailNote:
            '${_petiRows.length} peti (${grossAfterTareKg.toStringAsFixed(1)} Kg -> ${finalKg.toStringAsFixed(2)} Kg @${formatRupiah(priceKg)})',
      );
    }

    // Reguler
    final rawQty = asDouble(_regQtyCtrl.text);
    final baseQty = (isGram && _regUnitMode == 'Kg')
        ? (rawQty * 1000).roundToDouble()
        : rawQty.roundToDouble();
    final unitCost = asDouble(_regCostCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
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

  int get _grandTotal => _draftItems.fold<int>(0, (s, it) => s + it.subtotal);

  void _addCurrentItem() {
    final it = _computeDraftPreview();
    if (it == null || it.baseQty <= 0) {
      PosToast.show(context, 'Isi jumlah / berat masuk lebih dari 0 terlebih dahulu.', isWarning: true);
      return;
    }
    if (it.subtotal <= 0) {
      PosToast.show(context, 'Isi harga beli agar subtotal > Rp 0.', isWarning: true);
      return;
    }
    NfMotion.tap();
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
      _applyPaymentPreset('cash');
    });
    PosToast.show(context, '${it.productName} ditambahkan ke faktur.');
  }

  void _applyPaymentPreset(String kind) {
    final g = _grandTotal;
    if (kind == 'cash') {
      _cashDrawerCtrl.text = '$g';
      _transferOwnerCtrl.text = '0';
    } else if (kind == 'transfer') {
      _cashDrawerCtrl.text = '0';
      _transferOwnerCtrl.text = '$g';
    } else {
      _cashDrawerCtrl.text = '0';
      _transferOwnerCtrl.text = '0';
    }
  }

  void _goToStep2() {
    if (_draftItems.isEmpty) {
      final preview = _computeDraftPreview();
      if (preview != null && preview.baseQty > 0 && preview.subtotal > 0) {
        _draftItems.add(preview);
      } else {
        PosToast.show(context, 'Tambahkan minimal 1 barang ke faktur terlebih dahulu.', isWarning: true);
        return;
      }
    }
    if (asInt(_cashDrawerCtrl.text) == 0 && asInt(_transferOwnerCtrl.text) == 0) {
      _applyPaymentPreset('cash');
    }
    NfMotion.tap();
    setState(() => _step = 1);
  }

  Future<void> _pickPhoto(String kind) async {
    final source = await NfMotion.showSmoothSheet<ImageSource>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih Sumber Foto Bukti',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PosGradientButton(
                    label: 'Kamera',
                    icon: Icons.camera_alt_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PosGradientButton(
                    label: 'Galeri',
                    icon: Icons.photo_library_rounded,
                    colors: const [Color(0xFF0284C7), Color(0xFF4F46E5)],
                    onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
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

  Future<void> _addQuickSupplierDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tambah Supplier Baru', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nama Supplier / Petani *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'No. WhatsApp (opsional)'),
            ),
            const SizedBox(height: 16),
            PosGradientButton(
              label: 'Simpan Supplier',
              icon: Icons.check_rounded,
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
    final cash = asInt(_cashDrawerCtrl.text);
    final tf = asInt(_transferOwnerCtrl.text);
    final tempo = (_grandTotal - cash - tf).clamp(0, _grandTotal);
    if (tempo > 0 && _dueDateCtrl.text.trim().isEmpty) {
      PosToast.show(context, 'Pilih Tanggal Jatuh Tempo untuk sisa hutang supplier.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = await widget.vm.submitSmartPurchase(
        items: List<PosPurchaseItem>.from(_draftItems),
        supplierName: _supplierName,
        invoiceNo: _invoiceNoCtrl.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = _accent;

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) setState(() => _step = 0);
      },
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.90,
        maxChildSize: 0.96,
        minChildSize: 0.60,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
              child: Column(
                children: [
                  Container(
                    width: 42,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (_step == 1)
                        IconButton(
                          onPressed: () => setState(() => _step = 0),
                          icon: const Icon(Icons.arrow_back_rounded),
                        )
                      else
                        const PosSquircleIcon(
                          icon: Icons.local_shipping_rounded,
                          color: accent,
                          size: 40,
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _step == 0
                                  ? 'Smart Purchase • Input Barang'
                                  : 'Smart Purchase • Supplier & Bayar',
                              style: const TextStyle(fontSize: 15.8, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              _step == 0
                                  ? 'Langkah 1/2 — 3 Pola Kulak (Reguler / Impor / Lokal Peti)'
                                  : 'Langkah 2/2 — ${_draftItems.length} item • Total ${formatRupiah(_grandTotal)}',
                              style: TextStyle(fontSize: 11.2, color: muted),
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
              child: AnimatedSwitcher(
                duration: NfMotion.d(NfMotion.medium),
                child: _step == 0
                    ? _buildStep1(scrollCtrl, isDark, muted)
                    : _buildStep2(scrollCtrl, isDark, muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1(
    ScrollController scrollCtrl,
    bool isDark,
    Color muted,
  ) {
    const accent = _accent;
    final q = _prodSearch.trim().toLowerCase();
    final filteredProds = widget.vm.products.where((p) {
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        if ((a.stock < 0) != (b.stock < 0)) return a.stock < 0 ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final preview = _computeDraftPreview();
    final p = _selected;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final canSeeHpp = widget.vm.canSeeHpp;

    return ListView(
      key: const ValueKey('sp_step_1'),
      controller: scrollCtrl,
      padding: EdgeInsets.fromLTRB(
        18,
        6,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 28,
      ),
      children: [
        // Pemilih Produk cepat (prioritaskan yang stok MINUS di atas!)
        TextField(
          onChanged: (v) => setState(() => _prodSearch = v),
          decoration: const InputDecoration(
            hintText: 'Cari buah / bahan untuk kulakan...',
            prefixIcon: Icon(Icons.search_rounded, size: 19),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: filteredProds.take(25).length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final prod = filteredProds[idx];
              final sel = _selected?.id == prod.id;
              return PosPillChip(
                label: prod.name,
                badge: prod.stock < 0 ? 'MINUS' : null,
                selected: sel,
                color: prod.stock < 0 ? NfColors.danger : accent,
                compact: true,
                onTap: () {
                  setState(() {
                    _selected = prod;
                    _prefillProductCost();
                  });
                },
              );
            },
          ),
        ),

        if (p != null) ...[
          const SizedBox(height: 10),
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            tintColor: p.stock < 0
                ? NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.08)
                : accent.withValues(alpha: isDark ? 0.13 : 0.06),
            borderColor: (p.stock < 0 ? NfColors.danger : accent).withValues(alpha: 0.25),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                      Text(
                        p.stock < 0
                            ? 'Stok saat ini MINUS ${formatQtyUnit(p.stock, p.unit)} — kulakan otomatis menutup minus!'
                            : 'Stok saat ini: ${formatQtyUnit(p.stock, p.unit)} • Harga jual ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}',
                        style: TextStyle(
                          fontSize: 11.2,
                          color: p.stock < 0 ? NfColors.danger : muted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                PosStatusBadge(
                  label: formatQtyUnit(p.stock, p.unit),
                  color: p.stock < 0 ? NfColors.danger : const Color(0xFF15803D),
                  compact: true,
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),
        // 3 Pola Kulak Pill Selector
        Row(
          children: [
            for (final m in const [
              (id: 'regular', label: 'Reguler', icon: Icons.scale_rounded),
              (id: 'import', label: 'Impor Box', icon: Icons.inventory_2_rounded),
              (id: 'local', label: 'Lokal Peti', icon: Icons.grid_view_rounded),
            ]) ...[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: PosPillChip(
                    label: m.label,
                    icon: m.icon,
                    selected: _mode == m.id,
                    color: accent,
                    compact: true,
                    onTap: () => setState(() => _mode = m.id),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),

        // Form sesuai pola
        if (_mode == 'regular') ...[
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _regQtyCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Jumlah Masuk (${isGram ? _regUnitMode : (p?.unit ?? 'Pcs')})',
                    hintText: 'Contoh: 25',
                  ),
                ),
              ),
              if (isGram) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _regUnitMode,
                    decoration: const InputDecoration(labelText: 'Unit'),
                    items: const [
                      DropdownMenuItem(value: 'Kg', child: Text('Kg')),
                      DropdownMenuItem(value: 'Gram', child: Text('Gram')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _regUnitMode = v);
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _regCostCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Harga Beli per ${formatPriceUnitLabel(p?.unit ?? 'Gram')}',
              prefixText: 'Rp ',
              hintText: 'Contoh: 18000',
            ),
          ),
        ] else if (_mode == 'import') ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _impCartonsCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Jumlah Karton / Box'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _impPriceCartonCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Harga Beli / Karton',
                    prefixText: 'Rp ',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _impNetKgCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Total Berat Bersih Masuk (${isGram ? 'Kg' : (p?.unit ?? 'Pcs')})',
              hintText: 'Contoh: 18.5',
            ),
          ),
        ] else ...[
          // Lokal Multi-Peti
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Timbangan Peti / Keranjang (Bruto − Tara)',
                        style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                      ),
                    ),
                    PosPillChip(
                      label: '+ Peti',
                      selected: false,
                      color: accent,
                      compact: true,
                      onTap: () => setState(() => _petiRows.add(_PetiRow())),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _petiRows.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Text('#${i + 1}', style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('peti_g_${i}_${_petiRows.length}'),
                            initialValue: _petiRows[i].gross,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Bruto (Kg)', isDense: true),
                            onChanged: (v) => setState(() => _petiRows[i].gross = v),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('peti_t_${i}_${_petiRows.length}'),
                            initialValue: _petiRows[i].tare,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Tara (Kg)', isDense: true),
                            onChanged: (v) => setState(() => _petiRows[i].tare = v),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_petiRows[i].netKg.toStringAsFixed(1)}kg',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                        ),
                        if (_petiRows.length > 1)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() => _petiRows.removeAt(i)),
                            icon: const Icon(Icons.close_rounded, size: 16, color: NfColors.danger),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _shrinkType,
                  decoration: const InputDecoration(labelText: 'Pot. Susut'),
                  items: const [
                    DropdownMenuItem(value: 'percent', child: Text('Persen (%)')),
                    DropdownMenuItem(value: 'kg', child: Text('Berat (Kg)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _shrinkType = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _shrinkValCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: _shrinkType == 'percent' ? 'Susut (%)' : 'Susut (Kg)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _localPriceKgCtrl,
                  onChanged: (_) => setState(() => _manualRounded = false),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga / Kg', prefixText: 'Rp '),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _localRoundedCtrl,
                  onChanged: (v) => setState(() => _manualRounded = v.trim().isNotEmpty),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Deal Bulat (Opsional)',
                    prefixText: 'Rp ',
                  ),
                ),
              ),
            ],
          ),
        ],

        // Preview Hitungan Item Aktif (Web Bug #3 Fix: HPP/Unit HANYA muncul jika canSeeHpp!)
        if (preview != null && preview.baseQty > 0) ...[
          const SizedBox(height: 12),
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            tintColor: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.16 : 0.07),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Masuk: +${formatQtyUnit(preview.baseQty, preview.unit)}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                      ),
                      if (p != null && p.stock < 0)
                        Text(
                          'Saldo bersih setelah kulak: ${formatQtyUnit(p.stock + preview.baseQty, p.unit)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF0F766E),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      if (canSeeHpp)
                        Text(
                          'HPP Baru (Owner): ${formatRupiah(preview.unitCost)}/${formatPriceUnitLabel(preview.unit)}',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
                NfRollingPrice(
                  amount: preview.subtotal,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _addCurrentItem,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('+ Tambah ke Faktur', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
          ],
        ),

        if (_draftItems.isNotEmpty) ...[
          const SizedBox(height: 14),
          PosSectionHeader(
            title: 'Barang di Faktur Ini',
            badge: '${_draftItems.length}',
            color: accent,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _draftItems.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PosCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                radius: 14,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_draftItems[i].productName} (+${formatQtyUnit(_draftItems[i].baseQty, _draftItems[i].unit)})',
                            style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            canSeeHpp
                                ? '${_draftItems[i].detailNote} • HPP ${formatRupiah(_draftItems[i].unitCost)}'
                                : _draftItems[i].detailNote,
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      formatRupiah(_draftItems[i].subtotal),
                      style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: accent),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _draftItems.removeAt(i);
                        _applyPaymentPreset('cash');
                      }),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
                    ),
                  ],
                ),
              ),
            ),
        ],

        const SizedBox(height: 16),
        PosGradientButton(
          label: _draftItems.isEmpty
              ? 'Lanjut ke Pembayaran'
              : 'Lanjut Bayar (${_draftItems.length} Item • ${formatRupiah(_grandTotal)})',
          icon: Icons.arrow_forward_rounded,
          colors: const [accent, Color(0xFFB45309)],
          onTap: _goToStep2,
        ),
      ],
    );
  }

  Widget _buildStep2(
    ScrollController scrollCtrl,
    bool isDark,
    Color muted,
  ) {
    const accent = _accent;
    final cash = asInt(_cashDrawerCtrl.text);
    final tf = asInt(_transferOwnerCtrl.text);
    final tempo = (_grandTotal - cash - tf).clamp(0, _grandTotal);

    final supNames = <String>{
      'Pasar Induk / Petani Umum',
      ...widget.vm.suppliers.map((s) => s.name),
      _supplierName,
    }.toList();

    return ListView(
      key: const ValueKey('sp_step_2'),
      controller: scrollCtrl,
      padding: EdgeInsets.fromLTRB(
        18,
        6,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 28,
      ),
      children: [
        // Total Faktur Banner
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: accent.withValues(alpha: isDark ? 0.18 : 0.09),
          borderColor: accent.withValues(alpha: 0.30),
          child: Row(
            children: [
              const PosSquircleIcon(icon: Icons.receipt_long_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Faktur (${_draftItems.length} Produk)',
                      style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                    ),
                    NfRollingPrice(
                      amount: _grandTotal,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: accent),
                    ),
                  ],
                ),
              ),
              PosStatusBadge(
                label: tempo > 0 ? 'TEMPO' : 'LUNAS',
                color: tempo > 0 ? NfColors.danger : const Color(0xFF15803D),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Supplier & No Faktur
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _supplierName,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Supplier / Petani'),
                items: supNames
                    .map((n) => DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _supplierName = v);
                },
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              onPressed: _addQuickSupplierDialog,
              tooltip: 'Tambah Supplier Baru',
              icon: const Icon(Icons.person_add_alt_1_rounded),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _invoiceNoCtrl,
          decoration: const InputDecoration(
            labelText: 'Nomor Faktur / Nota Supplier (opsional)',
            hintText: 'Mis. INV-0422',
          ),
        ),
        const SizedBox(height: 14),

        // Sumber Pembayaran (3 preset cepat + split)
        const PosSectionHeader(title: 'Sumber Pembayaran Faktur', color: accent),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            PosPillChip(
              label: 'Lunas Kas Laci',
              selected: cash == _grandTotal && tf == 0,
              color: const Color(0xFF15803D),
              compact: true,
              onTap: () => setState(() => _applyPaymentPreset('cash')),
            ),
            PosPillChip(
              label: 'Lunas Transfer',
              selected: tf == _grandTotal && cash == 0,
              color: const Color(0xFF0284C7),
              compact: true,
              onTap: () => setState(() => _applyPaymentPreset('transfer')),
            ),
            PosPillChip(
              label: 'Tempo / Hutang',
              selected: tempo == _grandTotal,
              color: NfColors.danger,
              compact: true,
              onTap: () => setState(() => _applyPaymentPreset('tempo')),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _cashDrawerCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Cash Laci Kasir',
                  prefixText: 'Rp ',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _transferOwnerCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Transfer Owner',
                  prefixText: 'Rp ',
                ),
              ),
            ),
          ],
        ),

        if (tempo > 0) ...[
          const SizedBox(height: 10),
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            tintColor: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.07),
            borderColor: NfColors.danger.withValues(alpha: 0.28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sisa Tempo / Hutang Supplier: ${formatRupiah(tempo)} (otomatis masuk Hutang Office)',
                  style: const TextStyle(
                    fontSize: 11.8,
                    fontWeight: FontWeight.w900,
                    color: NfColors.danger,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _dueDateCtrl,
                  readOnly: true,
                  onTap: _pickDueDate,
                  decoration: const InputDecoration(
                    labelText: 'Tanggal Jatuh Tempo *',
                    hintText: 'Ketuk untuk pilih tanggal',
                    prefixIcon: Icon(Icons.event_rounded, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
        const PosSectionHeader(title: 'Foto Bukti & Catatan Reject (Opsional)', color: accent),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final ph in [
              (k: 'invoice', lbl: 'Foto Nota', bytes: _invoicePhoto),
              (k: 'proof', lbl: 'Bukti TF', bytes: _proofPhoto),
              (k: 'reject', lbl: 'Buah Reject', bytes: _rejectPhoto),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: NfPressScale(
                    onTap: () => _pickPhoto(ph.k),
                    child: PosCard(
                      padding: const EdgeInsets.all(8),
                      radius: 14,
                      child: Column(
                        children: [
                          if (ph.bytes != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                ph.bytes!,
                                height: 52,
                                width: double.infinity,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            const Icon(Icons.camera_alt_outlined, size: 24, color: accent),
                          const SizedBox(height: 4),
                          Text(
                            ph.bytes != null ? '${ph.lbl} ✓' : ph.lbl,
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _rejectNoteCtrl,
          decoration: const InputDecoration(
            labelText: 'Catatan Barang Reject / Kurang (opsional)',
            hintText: 'Mis. 2 buah memar, sudah dipotong supplier',
          ),
        ),

        const SizedBox(height: 18),
        PosGradientButton(
          label: 'Simpan Faktur & Tambah Stok',
          icon: Icons.check_circle_rounded,
          colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
          loading: _saving,
          onTap: _submit,
        ),
      ],
    );
  }
}
