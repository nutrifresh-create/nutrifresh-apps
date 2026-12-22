import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

// ============================================================================
// 1. TIMBANG ULANG / STOCK OPNAME (MENDUKUNG SURPLUS `+` & MINUS `-`!)
// ============================================================================
class PosOpnameSheet extends StatefulWidget {
  const PosOpnameSheet({super.key, required this.vm, this.initialProduct});
  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosOpnameSheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosOpnameSheet> createState() => _PosOpnameSheetState();
}

class _PosOpnameSheetState extends State<PosOpnameSheet> {
  PosProduct? _selected;
  String _search = '';
  final _physCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isHiddenInternal));
    _syncDefaultPhys();
  }

  void _syncDefaultPhys() {
    final p = _selected;
    if (p == null) return;
    final val = p.unit.toLowerCase() == 'gram' ? (p.stock / 1000.0) : p.stock;
    _physCtrl.text = val == val.roundToDouble() ? '${val.round()}' : val.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _physCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  double get _physBase {
    final p = _selected;
    if (p == null) return 0;
    final raw = asDouble(_physCtrl.text.replaceAll(',', '.'));
    return p.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
  }

  Future<void> _submit() async {
    final p = _selected;
    if (p == null) return;
    setState(() => _saving = true);
    try {
      final delta = await widget.vm.submitStockOpname(
        product: p,
        physicalBaseQty: _physBase,
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        final sign = delta >= 0 ? '+' : '';
        PosToast.show(
          context,
          'Opname ${p.name} tersimpan ($sign${formatQtyUnit(delta, p.unit)})!',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0284C7);
    final p = _selected;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final delta = p != null ? (_physBase - p.stock) : 0.0;

    final list = widget.vm.products
        .where((x) =>
            x.active &&
            (_search.isEmpty || x.name.toLowerCase().contains(_search.toLowerCase())))
        .take(25)
        .toList();

    return _PosModalScaffold(
      icon: Icons.scale_rounded,
      color: accent,
      title: 'Timbang Ulang / Stock Opname',
      subtitle: 'Mendukung selisih lebih (+) maupun susut (−) secara atomik',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            onChanged: (v) => setState(() => _search = v.trim()),
            decoration: const InputDecoration(
              hintText: 'Cari produk yang ditimbang ulang...',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) => PosPillChip(
                label: list[i].name,
                selected: _selected?.id == list[i].id,
                color: accent,
                compact: true,
                onTap: () => setState(() {
                  _selected = list[i];
                  _syncDefaultPhys();
                }),
              ),
            ),
          ),
          if (p != null) ...[
            const SizedBox(height: 12),
            PosCard(
              padding: const EdgeInsets.all(12),
              radius: 16,
              tintColor: accent.withValues(alpha: isDark ? 0.14 : 0.07),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        Text(
                          'Stok tercatat di sistem: ${formatQtyUnit(p.stock, p.unit)}',
                          style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  PosStatusBadge(
                    label: delta == 0
                        ? 'SAMA'
                        : '${delta > 0 ? 'SURPLUS +' : 'SUSUT '}${formatQtyUnit(delta, p.unit)}',
                    color: delta == 0
                        ? muted
                        : (delta > 0 ? const Color(0xFF15803D) : NfColors.danger),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _physCtrl,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Hasil Timbang Fisik Nyata (${isGram ? 'Kg' : p.unit}) *',
                prefixIcon: const Icon(Icons.balance_rounded, size: 19),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Catatan Opname (opsional)',
                hintText: 'Mis. Susut penguapan chiller / selisih timbang sore',
              ),
            ),
            const SizedBox(height: 16),
            PosGradientButton(
              label: 'Simpan Hasil Timbang Ulang',
              icon: Icons.check_circle_rounded,
              colors: const [accent, Color(0xFF0369A1)],
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// 2. BUAH RUSAK (WASTE) & PEMAKAIAN BAHAN
// ============================================================================
class PosWasteAndSupplySheet extends StatefulWidget {
  const PosWasteAndSupplySheet({super.key, required this.vm, this.initialProduct});
  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosWasteAndSupplySheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosWasteAndSupplySheet> createState() => _PosWasteAndSupplySheetState();
}

class _PosWasteAndSupplySheetState extends State<PosWasteAndSupplySheet> {
  int _tab = 0; // 0 = Buah Rusak, 1 = Pemakaian Bahan
  PosProduct? _prod;
  String _search = '';
  final _qtyCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  String _presetReason = 'Busuk / Lewat Matang';
  bool _saving = false;

  static const _reasons = [
    'Busuk / Lewat Matang',
    'Memar / Pecah Pengiriman',
    'Susut Timbang',
    'Sample / Tester Pelanggan',
    'Lainnya',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialProduct != null) {
      _tab = widget.initialProduct!.isSupply ? 1 : 0;
      _prod = widget.initialProduct;
    } else {
      _prod = firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isSupply));
    }
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final p = _prod;
    if (p == null) {
      PosToast.show(context, 'Pilih produk terlebih dahulu.', isWarning: true);
      return;
    }
    final raw = asDouble(_qtyCtrl.text.replaceAll(',', '.'));
    if (raw <= 0) {
      PosToast.show(context, 'Jumlah harus lebih dari 0.', isWarning: true);
      return;
    }
    final baseQty = p.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    setState(() => _saving = true);
    try {
      if (_tab == 0) {
        final reason = _reasonCtrl.text.trim().isNotEmpty
            ? '$_presetReason — ${_reasonCtrl.text.trim()}'
            : _presetReason;
        await widget.vm.submitWasteLog(product: p, wasteBaseQty: baseQty, reason: reason);
        if (mounted) PosToast.show(context, 'Buah rusak ${p.name} dicatat!');
      } else {
        await widget.vm.submitSupplyUsage(
          item: p,
          qty: baseQty,
          note: _reasonCtrl.text.trim(),
        );
        if (mounted) PosToast.show(context, 'Pemakaian bahan ${p.name} dicatat!');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = _tab == 0 ? NfColors.danger : const Color(0xFF7C3AED);
    final items = widget.vm.products.where((p) {
      if (_tab == 0 && p.isSupply) return false;
      if (_tab == 1 && !p.isSupply) return false;
      if (_search.isNotEmpty && !p.name.toLowerCase().contains(_search.toLowerCase())) {
        return false;
      }
      return p.active;
    }).take(25).toList();

    final p = _prod;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final rawQty = asDouble(_qtyCtrl.text.replaceAll(',', '.'));
    final baseQty = isGram ? rawQty * 1000 : rawQty;
    final estLoss = p != null ? ((baseQty / unitDivisor(p.unit)) * p.cost).round() : 0;

    return _PosModalScaffold(
      icon: _tab == 0 ? Icons.delete_sweep_rounded : Icons.category_rounded,
      color: accent,
      title: _tab == 0 ? 'Catat Buah Rusak / Waste' : 'Catat Pemakaian Bahan',
      subtitle: 'Stok berkurang otomatis & tercatat di Laporan Keluar-Masuk',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: PosPillChip(
                  label: 'Buah Rusak',
                  icon: Icons.warning_amber_rounded,
                  selected: _tab == 0,
                  color: NfColors.danger,
                  compact: true,
                  onTap: () => setState(() {
                    _tab = 0;
                    _prod = firstOrNullOf(widget.vm.products.where((x) => x.active && !x.isSupply));
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PosPillChip(
                  label: 'Pakai Bahan',
                  icon: Icons.inventory_rounded,
                  selected: _tab == 1,
                  color: const Color(0xFF7C3AED),
                  compact: true,
                  onTap: () => setState(() {
                    _tab = 1;
                    _prod = firstOrNullOf(widget.vm.products.where((x) => x.active && x.isSupply));
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _search = v.trim()),
            decoration: InputDecoration(
              hintText: _tab == 0 ? 'Cari buah...' : 'Cari bahan (plastik, keranjang, pita...)',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            PosEmptyCard(
              icon: Icons.inventory_2_outlined,
              title: _tab == 1 ? 'Belum ada item Bahan & Perlengkapan' : 'Produk tidak ditemukan',
              color: accent,
            )
          else ...[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => PosPillChip(
                  label: '${items[i].name} (${formatQtyUnit(items[i].stock, items[i].unit)})',
                  selected: _prod?.id == items[i].id,
                  color: accent,
                  compact: true,
                  onTap: () => setState(() => _prod = items[i]),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyCtrl,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Jumlah (${isGram ? 'Kg' : (p?.unit ?? 'Pcs')}) *',
                hintText: isGram ? 'Mis. 0.5' : 'Mis. 2',
              ),
            ),
            if (_tab == 0) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in _reasons)
                    PosPillChip(
                      label: r,
                      selected: _presetReason == r,
                      color: accent,
                      compact: true,
                      onTap: () => setState(() => _presetReason = r),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              decoration: InputDecoration(
                labelText: _tab == 0 ? 'Keterangan Tambahan (opsional)' : 'Keperluan Pemakaian',
                hintText: _tab == 0 ? 'Mis. Batch datang kemarin' : 'Mis. Packing parsel instansi',
              ),
            ),
            if (_tab == 0 && widget.vm.canSeeHpp && estLoss > 0) ...[
              const SizedBox(height: 10),
              PosCard(
                padding: const EdgeInsets.all(10),
                radius: 14,
                tintColor: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.07),
                child: Text(
                  'Estimasi Nilai Kerugian Modal (Owner): ${formatRupiah(estLoss)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: NfColors.danger,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            PosGradientButton(
              label: _tab == 0 ? 'Simpan Catatan Buah Rusak' : 'Simpan Pemakaian Bahan',
              icon: Icons.check_circle_rounded,
              colors: _tab == 0
                  ? const [Color(0xFFDC2626), Color(0xFFB91C1C)]
                  : const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
              loading: _saving,
              onTap: _submit,
            ),
          ],
          const SizedBox(height: 4),
          if (p != null)
            Text(
              'Stok saat ini: ${formatQtyUnit(p.stock, p.unit)}',
              style: TextStyle(fontSize: 11, color: muted),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. DAPUR: PRODUKSI JUS, RAKIT PARSEL & BONGKAR PARSEL
// ============================================================================
class PosKitchenSheet extends StatefulWidget {
  const PosKitchenSheet({
    super.key,
    required this.vm,
    this.initialMode = 0,
    this.initialProduct,
  });
  final PosViewModel vm;
  final int initialMode; // 0 = Produksi Jus, 1 = Rakit Parsel, 2 = Bongkar Parsel
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    int initialMode = 0,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosKitchenSheet(
          vm: vm,
          initialMode: initialMode,
          initialProduct: initialProduct,
        ),
      );

  @override
  State<PosKitchenSheet> createState() => _PosKitchenSheetState();
}

class _PosKitchenSheetState extends State<PosKitchenSheet> {
  late int _mode; // 0 = Produksi Jus, 1 = Rakit Parsel, 2 = Bongkar Parsel
  PosProduct? _target;
  final _countCtrl = TextEditingController(text: '1');
  final _serviceFeeCtrl = TextEditingController(text: '0');
  final List<PosRecipeIngredient> _ings = [];
  PosProduct? _pickIng;
  final _ingQtyCtrl = TextEditingController();
  bool _saving = false;

  List<PosProduct> get _targets => widget.vm.products.where((p) {
        if (!p.active) return false;
        if (_mode == 0) return p.isMadeToOrderJuice;
        return p.isParcel;
      }).toList();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode.clamp(0, 2);
    _initForMode(preferred: widget.initialProduct);
  }

  void _initForMode({PosProduct? preferred}) {
    final list = _targets;
    final matched = preferred != null
        ? firstOrNullOf(list.where((x) => x.id == preferred.id))
        : null;
    final t = matched ?? firstOrNullOf(list);
    _target = t;
    _ings.clear();
    if (t != null) {
      final rec = _mode == 0 ? t.juiceRecipe : t.parcelRecipe;
      _ings.addAll(rec);
    }
    _pickIng = firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isParcel));
  }

  @override
  void dispose() {
    _countCtrl.dispose();
    _serviceFeeCtrl.dispose();
    _ingQtyCtrl.dispose();
    super.dispose();
  }

  void _addIngredient() {
    final p = _pickIng;
    if (p == null) return;
    final raw = asDouble(_ingQtyCtrl.text.replaceAll(',', '.'));
    if (raw <= 0) {
      PosToast.show(context, 'Isi takaran bahan per 1 produk > 0.', isWarning: true);
      return;
    }
    setState(() {
      _ings.removeWhere((x) => x.id == p.id);
      _ings.add(PosRecipeIngredient(id: p.id, qty: raw, name: p.name));
      _ingQtyCtrl.clear();
    });
  }

  Future<void> _submit() async {
    final t = _target;
    if (t == null) {
      PosToast.show(context, 'Pilih produk tujuan terlebih dahulu.', isWarning: true);
      return;
    }
    final cnt = asInt(_countCtrl.text);
    if (cnt <= 0) {
      PosToast.show(context, 'Jumlah minimal 1.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      if (_mode == 2) {
        await widget.vm.disassembleParcelBatch(
          parcelProduct: t,
          count: cnt,
          restoreIngredients: _ings,
        );
        if (mounted) PosToast.show(context, 'Bongkar $cnt ${t.name} selesai & bahan kembali ke stok!');
      } else {
        await widget.vm.produceKitchenBatch(
          targetProduct: t,
          buildCount: cnt,
          ingredients: List<PosRecipeIngredient>.from(_ings),
          serviceFeePerUnit: asInt(_serviceFeeCtrl.text),
          isParcel: _mode == 1,
        );
        if (mounted) {
          PosToast.show(
            context,
            '${_mode == 1 ? 'Rakit' : 'Produksi'} $cnt ${t.name} berhasil masuk stok!',
          );
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF7C3AED);
    final targets = _targets;
    final rawMaterials = widget.vm.products.where((p) => p.active && p.id != _target?.id).toList();

    return _PosModalScaffold(
      icon: Icons.blender_rounded,
      color: accent,
      title: 'Dapur Produksi & Parsel',
      subtitle: 'Produksi Jus, Rakit Parsel, atau Bongkar Parsel secara atomik',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final m in const [
                (i: 0, l: 'Jus Buah'),
                (i: 1, l: 'Rakit Parsel'),
                (i: 2, l: 'Bongkar'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: PosPillChip(
                      label: m.l,
                      selected: _mode == m.i,
                      color: accent,
                      compact: true,
                      onTap: () => setState(() {
                        _mode = m.i;
                        _initForMode();
                      }),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (targets.isEmpty)
            PosEmptyCard(
              icon: Icons.local_cafe_outlined,
              title: _mode == 0
                  ? 'Belum ada produk kategori Jus Buah'
                  : 'Belum ada produk kategori Parsel',
              subtitle: 'Tambahkan produk terlebih dahulu lewat tombol + Produk di Tab Stok.',
              color: accent,
            )
          else ...[
            DropdownButtonFormField<String>(
              value: _target?.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _mode == 2 ? 'Parsel yang Dibongkar' : 'Produk Jadi Tujuan',
              ),
              items: targets
                  .map((p) => DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          '${p.name} (Stok: ${formatQtyUnit(p.stock, p.unit)})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (id) {
                final found = firstOrNullOf(targets.where((p) => p.id == id));
                if (found != null) {
                  setState(() {
                    _target = found;
                    _ings
                      ..clear()
                      ..addAll(_mode == 0 ? found.juiceRecipe : found.parcelRecipe);
                  });
                }
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _countCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _mode == 2 ? 'Jumlah Dibongkar' : 'Jumlah Dibuat',
                    ),
                  ),
                ),
                if (_mode != 2) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _serviceFeeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Biaya Jasa/Cup/Rakit',
                        prefixText: 'Rp ',
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            PosSectionHeader(
              title: _mode == 2
                  ? 'Komponen Bahan yang Dikembalikan ke Stok'
                  : 'Resep Bahan per 1 ${_target?.unit ?? 'Unit'}',
              badge: '${_ings.length}',
              color: accent,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    value: _pickIng?.id,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Pilih Buah / Bahan', isDense: true),
                    items: rawMaterials
                        .map((p) => DropdownMenuItem(
                              value: p.id,
                              child: Text('${p.name} (${p.unit})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (id) => setState(
                      () => _pickIng = firstOrNullOf(rawMaterials.where((p) => p.id == id)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _ingQtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Qty (${_pickIng?.unit ?? 'gr'})',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  onPressed: _addIngredient,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _ings.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Builder(builder: (_) {
                  final ing = _ings[i];
                  final mat = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
                  return PosCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    radius: 14,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            mat?.name ?? (ing.name.isNotEmpty ? ing.name : ing.id),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(
                          formatQtyUnit(ing.qty, mat?.unit ?? 'Gram'),
                          style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w800),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _ings.removeAt(i)),
                          icon: const Icon(Icons.close_rounded, size: 16, color: NfColors.danger),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            const SizedBox(height: 16),
            PosGradientButton(
              label: _mode == 2
                  ? 'Bongkar & Kembalikan Bahan'
                  : (_mode == 1 ? 'Rakit Parsel & Tambah Stok' : 'Produksi Jus Sekarang'),
              icon: Icons.check_circle_rounded,
              colors: const [accent, Color(0xFF5B21B6)],
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// 4. PROMO OBRAL & PECAH GRADE B
// ============================================================================
class PosObralGradeSheet extends StatefulWidget {
  const PosObralGradeSheet({super.key, required this.vm, this.initialProduct});
  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosObralGradeSheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosObralGradeSheet> createState() => _PosObralGradeSheetState();
}

class _PosObralGradeSheetState extends State<PosObralGradeSheet> {
  int _tab = 0; // 0 = Promo Obral, 1 = Pecah Grade B
  PosProduct? _source;
  PosProduct? _targetGradeB;
  final _priceCtrl = TextEditingController();
  final _moveQtyCtrl = TextEditingController();
  final _newNameCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _source = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isSupply));
    _syncSource();
  }

  void _syncSource() {
    final p = _source;
    if (p == null) return;
    _priceCtrl.text = '${(p.price * 0.75).round()}';
    _newNameCtrl.text = '${p.name} (Grade B)';
    _targetGradeB = firstOrNullOf(widget.vm.products.where(
      (x) => x.id != p.id && x.name.toLowerCase().contains('grade b') && x.name.toLowerCase().contains(p.name.split(' ').first.toLowerCase()),
    ));
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    _moveQtyCtrl.dispose();
    _newNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final p = _source;
    if (p == null) return;
    setState(() => _saving = true);
    try {
      if (_tab == 0) {
        final enable = !p.isObral;
        final pr = asDouble(_priceCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
        if (enable && pr <= 0) throw Exception('Masukkan harga promo obral > Rp 0.');
        await widget.vm.toggleProductObral(product: p, enableObral: enable, obralPrice: pr);
        if (mounted) {
          PosToast.show(
            context,
            enable ? '${p.name} masuk Promo Obral!' : 'Promo Obral ${p.name} ditutup.',
          );
        }
      } else {
        final raw = asDouble(_moveQtyCtrl.text.replaceAll(',', '.'));
        final baseQty = p.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
        final pr = asDouble(_priceCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
        await widget.vm.submitGradeBSplit(
          sourceProduct: p,
          existingGradeB: _targetGradeB,
          moveBaseQty: baseQty,
          gradeBPrice: pr,
          newGradeBName: _newNameCtrl.text.trim(),
        );
        if (mounted) PosToast.show(context, 'Pecah Grade B dari ${p.name} selesai!');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFEA580C);
    final fruits = widget.vm.products.where((p) => p.active && !p.isSupply).toList();
    final p = _source;
    final isGram = p?.unit.toLowerCase() == 'gram';

    return _PosModalScaffold(
      icon: Icons.local_offer_rounded,
      color: accent,
      title: 'Promo Obral & Pecah Grade B',
      subtitle: 'Cepat jual buah matang optimal tanpa merusak harga Grade A',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: PosPillChip(
                  label: 'Promo Obral',
                  selected: _tab == 0,
                  color: accent,
                  compact: true,
                  onTap: () => setState(() => _tab = 0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PosPillChip(
                  label: 'Pecah Grade B',
                  selected: _tab == 1,
                  color: const Color(0xFFD97706),
                  compact: true,
                  onTap: () => setState(() => _tab = 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: p?.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Pilih Buah Sumber'),
            items: fruits
                .map((x) => DropdownMenuItem(
                      value: x.id,
                      child: Text(
                        '${x.name} (${formatQtyUnit(x.stock, x.unit)})${x.isObral ? ' • OBRAL' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: (id) {
              final f = firstOrNullOf(fruits.where((x) => x.id == id));
              if (f != null) setState(() { _source = f; _syncSource(); });
            },
          ),
          if (p != null) ...[
            const SizedBox(height: 10),
            if (_tab == 0) ...[
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 14,
                tintColor: accent.withValues(alpha: isDark ? 0.14 : 0.07),
                child: Text(
                  p.isObral
                      ? 'Status saat ini: SEDANG OBRAL (${formatRupiah(p.price)}). Harga normal: ${formatRupiah(p.originalPrice > 0 ? p.originalPrice : p.price)}.'
                      : 'Harga normal saat ini: ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}.',
                  style: TextStyle(fontSize: 11.8, color: muted, fontWeight: FontWeight.w800),
                ),
              ),
              if (!p.isObral) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Harga Obral Baru / ${formatPriceUnitLabel(p.unit)}',
                    prefixText: 'Rp ',
                  ),
                ),
              ],
            ] else ...[
              TextField(
                controller: _moveQtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Jumlah Dipindah ke Grade B (${isGram ? 'Kg' : p.unit}) *',
                  hintText: isGram ? 'Mis. 3.5' : 'Mis. 5',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _priceCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Harga Jual Grade B / ${formatPriceUnitLabel(p.unit)}',
                  prefixText: 'Rp ',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                value: _targetGradeB?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Produk Tujuan Grade B'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('+ Buat produk Grade B baru otomatis'),
                  ),
                  ...fruits
                      .where((x) => x.id != p.id)
                      .map((x) => DropdownMenuItem<String?>(
                            value: x.id,
                            child: Text(x.name, overflow: TextOverflow.ellipsis),
                          )),
                ],
                onChanged: (id) => setState(
                  () => _targetGradeB =
                      id == null ? null : firstOrNullOf(fruits.where((x) => x.id == id)),
                ),
              ),
              if (_targetGradeB == null) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _newNameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Produk Grade B Baru'),
                ),
              ],
            ],
            const SizedBox(height: 16),
            PosGradientButton(
              label: _tab == 0
                  ? (p.isObral ? 'Tutup Promo Obral (Kembali Normal)' : 'Aktifkan Promo Obral')
                  : 'Pindahkan Stok ke Grade B',
              icon: Icons.check_circle_rounded,
              colors: const [accent, Color(0xFFC2410C)],
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// 5. MUTASI STOK ANTAR CABANG (`send` / `request` / `instant` [Owner Only!])
// ============================================================================
class PosBranchTransferSheet extends StatefulWidget {
  const PosBranchTransferSheet({
    super.key,
    required this.vm,
    this.initialTab = 0,
    this.initialProduct,
  });
  final PosViewModel vm;
  final int initialTab;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    int initialTab = 0,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosBranchTransferSheet(
          vm: vm,
          initialTab: initialTab,
          initialProduct: initialProduct,
        ),
      );

  @override
  State<PosBranchTransferSheet> createState() => _PosBranchTransferSheetState();
}

class _PosBranchTransferSheetState extends State<PosBranchTransferSheet> {
  late int _tab; // 0 = Daftar Mutasi, 1 = Buat Mutasi Baru
  String _mode = 'send'; // send | request | instant (Owner)
  String _otherBranchId = '';
  PosProduct? _pickProd;
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final List<PosStockTransferItem> _items = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 1);
    final others = widget.vm.settings.branches
        .where((b) => b.id != widget.vm.activeBranchId)
        .toList();
    if (others.isNotEmpty) _otherBranchId = others.first.id;
    _pickProd = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isHiddenInternal));
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _addItem() {
    final p = _pickProd;
    if (p == null) return;
    final raw = asDouble(_qtyCtrl.text.replaceAll(',', '.'));
    if (raw <= 0) {
      PosToast.show(context, 'Isi jumlah mutasi > 0.', isWarning: true);
      return;
    }
    final baseQty = p.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    setState(() {
      _items.removeWhere((x) => x.productId == p.id);
      _items.add(PosStockTransferItem(
        productId: p.id,
        name: p.name,
        unit: p.unit,
        qty: baseQty,
        cost: p.cost,
      ));
      _qtyCtrl.clear();
    });
  }

  Future<void> _createTransfer() async {
    if (_otherBranchId.isEmpty) {
      PosToast.show(context, 'Tambahkan cabang lain di Pengaturan terlebih dahulu.', isWarning: true);
      return;
    }
    if (_items.isEmpty) {
      PosToast.show(context, 'Tambahkan minimal 1 produk.', isWarning: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final from = _mode == 'request' ? _otherBranchId : widget.vm.activeBranchId;
      final to = _mode == 'request' ? widget.vm.activeBranchId : _otherBranchId;
      await widget.vm.submitStockTransfer(
        fromBranchId: from,
        toBranchId: to,
        mode: _mode,
        items: List<PosStockTransferItem>.from(_items),
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        setState(() {
          _items.clear();
          _noteCtrl.clear();
          _tab = 0;
        });
        PosToast.show(context, 'Dokumen mutasi antar cabang berhasil dibuat!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAction(Future<void> Function() fn, String okMsg) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (mounted) PosToast.show(context, okMsg);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF4F46E5);
    final others = vm.settings.branches.where((b) => b.id != vm.activeBranchId).toList();
    final curBranch = vm.activeBranchId.toLowerCase();

    return _PosModalScaffold(
      icon: Icons.compare_arrows_rounded,
      color: accent,
      title: 'Mutasi Stok Antar Cabang',
      subtitle: 'Cabang aktif: ${vm.activeBranch.name}',
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: PosPillChip(
                    label: 'Daftar Mutasi',
                    badge: '${vm.stockTransfers.length}',
                    selected: _tab == 0,
                    color: accent,
                    compact: true,
                    onTap: () => setState(() => _tab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PosPillChip(
                    label: '+ Buat Mutasi',
                    selected: _tab == 1,
                    color: const Color(0xFF0F766E),
                    compact: true,
                    onTap: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_tab == 0) ...[
              if (vm.stockTransfers.isEmpty)
                const PosEmptyCard(
                  icon: Icons.local_shipping_outlined,
                  title: 'Belum ada riwayat mutasi antar cabang',
                  subtitle: 'Gunakan tab "+ Buat Mutasi" untuk kirim atau minta stok ke cabang lain.',
                  color: accent,
                )
              else
                for (final t in vm.stockTransfers.take(25))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${vm.settings.branchById(t.fromBranchId).name} -> ${vm.settings.branchById(t.toBranchId).name}',
                                  style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                                ),
                              ),
                              PosStatusBadge(
                                label: t.status.toUpperCase(),
                                color: t.isReceived
                                    ? const Color(0xFF15803D)
                                    : (t.isCancelled
                                        ? NfColors.danger
                                        : (t.isInTransit ? const Color(0xFF0284C7) : const Color(0xFFD97706))),
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${t.transferCode} • ${formatDateTimeId(t.createdAt)} • ${t.items.length} produk',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                          const SizedBox(height: 6),
                          for (final it in t.items.take(5))
                            Text(
                              '• ${it.name}: ${formatQtyUnit(it.qty, it.unit)}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          if (t.note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text('Catatan: ${t.note}', style: TextStyle(fontSize: 11, color: muted)),
                            ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (t.isRequested && t.fromBranchId.toLowerCase() == curBranch)
                                PosPillChip(
                                  label: 'Kirim Sekarang',
                                  icon: Icons.send_rounded,
                                  selected: true,
                                  color: const Color(0xFF0284C7),
                                  compact: true,
                                  onTap: _busy
                                      ? () {}
                                      : () => _runAction(
                                            () => vm.dispatchStockTransfer(t.id),
                                            'Mutasi ${t.transferCode} dikirim!',
                                          ),
                                ),
                              if (t.isInTransit && t.toBranchId.toLowerCase() == curBranch)
                                PosPillChip(
                                  label: 'Timbang & Terima',
                                  icon: Icons.scale_rounded,
                                  selected: true,
                                  color: const Color(0xFF15803D),
                                  compact: true,
                                  onTap: _busy
                                      ? () {}
                                      : () async {
                                          final ctrls = <TextEditingController>[
                                            for (final it in t.items)
                                              TextEditingController(
                                                text: it.unit.toLowerCase() == 'gram'
                                                    ? (it.qty / 1000.0).toStringAsFixed(2)
                                                    : '${it.qty.round()}',
                                              ),
                                          ];
                                          final noteCtrl = TextEditingController(
                                            text: 'Diterima & ditimbang ulang di POS',
                                          );
                                          final ok = await NfMotion.showSmoothSheet<bool>(
                                            context: context,
                                            builder: (ctx) => SingleChildScrollView(
                                              padding: EdgeInsets.fromLTRB(
                                                18,
                                                14,
                                                18,
                                                MediaQuery.viewInsetsOf(ctx).bottom + 24,
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                                children: [
                                                  PosSectionHeader(
                                                    title: 'Timbang Ulang Terima Mutasi',
                                                    subtitle: 'Sesuaikan qty aktual jika ada buah susut di perjalanan (${t.transferCode})',
                                                    color: const Color(0xFF15803D),
                                                  ),
                                                  const SizedBox(height: 12),
                                                  for (var idx = 0; idx < t.items.length; idx++) ...[
                                                    TextField(
                                                      controller: ctrls[idx],
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: InputDecoration(
                                                        labelText: '${t.items[idx].name} (Dikirim ${formatQtyUnit(t.items[idx].qty, t.items[idx].unit)})',
                                                        suffixText: t.items[idx].unit.toLowerCase() == 'gram' ? 'Kg' : t.items[idx].unit,
                                                        isDense: true,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                  ],
                                                  TextField(
                                                    controller: noteCtrl,
                                                    decoration: const InputDecoration(
                                                      labelText: 'Catatan Penerimaan',
                                                      isDense: true,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 14),
                                                  PosGradientButton(
                                                    label: 'Konfirmasi Terima Stok Aktual',
                                                    icon: Icons.check_circle_rounded,
                                                    colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
                                                    onTap: () => Navigator.of(ctx).pop(true),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                          final received = <PosStockTransferItem>[];
                                          if (ok == true) {
                                            for (var idx = 0; idx < t.items.length; idx++) {
                                              final orig = t.items[idx];
                                              final v = asDouble(ctrls[idx].text.replaceAll(',', '.'));
                                              final baseQty = orig.unit.toLowerCase() == 'gram'
                                                  ? (v * 1000.0).roundToDouble()
                                                  : v.roundToDouble();
                                              received.add(PosStockTransferItem(
                                                productId: orig.productId,
                                                name: orig.name,
                                                unit: orig.unit,
                                                qty: baseQty < 0 ? 0 : baseQty,
                                                cost: orig.cost,
                                              ));
                                            }
                                          }
                                          final noteText = noteCtrl.text.trim();
                                          for (final c in ctrls) {
                                            c.dispose();
                                          }
                                          noteCtrl.dispose();
                                          if (ok == true && mounted) {
                                            await _runAction(
                                              () => vm.receiveStockTransfer(
                                                transfer: t,
                                                receivedItems: received,
                                                note: noteText.isEmpty ? 'Diterima di POS' : noteText,
                                              ),
                                              'Stok mutasi ${t.transferCode} masuk cabang ini!',
                                            );
                                          }
                                        },
                                ),
                              if (t.isRequested || t.isInTransit)
                                PosPillChip(
                                  label: 'Batalkan',
                                  icon: Icons.close_rounded,
                                  selected: false,
                                  color: NfColors.danger,
                                  compact: true,
                                  onTap: _busy
                                      ? () {}
                                      : () => _runAction(
                                            () => vm.cancelStockTransfer(
                                              t.id,
                                              reason: 'Dibatalkan dari POS Flutter',
                                            ),
                                            'Mutasi ${t.transferCode} dibatalkan.',
                                          ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
            ] else ...[
              if (others.isEmpty)
                const PosEmptyCard(
                  icon: Icons.storefront_outlined,
                  title: 'Hanya 1 Cabang Terdaftar',
                  subtitle: 'Tambahkan cabang ke-2 di Pengaturan Toko untuk memakai Mutasi Antar Cabang.',
                  color: accent,
                )
              else ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    PosPillChip(
                      label: 'Kirim Stok',
                      selected: _mode == 'send',
                      color: const Color(0xFF0284C7),
                      compact: true,
                      onTap: () => setState(() => _mode = 'send'),
                    ),
                    PosPillChip(
                      label: 'Minta Stok',
                      selected: _mode == 'request',
                      color: const Color(0xFFD97706),
                      compact: true,
                      onTap: () => setState(() => _mode = 'request'),
                    ),
                    if (vm.isStrictOwner)
                      PosPillChip(
                        label: 'Instan (Owner)',
                        selected: _mode == 'instant',
                        color: const Color(0xFF15803D),
                        compact: true,
                        onTap: () => setState(() => _mode = 'instant'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _otherBranchId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _mode == 'request' ? 'Minta dari Cabang' : 'Kirim ke Cabang',
                  ),
                  items: others
                      .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _otherBranchId = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<String>(
                        value: _pickProd?.id,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Pilih Produk', isDense: true),
                        items: vm.products
                            .where((p) => p.active && !p.isHiddenInternal)
                            .map((p) => DropdownMenuItem(
                                  value: p.id,
                                  child: Text(
                                    '${p.name} (${formatQtyUnit(p.stock, p.unit)})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (id) => setState(
                          () => _pickProd = firstOrNullOf(vm.products.where((p) => p.id == id)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _qtyCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: _pickProd?.unit.toLowerCase() == 'gram'
                              ? 'Kg'
                              : (_pickProd?.unit ?? 'Pcs'),
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(onPressed: _addItem, icon: const Icon(Icons.add_rounded)),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PosCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      radius: 14,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _items[i].name,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                          Text(
                            formatQtyUnit(_items[i].qty, _items[i].unit),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: accent),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() => _items.removeAt(i)),
                            icon: const Icon(Icons.close_rounded, size: 16, color: NfColors.danger),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Pengiriman (opsional)',
                    hintText: 'Mis. Dibawa kurir pagi',
                  ),
                ),
                const SizedBox(height: 16),
                PosGradientButton(
                  label: 'Proses Mutasi Cabang',
                  icon: Icons.send_rounded,
                  colors: const [accent, Color(0xFF3730A3)],
                  loading: _busy,
                  onTap: _createTransfer,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 6. EVENT CFD / BAZAR (BERANGKAT -> PULANG & SETOR OFFICE)
// ============================================================================
class PosCfdEventSheet extends StatefulWidget {
  const PosCfdEventSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<bool?> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosCfdEventSheet(vm: vm),
      );

  @override
  State<PosCfdEventSheet> createState() => _PosCfdEventSheetState();
}

class _PosCfdEventSheetState extends State<PosCfdEventSheet> {
  final _titleCtrl = TextEditingController();
  final _crewCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  PosProduct? _pickProd;
  final List<PosCfdItem> _draftItems = [];

  // Input Tutup Sesi CFD Aktif
  final _cashCtrl = TextEditingController(text: '0');
  final _qrisCtrl = TextEditingController(text: '0');
  final _expCtrl = TextEditingController(text: '0');
  final _closeNoteCtrl = TextEditingController();
  final Map<int, String> _retInputs = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl.text = 'CFD Minggu (${todayStrWib()})';
    _crewCtrl.text = widget.vm.profile?.name ?? '';
    _pickProd = firstOrNullOf(
      widget.vm.products.where((p) => p.active && !p.isSupply && p.stock > 0),
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _crewCtrl.dispose();
    _qtyCtrl.dispose();
    _cashCtrl.dispose();
    _qrisCtrl.dispose();
    _expCtrl.dispose();
    _closeNoteCtrl.dispose();
    super.dispose();
  }

  void _addDraft() {
    final p = _pickProd;
    if (p == null) return;
    final raw = asDouble(_qtyCtrl.text.replaceAll(',', '.'));
    if (raw <= 0) return;
    final baseQty = p.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    setState(() {
      _draftItems.removeWhere((x) => x.productId == p.id);
      _draftItems.add(PosCfdItem(
        productId: p.id,
        productName: p.name,
        unit: p.unit,
        unitCost: p.cost,
        unitPrice: p.price,
        broughtQty: baseQty,
      ));
      _qtyCtrl.clear();
    });
  }

  Future<void> _startCfd() async {
    setState(() => _busy = true);
    try {
      await widget.vm.startCfdSession(
        title: _titleCtrl.text.trim(),
        eventDate: todayStrWib(),
        crew: _crewCtrl.text.trim(),
        items: List<PosCfdItem>.from(_draftItems),
      );
      if (mounted) {
        setState(() => _draftItems.clear());
        PosToast.show(context, 'Event CFD dimulai! Stok toko sudah dipisahkan.');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeCfd(PosCfdSession sess) async {
    setState(() => _busy = true);
    try {
      final rets = <double>[];
      for (var i = 0; i < sess.items.length; i++) {
        final it = sess.items[i];
        final raw = asDouble((_retInputs[i] ?? '0').replaceAll(',', '.'));
        final base = it.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
        rets.add(base);
      }
      await widget.vm.closeCfdSession(
        session: sess,
        returnedBaseQtys: rets,
        cashTotal: asInt(_cashCtrl.text),
        qrisTotal: asInt(_qrisCtrl.text),
        expenseTotal: asInt(_expCtrl.text),
        closeNote: _closeNoteCtrl.text.trim(),
      );
      if (mounted) {
        _cashCtrl.text = '0';
        _qrisCtrl.text = '0';
        _expCtrl.text = '0';
        _closeNoteCtrl.clear();
        _retInputs.clear();
        PosToast.show(context, 'Rekap CFD selesai! Sisa stok dikembalikan & disetor ke Office.');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);
    final activeSess = firstOrNullOf(vm.cfdSessions.where((c) => c.isActive));
    final closedList = vm.cfdSessions.where((c) => !c.isActive).take(6).toList();
    final fruits = vm.products.where((p) => p.active && !p.isSupply && p.stock > 0).toList();

    return _PosModalScaffold(
      icon: Icons.festival_rounded,
      color: accent,
      title: 'Event CFD / Bazar Luar Toko',
      subtitle: 'Pisahkan stok berangkat, kembalikan sisa pulang & setor kas otomatis',
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (activeSess != null) ...[
              PosCard(
                padding: const EdgeInsets.all(14),
                radius: 18,
                tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.09),
                borderColor: const Color(0xFFD97706).withValues(alpha: 0.35),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const PosStatusBadge(label: 'SEDANG BERLANGSUNG', color: Color(0xFFD97706)),
                        const Spacer(),
                        Text(activeSess.eventDate, style: TextStyle(fontSize: 11, color: muted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${activeSess.title} • Tim: ${activeSess.crew}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Input Sisa Buah yang Kembali ke Toko (0 bila habis laku):',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < activeSess.items.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    activeSess.items[i].productName,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    'Dibawa: ${formatQtyUnit(activeSess.items[i].broughtQty, activeSess.items[i].unit)}',
                                    style: TextStyle(fontSize: 10.5, color: muted),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                initialValue: _retInputs[i] ?? '0',
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText:
                                      'Sisa (${activeSess.items[i].unit.toLowerCase() == 'gram' ? 'Kg' : activeSess.items[i].unit})',
                                  isDense: true,
                                ),
                                onChanged: (v) => _retInputs[i] = v,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _cashCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Tunai CFD', prefixText: 'Rp ', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _qrisCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'QRIS CFD', prefixText: 'Rp ', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _expCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Biaya Parkir / Lapak', prefixText: 'Rp ', isDense: true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _closeNoteCtrl,
                      decoration: const InputDecoration(labelText: 'Catatan Pulang CFD (opsional)', isDense: true),
                    ),
                    const SizedBox(height: 12),
                    PosGradientButton(
                      label: 'Selesaikan CFD & Kembalikan Sisa Stok',
                      icon: Icons.check_circle_rounded,
                      colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
                      loading: _busy,
                      onTap: () => _closeCfd(activeSess),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ] else ...[
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Nama Event / CFD'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _crewCtrl,
                decoration: const InputDecoration(labelText: 'Petugas / Tim Lapangan'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      value: _pickProd?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Buah Dibawa', isDense: true),
                      items: fruits
                          .map((p) => DropdownMenuItem(
                                value: p.id,
                                child: Text('${p.name} (${formatQtyUnit(p.stock, p.unit)})', overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (id) => setState(
                        () => _pickProd = firstOrNullOf(fruits.where((p) => p.id == id)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: _pickProd?.unit.toLowerCase() == 'gram' ? 'Kg' : (_pickProd?.unit ?? 'Pcs'),
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(onPressed: _addDraft, icon: const Icon(Icons.add_rounded)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _draftItems.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PosCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    radius: 14,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _draftItems[i].productName,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(
                          formatQtyUnit(_draftItems[i].broughtQty, _draftItems[i].unit),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: accent),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _draftItems.removeAt(i)),
                          icon: const Icon(Icons.close_rounded, size: 16, color: NfColors.danger),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              PosGradientButton(
                label: 'Catat Berangkat CFD (${_draftItems.length} Buah)',
                icon: Icons.rocket_launch_rounded,
                colors: const [accent, Color(0xFF15803D)],
                loading: _busy,
                onTap: _startCfd,
              ),
              const SizedBox(height: 16),
            ],
            if (closedList.isNotEmpty) ...[
              const PosSectionHeader(title: 'Riwayat Event CFD Selesai', color: accent),
              const SizedBox(height: 8),
              for (final s in closedList)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PosCard(
                    padding: const EdgeInsets.all(12),
                    radius: 14,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${s.title} (${s.eventDate})', style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                              Text(
                                'Tunai ${formatShortRupiah(s.cashTotal)} • QRIS ${formatShortRupiah(s.qrisTotal)} • Tim ${s.crew}',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatRupiah(s.grossSales),
                              style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900, color: accent),
                            ),
                            if (vm.canSeeHpp)
                              Text(
                                'Laba ${formatShortRupiah(s.netProfit)}',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 7. TITIP (KEEP) & GARANSI / RETUR DURIAN
// ============================================================================
class PosDurianHoldsSheet extends StatefulWidget {
  const PosDurianHoldsSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<bool?> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosDurianHoldsSheet(vm: vm),
      );

  @override
  State<PosDurianHoldsSheet> createState() => _PosDurianHoldsSheetState();
}

class _PosDurianHoldsSheetState extends State<PosDurianHoldsSheet> {
  String _filter = 'active'; // active | done
  String _type = 'keep'; // keep | retur
  String _payStatus = 'Lunas';
  final _custCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _pickupCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _custCtrl.dispose();
    _phoneCtrl.dispose();
    _itemCtrl.dispose();
    _priceCtrl.dispose();
    _pickupCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.vm.saveDurianHold(
        holdType: _type,
        customerName: _custCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim(),
        itemLabel: _itemCtrl.text.trim(),
        totalPrice: asInt(_priceCtrl.text),
        paymentStatus: _payStatus,
        pickupEst: _pickupCtrl.text.trim(),
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        _custCtrl.clear();
        _phoneCtrl.clear();
        _itemCtrl.clear();
        _priceCtrl.clear();
        _pickupCtrl.clear();
        _noteCtrl.clear();
        PosToast.show(context, 'Catatan Keep / Garansi Durian tersimpan!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFD97706);

    return _PosModalScaffold(
      icon: Icons.workspace_premium_rounded,
      color: accent,
      title: 'Titip (Keep) & Garansi Durian',
      subtitle: 'Kelola durian titipan di chiller & antrean tukar garansi rasa',
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final rows = vm.durianHolds
              .where((h) => _filter == 'active' ? h.isActive : !h.isActive)
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PosPillChip(
                            label: 'Titip / Keep',
                            selected: _type == 'keep',
                            color: accent,
                            compact: true,
                            onTap: () => setState(() => _type = 'keep'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosPillChip(
                            label: 'Garansi / Retur',
                            selected: _type == 'retur',
                            color: NfColors.danger,
                            compact: true,
                            onTap: () => setState(() => _type = 'retur'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _custCtrl,
                            decoration: const InputDecoration(labelText: 'Nama Pelanggan *', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(labelText: 'No. WA', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _itemCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Jenis & Berat Durian *',
                        hintText: 'Mis. Durian Bawor 2,4 Kg (kupas mika)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Nominal', prefixText: 'Rp ', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _payStatus,
                            decoration: const InputDecoration(labelText: 'Status Bayar', isDense: true),
                            items: const [
                              DropdownMenuItem(value: 'Lunas', child: Text('Lunas')),
                              DropdownMenuItem(value: 'DP', child: Text('DP')),
                              DropdownMenuItem(value: 'Belum Bayar', child: Text('Belum Bayar')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _payStatus = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _pickupCtrl,
                            decoration: const InputDecoration(labelText: 'Est. Ambil', hintText: 'Sore jam 17', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _noteCtrl,
                            decoration: const InputDecoration(labelText: 'Catatan', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PosGradientButton(
                      label: 'Simpan Catatan Durian',
                      icon: Icons.add_task_rounded,
                      colors: const [accent, Color(0xFFB45309)],
                      height: 44,
                      loading: _saving,
                      onTap: _save,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  PosPillChip(
                    label: 'Aktif di Toko',
                    badge: '${vm.activeDurianHoldsCount}',
                    selected: _filter == 'active',
                    color: accent,
                    compact: true,
                    onTap: () => setState(() => _filter = 'active'),
                  ),
                  const SizedBox(width: 8),
                  PosPillChip(
                    label: 'Sudah Selesai',
                    selected: _filter == 'done',
                    color: const Color(0xFF15803D),
                    compact: true,
                    onTap: () => setState(() => _filter = 'done'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                PosEmptyCard(
                  icon: Icons.workspace_premium_outlined,
                  title: _filter == 'active' ? 'Tidak ada durian titip aktif' : 'Belum ada riwayat selesai',
                  color: accent,
                )
              else
                for (final h in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      borderColor: h.isRetur ? NfColors.danger.withValues(alpha: 0.32) : null,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    PosStatusBadge(
                                      label: h.isRetur ? 'GARANSI' : 'KEEP',
                                      color: h.isRetur ? NfColors.danger : accent,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        h.customerName,
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(h.itemLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                Text(
                                  '${formatRupiah(h.totalPrice)} (${h.paymentStatus}) • Ambil: ${h.pickupEst}',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          if (h.isActive)
                            PosPillChip(
                              label: 'Selesai',
                              icon: Icons.check_rounded,
                              selected: true,
                              color: const Color(0xFF15803D),
                              compact: true,
                              onTap: () async {
                                await vm.markDurianHoldDone(h);
                                if (mounted) PosToast.show(context, 'Ditandai sudah diambil / selesai!');
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 8. KARTU STOK PER PRODUK (`nf_get_stock_card`)
// ============================================================================
class PosStockCardSheet extends StatefulWidget {
  const PosStockCardSheet({super.key, required this.vm, required this.product});
  final PosViewModel vm;
  final PosProduct product;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosProduct product,
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosStockCardSheet(vm: vm, product: product),
      );

  @override
  State<PosStockCardSheet> createState() => _PosStockCardSheetState();
}

class _PosStockCardSheetState extends State<PosStockCardSheet> {
  bool _loading = true;
  List<PosStockMovement> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.vm.loadProductStockCard(widget.product.id);
    if (mounted) {
      setState(() {
        _rows = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final p = widget.product;
    final accent = PosTabMood.stok.accent;

    return _PosModalScaffold(
      icon: Icons.history_rounded,
      color: accent,
      title: 'Kartu Stok • ${p.name}',
      subtitle: 'Saldo live: ${formatQtyUnit(p.stock, p.unit)}',
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 42),
              child: Center(child: NfFruitMorphLoader(size: 38)),
            )
          : _rows.isEmpty
              ? PosEmptyCard(
                  icon: Icons.receipt_long_outlined,
                  title: 'Belum ada riwayat kartu stok di server',
                  subtitle: 'Setiap penjualan, kulakan, timbang ulang, dan waste otomatis tercatat di sini.',
                  color: accent,
                )
              : Column(
                  children: [
                    for (final m in _rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: PosCard(
                          padding: const EdgeInsets.all(11),
                          radius: 14,
                          child: Row(
                            children: [
                              PosSquircleIcon(
                                icon: m.deltaQty >= 0
                                    ? Icons.south_west_rounded
                                    : Icons.north_east_rounded,
                                color: m.deltaQty >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                                size: 34,
                                iconSize: 17,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.reason,
                                      style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      '${formatDateTimeId(m.createdAt)} • ${m.actor}',
                                      style: TextStyle(fontSize: 10.6, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${m.deltaQty >= 0 ? '+' : ''}${formatQtyUnit(m.deltaQty, p.unit)}',
                                    style: TextStyle(
                                      fontSize: 12.4,
                                      fontWeight: FontWeight.w900,
                                      color: m.deltaQty >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                                    ),
                                  ),
                                  Text(
                                    'Sisa ${formatQtyUnit(m.stockAfter, p.unit)}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: m.stockAfter < 0 ? NfColors.danger : muted,
                                      fontWeight: FontWeight.w700,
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
    );
  }
}

/// Kerangka dasar bottom sheet seragam & halus untuk semua sheet operasional Stok.
class _PosModalScaffold extends StatelessWidget {
  const _PosModalScaffold({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 28,
        ),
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
              PosSquircleIcon(icon: icon, color: color, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15.8, fontWeight: FontWeight.w900)),
                    Text(subtitle, style: TextStyle(fontSize: 11.2, color: muted)),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
