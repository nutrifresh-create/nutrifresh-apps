import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_picker_sheet.dart';

export 'pos_kitchen_sheet.dart';

// ============================================================================
// 1. TIMBANG ULANG / STOCK OPNAME (SEARCHABLE + GRAM/KG + SURPLUS/SUSUT + OWNER RP)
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
  String _unitMode = 'Kg'; // 'Kg' | 'Gram'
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
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram && _unitMode == 'Gram') {
      _physCtrl.text = formatIntThousands(p.stock.round());
    } else if (isGram) {
      final kg = p.stock / 1000.0;
      _physCtrl.text = kg == kg.roundToDouble() ? '${kg.round()}' : kg.toStringAsFixed(2);
    } else {
      final v = p.stock;
      _physCtrl.text = v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
    }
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
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram && _unitMode == 'Gram') {
      return parseFormattedInt(_physCtrl.text).toDouble();
    }
    final raw = parseFormattedDecimal(_physCtrl.text);
    return isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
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
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0284C7);
    final p = _selected;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final delta = p != null ? (_physBase - p.stock) : 0.0;
    final estDeltaRp = p != null ? ((delta.abs() / unitDivisor(p.unit)) * p.cost).round() : 0;
    final allProducts = vm.products.where((x) => x.active && !x.isHiddenInternal).toList();

    return _PosModalScaffold(
      icon: Icons.scale_rounded,
      color: accent,
      title: 'Timbang Ulang / Stock Opname',
      subtitle: 'Mendukung selisih lebih (+) maupun susut (−) secara atomik',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PosProductPickerTrigger(
            selected: p,
            label: 'Pilih Produk yang Ditimbang Ulang',
            accent: accent,
            onTap: () async {
              final chosen = await PosProductPickerSheet.show(
                context,
                products: allProducts,
                selected: p,
                title: 'Pilih Produk Opname',
                accent: accent,
                prioritizeMinus: true,
              );
              if (chosen != null && mounted) {
                setState(() {
                  _selected = chosen;
                  _syncDefaultPhys();
                });
              }
            },
          ),
          if (p != null) ...[
            const SizedBox(height: 12),
            PosCard(
              padding: const EdgeInsets.all(12),
              radius: 16,
              tintColor: accent.withValues(alpha: isDark ? 0.14 : 0.07),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                  if (vm.canSeeHpp && delta != 0 && estDeltaRp > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      delta < 0
                          ? 'Estimasi Nilai Kerugian Susut (Owner): ${formatRupiah(estDeltaRp)}'
                          : 'Estimasi Nilai Surplus Stok (Owner): +${formatRupiah(estDeltaRp)}',
                      style: TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w900,
                        color: delta < 0 ? NfColors.danger : const Color(0xFF15803D),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _physCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: (isGram && _unitMode == 'Gram')
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: (isGram && _unitMode == 'Gram')
                        ? const [NfThousandsInputFormatter(maxDigits: 7)]
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Hasil Timbang Fisik Nyata (${isGram ? _unitMode : p.unit}) *',
                      prefixIcon: const Icon(Icons.balance_rounded, size: 19),
                    ),
                  ),
                ),
                if (isGram) ...[
                  const SizedBox(width: 8),
                  PosGramKgToggle(
                    unitMode: _unitMode,
                    accent: accent,
                    onChanged: (u) => setState(() {
                      _unitMode = u;
                      _syncDefaultPhys();
                    }),
                  ),
                ],
              ],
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
// 2. BUAH RUSAK (WASTE — DEFAULT GRAM!) & PEMAKAIAN BAHAN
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
  String _unitMode = 'Gram'; // Default GRAM sesuai timbangan toko untuk buah busuk!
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

  double _computeBaseQty(PosProduct? p) {
    if (p == null) return 0;
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram && _unitMode == 'Gram') {
      return parseFormattedInt(_qtyCtrl.text).toDouble();
    }
    final raw = parseFormattedDecimal(_qtyCtrl.text);
    return isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
  }

  Future<void> _submit() async {
    final p = _prod;
    if (p == null) {
      PosToast.show(context, 'Pilih produk terlebih dahulu.', isWarning: true);
      return;
    }
    final baseQty = _computeBaseQty(p);
    if (baseQty <= 0) {
      PosToast.show(context, 'Jumlah harus lebih dari 0.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      if (_tab == 0) {
        final reason = _reasonCtrl.text.trim().isNotEmpty
            ? '$_presetReason — ${_reasonCtrl.text.trim()}'
            : _presetReason;
        await widget.vm.submitWasteLog(product: p, wasteBaseQty: baseQty, reason: reason);
        if (mounted) PosToast.show(context, 'Buah rusak ${p.name} (${formatQtyUnit(baseQty, p.unit)}) dicatat!');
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
      return p.active && !p.isHiddenInternal;
    }).toList();

    final p = _prod;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final baseQty = _computeBaseQty(p);
    final estLoss = p != null ? ((baseQty / unitDivisor(p.unit)) * p.cost).round() : 0;

    return _PosModalScaffold(
      icon: _tab == 0 ? Icons.delete_sweep_rounded : Icons.category_rounded,
      color: accent,
      title: _tab == 0 ? 'Catat Buah Rusak / Waste' : 'Catat Pemakaian Bahan',
      subtitle: 'Default satuan Gram untuk buah busuk — stok otomatis berkurang',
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
                    _qtyCtrl.clear();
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
                    _qtyCtrl.clear();
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            PosEmptyCard(
              icon: Icons.inventory_2_outlined,
              title: _tab == 1 ? 'Belum ada item Bahan & Perlengkapan' : 'Produk belum tersedia',
              color: accent,
            )
          else ...[
            PosProductPickerTrigger(
              selected: p,
              label: _tab == 0 ? 'Pilih Buah Rusak / Busuk' : 'Pilih Bahan & Perlengkapan',
              placeholder: _tab == 0 ? 'Ketuk cari buah...' : 'Ketuk cari plastik, mika, pita...',
              accent: accent,
              onTap: () async {
                final chosen = await PosProductPickerSheet.show(
                  context,
                  products: items,
                  selected: p,
                  title: _tab == 0 ? 'Pilih Buah Rusak' : 'Pilih Bahan Dipakai',
                  accent: accent,
                );
                if (chosen != null && mounted) {
                  setState(() {
                    _prod = chosen;
                    _qtyCtrl.clear();
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: (isGram && _unitMode == 'Gram')
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: (isGram && _unitMode == 'Gram')
                        ? const [NfThousandsInputFormatter(maxDigits: 6)]
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Jumlah (${isGram ? _unitMode : (p?.unit ?? 'Pcs')}) *',
                      hintText: isGram ? (_unitMode == 'Gram' ? 'Mis. 350 atau 1.250' : 'Mis. 0.5') : 'Mis. 2',
                    ),
                  ),
                ),
                if (isGram) ...[
                  const SizedBox(width: 8),
                  PosGramKgToggle(
                    unitMode: _unitMode,
                    accent: accent,
                    onChanged: (u) => setState(() {
                      _unitMode = u;
                      _qtyCtrl.clear();
                    }),
                  ),
                ],
              ],
            ),
            if (isGram && baseQty > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Akan memotong stok: ${formatQtyUnit(baseQty, p!.unit)}',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent),
              ),
            ],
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
          const SizedBox(height: 6),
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
// 3. PROMO OBRAL (SEBAGIAN / SELURUH + % DISKON + PREVIEW CORET) & PECAH GRADE B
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
  bool _obralPartialMode = false; // false = Obral Seluruh Produk, true = Obral Sebagian Stok ([OBRAL])
  String _discountInputMode = 'rp'; // 'rp' | 'pct'
  String _qtyUnitMode = 'Kg'; // 'Kg' | 'Gram'

  PosProduct? _source;
  PosProduct? _targetGradeB;
  final _priceCtrl = TextEditingController();
  final _pctCtrl = TextEditingController(text: '25');
  final _moveQtyCtrl = TextEditingController();
  final _gradeBCostCtrl = TextEditingController();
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
    final suggested = ((p.price * 0.75) / 500).round() * 500;
    _priceCtrl.text = formatIntThousands(suggested > 0 ? suggested : (p.price * 0.75).round());
    _pctCtrl.text = '25';
    _gradeBCostCtrl.text = p.cost > 0 ? formatIntThousands(p.cost.round()) : '';
    _newNameCtrl.text = '${p.name} (Grade B)';
    _targetGradeB = firstOrNullOf(widget.vm.products.where(
      (x) =>
          x.id != p.id &&
          x.name.toLowerCase().contains('grade b') &&
          x.name.toLowerCase().contains(p.name.split(' ').first.toLowerCase()),
    ));
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    _pctCtrl.dispose();
    _moveQtyCtrl.dispose();
    _gradeBCostCtrl.dispose();
    _newNameCtrl.dispose();
    super.dispose();
  }

  double get _computedObralPrice {
    final p = _source;
    if (p == null) return 0;
    if (_discountInputMode == 'pct') {
      final pct = parseFormattedDecimal(_pctCtrl.text).clamp(0.0, 95.0);
      final raw = p.price * (1.0 - pct / 100.0);
      return ((raw / 500.0).round() * 500).toDouble();
    }
    return parseFormattedInt(_priceCtrl.text).toDouble();
  }

  double _computeMoveBaseQty(PosProduct p) {
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram && _qtyUnitMode == 'Gram') {
      return parseFormattedInt(_moveQtyCtrl.text).toDouble();
    }
    final raw = parseFormattedDecimal(_moveQtyCtrl.text);
    return isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
  }

  Future<void> _submit() async {
    final p = _source;
    if (p == null) return;
    setState(() => _saving = true);
    try {
      if (_tab == 0) {
        if (_obralPartialMode && !p.isObral) {
          final baseQty = _computeMoveBaseQty(p);
          final pr = _computedObralPrice;
          if (baseQty <= 0) throw Exception('Masukkan jumlah stok yang diobral > 0.');
          if (pr <= 0) throw Exception('Harga promo obral harus lebih dari Rp 0.');
          final created = await widget.vm.splitPartialObralPromo(
            sourceProduct: p,
            moveBaseQty: baseQty,
            obralPrice: pr,
          );
          if (mounted) {
            PosToast.show(
              context,
              'Stok ${formatQtyUnit(baseQty, p.unit)} dipisah ke "${created.name}" (${formatRupiah(pr)})!',
            );
          }
        } else {
          final enable = !p.isObral;
          final pr = _computedObralPrice;
          if (enable && pr <= 0) throw Exception('Masukkan harga promo obral > Rp 0.');
          await widget.vm.toggleProductObral(product: p, enableObral: enable, obralPrice: pr);
          if (mounted) {
            PosToast.show(
              context,
              enable ? '${p.name} masuk Promo Obral (${formatRupiah(pr)})!' : 'Promo Obral ${p.name} ditutup.',
            );
          }
        }
      } else {
        final baseQty = _computeMoveBaseQty(p);
        final pr = parseFormattedInt(_priceCtrl.text).toDouble();
        final customCost = widget.vm.canSeeHpp ? parseFormattedInt(_gradeBCostCtrl.text).toDouble() : null;
        await widget.vm.submitGradeBSplit(
          sourceProduct: p,
          existingGradeB: _targetGradeB,
          moveBaseQty: baseQty,
          gradeBPrice: pr,
          customCost: customCost != null && customCost > 0 ? customCost : null,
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
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFEA580C);
    final fruits = vm.products.where((p) => p.active && !p.isSupply).toList();
    final p = _source;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final previewObral = _computedObralPrice;
    final pctSaved = (p != null && p.price > 0 && previewObral > 0 && previewObral < p.price)
        ? (((p.price - previewObral) / p.price) * 100).round()
        : 0;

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
          PosProductPickerTrigger(
            selected: p,
            label: 'Pilih Buah Sumber',
            accent: accent,
            onTap: () async {
              final chosen = await PosProductPickerSheet.show(
                context,
                products: fruits,
                selected: p,
                title: 'Pilih Buah Sumber',
                accent: accent,
              );
              if (chosen != null && mounted) {
                setState(() {
                  _source = chosen;
                  _syncSource();
                });
              }
            },
          ),
          if (p != null) ...[
            const SizedBox(height: 10),
            if (_tab == 0) ...[
              if (p.isObral)
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 14,
                  tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                  child: Text(
                    'Status saat ini: SEDANG OBRAL (${formatRupiah(p.price)}). Harga normal: ${formatRupiah(p.originalPrice > 0 ? p.originalPrice : p.price)}.',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                )
              else ...[
                // Pilihan Obral Sebagian vs Seluruh Produk
                Row(
                  children: [
                    Expanded(
                      child: PosPillChip(
                        label: 'Sebagian Stok',
                        icon: Icons.call_split_rounded,
                        selected: _obralPartialMode,
                        color: accent,
                        compact: true,
                        onTap: () => setState(() => _obralPartialMode = true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: PosPillChip(
                        label: 'Seluruh Produk',
                        icon: Icons.local_offer_rounded,
                        selected: !_obralPartialMode,
                        color: accent,
                        compact: true,
                        onTap: () => setState(() => _obralPartialMode = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_obralPartialMode) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _moveQtyCtrl,
                          onChanged: (_) => setState(() {}),
                          keyboardType: (isGram && _qtyUnitMode == 'Gram')
                              ? TextInputType.number
                              : const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: (isGram && _qtyUnitMode == 'Gram')
                              ? const [NfThousandsInputFormatter(maxDigits: 6)]
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Stok Dipisah ke [OBRAL] (${isGram ? _qtyUnitMode : p.unit}) *',
                            hintText: isGram ? (_qtyUnitMode == 'Gram' ? 'Mis. 1.500' : 'Mis. 2.5') : 'Mis. 4',
                            isDense: true,
                          ),
                        ),
                      ),
                      if (isGram) ...[
                        const SizedBox(width: 6),
                        PosGramKgToggle(
                          unitMode: _qtyUnitMode,
                          accent: accent,
                          onChanged: (u) => setState(() {
                            _qtyUnitMode = u;
                            _moveQtyCtrl.clear();
                          }),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    PosPillChip(
                      label: 'Isi Rp',
                      selected: _discountInputMode == 'rp',
                      color: const Color(0xFF0F766E),
                      compact: true,
                      onTap: () => setState(() => _discountInputMode = 'rp'),
                    ),
                    const SizedBox(width: 6),
                    PosPillChip(
                      label: 'Diskon %',
                      selected: _discountInputMode == 'pct',
                      color: const Color(0xFF0F766E),
                      compact: true,
                      onTap: () => setState(() => _discountInputMode = 'pct'),
                    ),
                    const Spacer(),
                    for (final pct in const [10, 20, 30, 50]) ...[
                      GestureDetector(
                        onTap: () {
                          NfMotion.tap();
                          setState(() {
                            _discountInputMode = 'pct';
                            _pctCtrl.text = '$pct';
                            _priceCtrl.text = formatIntThousands(_computedObralPrice.round());
                          });
                        },
                        child: Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.20 : 0.10),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '-$pct%',
                            style: const TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: accent),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (_discountInputMode == 'pct')
                  TextField(
                    controller: _pctCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Persentase Diskon Obral (%)',
                      suffixText: '%',
                      isDense: true,
                    ),
                  )
                else
                  TextField(
                    controller: _priceCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    inputFormatters: const [NfThousandsInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'Harga Obral Baru / ${formatPriceUnitLabel(p.unit)}',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                  ),
                const SizedBox(height: 10),
                // Live Strikethrough Price Preview
                PosCard(
                  padding: const EdgeInsets.all(11),
                  radius: 14,
                  tintColor: accent.withValues(alpha: isDark ? 0.18 : 0.08),
                  borderColor: accent.withValues(alpha: 0.35),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _obralPartialMode ? 'Preview Produk [OBRAL] ${p.name}' : 'Preview Harga di Kasir & Katalog',
                              style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Text(
                                  formatRupiah(p.price),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: muted,
                                    decoration: TextDecoration.lineThrough,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${formatRupiah(previewObral)}/${formatPriceUnitLabel(p.unit)}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (pctSaved > 0)
                        PosStatusBadge(label: 'HEMAT $pctSaved%', color: NfColors.danger),
                    ],
                  ),
                ),
              ],
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _moveQtyCtrl,
                      keyboardType: (isGram && _qtyUnitMode == 'Gram')
                          ? TextInputType.number
                          : const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: (isGram && _qtyUnitMode == 'Gram')
                          ? const [NfThousandsInputFormatter(maxDigits: 6)]
                          : null,
                      decoration: InputDecoration(
                        labelText: 'Jumlah Dipindah ke Grade B (${isGram ? _qtyUnitMode : p.unit}) *',
                        hintText: isGram ? (_qtyUnitMode == 'Gram' ? 'Mis. 3.500' : 'Mis. 3.5') : 'Mis. 5',
                        isDense: true,
                      ),
                    ),
                  ),
                  if (isGram) ...[
                    const SizedBox(width: 6),
                    PosGramKgToggle(
                      unitMode: _qtyUnitMode,
                      accent: const Color(0xFFD97706),
                      onChanged: (u) => setState(() {
                        _qtyUnitMode = u;
                        _moveQtyCtrl.clear();
                      }),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [NfThousandsInputFormatter()],
                      decoration: InputDecoration(
                        labelText: 'Harga Jual Grade B / ${formatPriceUnitLabel(p.unit)}',
                        prefixText: 'Rp ',
                        isDense: true,
                      ),
                    ),
                  ),
                  if (vm.canSeeHpp) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _gradeBCostCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'HPP Modal (Owner)',
                          prefixText: 'Rp ',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: PosProductPickerTrigger(
                      selected: _targetGradeB,
                      label: 'Produk Tujuan Grade B',
                      placeholder: '+ Buat produk Grade B baru (Auto PLU 5-digit)',
                      accent: const Color(0xFFD97706),
                      onTap: () async {
                        final chosen = await PosProductPickerSheet.show(
                          context,
                          products: fruits.where((x) => x.id != p.id).toList(),
                          selected: _targetGradeB,
                          title: 'Pilih Produk Tujuan Grade B',
                          accent: const Color(0xFFD97706),
                        );
                        if (chosen != null && mounted) {
                          setState(() => _targetGradeB = chosen);
                        }
                      },
                    ),
                  ),
                  if (_targetGradeB != null)
                    IconButton(
                      tooltip: 'Buat Produk Baru',
                      onPressed: () => setState(() => _targetGradeB = null),
                      icon: const Icon(Icons.close_rounded, color: NfColors.danger),
                    ),
                ],
              ),
              if (_targetGradeB == null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final lbl in const ['Grade B', 'Grade C', 'Sortir Matang'])
                      PosPillChip(
                        label: lbl,
                        selected: _newNameCtrl.text.contains(lbl),
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () => setState(() => _newNameCtrl.text = '${p.name} ($lbl)'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _newNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Produk Grade B Baru (PLU 5-digit dibuat otomatis)',
                    isDense: true,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 16),
            PosGradientButton(
              label: _tab == 0
                  ? (p.isObral
                      ? 'Tutup Promo Obral (Kembali Normal)'
                      : (_obralPartialMode ? 'Pisah & Terbitkan [OBRAL]' : 'Aktifkan Promo Obral'))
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
// 4. MUTASI STOK ANTAR CABANG (3 TAB: MASUK/AKTIF | BUAT MUTASI | RIWAYAT + SUSUT)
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
  late int _tab; // 0 = Masuk & Aktif, 1 = Buat Mutasi, 2 = Riwayat
  String _mode = 'send'; // send | request | instant (Owner)
  String _fromBranchId = '';
  String _toBranchId = '';
  PosProduct? _pickProd;
  String _unitMode = 'Kg'; // 'Kg' | 'Gram'
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final List<PosStockTransferItem> _items = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _syncDefaultBranches('send');
    _pickProd = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isHiddenInternal));
  }

  void _syncDefaultBranches(String mode) {
    final active = widget.vm.activeBranchId;
    final others = widget.vm.settings.branches.where((b) => b.id != active).toList();
    final otherId = others.isNotEmpty ? others.first.id : active;
    if (mode == 'request') {
      _fromBranchId = otherId;
      _toBranchId = active;
    } else {
      _fromBranchId = active;
      _toBranchId = otherId;
    }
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
    final isGram = p.unit.toLowerCase() == 'gram';
    final double baseQty;
    if (isGram && _unitMode == 'Gram') {
      baseQty = parseFormattedInt(_qtyCtrl.text).toDouble();
    } else {
      final raw = parseFormattedDecimal(_qtyCtrl.text);
      baseQty = isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    }
    if (baseQty <= 0) {
      PosToast.show(context, 'Isi jumlah mutasi > 0.', isWarning: true);
      return;
    }
    NfMotion.tap();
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
    if (_fromBranchId.isEmpty || _toBranchId.isEmpty || _fromBranchId == _toBranchId) {
      PosToast.show(context, 'Cabang asal dan tujuan harus berbeda.', isWarning: true);
      return;
    }
    if (_items.isEmpty) {
      PosToast.show(context, 'Tambahkan minimal 1 produk.', isWarning: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.vm.submitStockTransfer(
        fromBranchId: _fromBranchId,
        toBranchId: _toBranchId,
        mode: _mode,
        items: List<PosStockTransferItem>.from(_items),
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        setState(() {
          _items.clear();
          _noteCtrl.clear();
          _tab = _mode == 'instant' ? 2 : 0;
        });
        PosToast.show(context, 'Dokumen mutasi antar cabang berhasil dibuat & push notif terkirim!');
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

  Future<void> _openReceiveModal(PosStockTransfer t) async {
    var recUnitMode = 'Kg'; // toggle Kg / Gram untuk timbang terima
    final ctrls = <TextEditingController>[
      for (final it in t.items)
        TextEditingController(
          text: it.unit.toLowerCase() == 'gram'
              ? (it.qty / 1000.0).toStringAsFixed(2)
              : '${it.qty.round()}',
        ),
    ];
    final noteCtrl = TextEditingController(text: 'Diterima & ditimbang ulang di POS');

    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SingleChildScrollView(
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
              Row(
                children: [
                  Expanded(
                    child: PosSectionHeader(
                      title: 'Timbang Ulang Terima Mutasi',
                      subtitle: 'Sesuaikan qty aktual jika ada susut perjalanan (${t.transferCode})',
                      color: const Color(0xFF15803D),
                    ),
                  ),
                  PosGramKgToggle(
                    unitMode: recUnitMode,
                    accent: const Color(0xFF15803D),
                    onChanged: (u) => setS(() {
                      recUnitMode = u;
                      for (var idx = 0; idx < t.items.length; idx++) {
                        final it = t.items[idx];
                        if (it.unit.toLowerCase() == 'gram') {
                          ctrls[idx].text = u == 'Gram'
                              ? formatIntThousands(it.qty.round())
                              : (it.qty / 1000.0).toStringAsFixed(2);
                        }
                      }
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var idx = 0; idx < t.items.length; idx++) ...[
                TextField(
                  controller: ctrls[idx],
                  keyboardType: (t.items[idx].unit.toLowerCase() == 'gram' && recUnitMode == 'Gram')
                      ? TextInputType.number
                      : const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: (t.items[idx].unit.toLowerCase() == 'gram' && recUnitMode == 'Gram')
                      ? const [NfThousandsInputFormatter(maxDigits: 7)]
                      : null,
                  decoration: InputDecoration(
                    labelText:
                        '${t.items[idx].name} (Dikirim ${formatQtyUnit(t.items[idx].qty, t.items[idx].unit)})',
                    suffixText: t.items[idx].unit.toLowerCase() == 'gram'
                        ? recUnitMode
                        : t.items[idx].unit,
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
      ),
    );

    final received = <PosStockTransferItem>[];
    if (ok == true) {
      for (var idx = 0; idx < t.items.length; idx++) {
        final orig = t.items[idx];
        final isGram = orig.unit.toLowerCase() == 'gram';
        final double baseQty;
        if (isGram && recUnitMode == 'Gram') {
          baseQty = parseFormattedInt(ctrls[idx].text).toDouble();
        } else {
          final v = parseFormattedDecimal(ctrls[idx].text);
          baseQty = isGram ? (v * 1000.0).roundToDouble() : v.roundToDouble();
        }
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
        () => widget.vm.receiveStockTransfer(
          transfer: t,
          receivedItems: received,
          note: noteText.isEmpty ? 'Diterima di POS' : noteText,
        ),
        'Stok mutasi ${t.transferCode} masuk cabang tujuan!',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF4F46E5);
    final branches = vm.settings.branches;
    final curBranch = vm.activeBranchId.toLowerCase();
    final isOwner = vm.isStrictOwner;

    return _PosModalScaffold(
      icon: Icons.compare_arrows_rounded,
      color: accent,
      title: 'Mutasi Stok Antar Cabang',
      subtitle: 'Cabang aktif: ${vm.activeBranch.name}',
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final activeList = vm.stockTransfers
              .where((t) => t.isRequested || t.isInTransit)
              .toList();
          final historyList = vm.stockTransfers
              .where((t) => t.isReceived || t.isCancelled)
              .toList();
          final allActiveProducts =
              vm.products.where((p) => p.active && !p.isHiddenInternal).toList();
          final pickIsGram = _pickProd?.unit.toLowerCase() == 'gram';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PosPillChip(
                      label: 'Masuk & Aktif',
                      badge: activeList.isNotEmpty ? '${activeList.length}' : null,
                      selected: _tab == 0,
                      color: accent,
                      compact: true,
                      onTap: () => setState(() => _tab = 0),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: PosPillChip(
                      label: '+ Buat',
                      selected: _tab == 1,
                      color: const Color(0xFF0F766E),
                      compact: true,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: PosPillChip(
                      label: 'Riwayat',
                      badge: historyList.isNotEmpty ? '${historyList.length}' : null,
                      selected: _tab == 2,
                      color: const Color(0xFF475569),
                      compact: true,
                      onTap: () => setState(() => _tab = 2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // TAB 0: MASUK & AKTIF
              if (_tab == 0) ...[
                if (activeList.isEmpty)
                  const PosEmptyCard(
                    icon: Icons.local_shipping_outlined,
                    title: 'Tidak ada kiriman atau permintaan aktif',
                    subtitle: 'Gunakan tab "+ Buat" untuk kirim atau minta stok antar cabang.',
                    color: accent,
                  )
                else
                  for (final t in activeList)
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
                                    '${vm.settings.branchById(t.fromBranchId).name} → ${vm.settings.branchById(t.toBranchId).name}',
                                    style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                PosStatusBadge(
                                  label: t.isInTransit ? 'DIJALAN' : 'DIMINTA',
                                  color: t.isInTransit ? const Color(0xFF0284C7) : const Color(0xFFD97706),
                                  compact: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${t.transferCode} • ${formatDateTimeId(t.createdAt)} • oleh ${t.createdBy}',
                              style: TextStyle(fontSize: 10.8, color: muted),
                            ),
                            const SizedBox(height: 6),
                            for (final it in t.items)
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
                                if (t.isRequested && (t.fromBranchId.toLowerCase() == curBranch || isOwner))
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
                                if (t.isInTransit && (t.toBranchId.toLowerCase() == curBranch || isOwner))
                                  PosPillChip(
                                    label: 'Timbang & Terima',
                                    icon: Icons.scale_rounded,
                                    selected: true,
                                    color: const Color(0xFF15803D),
                                    compact: true,
                                    onTap: _busy ? () {} : () => _openReceiveModal(t),
                                  ),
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

              // TAB 1: BUAT MUTASI BARU
              ] else if (_tab == 1) ...[
                if (branches.length < 2)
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
                        onTap: () => setState(() {
                          _mode = 'send';
                          _syncDefaultBranches('send');
                        }),
                      ),
                      PosPillChip(
                        label: 'Minta Stok',
                        selected: _mode == 'request',
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () => setState(() {
                          _mode = 'request';
                          _syncDefaultBranches('request');
                        }),
                      ),
                      if (isOwner)
                        PosPillChip(
                          label: 'Instan (Owner)',
                          selected: _mode == 'instant',
                          color: const Color(0xFF15803D),
                          compact: true,
                          onTap: () => setState(() {
                            _mode = 'instant';
                            _syncDefaultBranches('instant');
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('trf_from_$_fromBranchId'),
                          initialValue: branches.any((b) => b.id == _fromBranchId)
                              ? _fromBranchId
                              : branches.first.id,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Cabang Asal', isDense: true),
                          items: branches
                              .map((b) => DropdownMenuItem(
                                    value: b.id,
                                    child: Text(b.name, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (isOwner || _mode == 'request')
                              ? (v) {
                                  if (v != null) setState(() => _fromBranchId = v);
                                }
                              : null,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.arrow_forward_rounded, size: 18),
                      ),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('trf_to_$_toBranchId'),
                          initialValue: branches.any((b) => b.id == _toBranchId)
                              ? _toBranchId
                              : branches.last.id,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Cabang Tujuan', isDense: true),
                          items: branches
                              .map((b) => DropdownMenuItem(
                                    value: b.id,
                                    child: Text(b.name, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (isOwner || _mode != 'request')
                              ? (v) {
                                  if (v != null) setState(() => _toBranchId = v);
                                }
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  PosProductPickerTrigger(
                    selected: _pickProd,
                    label: 'Pilih Produk untuk Dimutasi',
                    accent: accent,
                    onTap: () async {
                      final chosen = await PosProductPickerSheet.show(
                        context,
                        products: allActiveProducts,
                        selected: _pickProd,
                        title: 'Pilih Produk Mutasi',
                        accent: accent,
                      );
                      if (chosen != null && mounted) {
                        setState(() => _pickProd = chosen);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _qtyCtrl,
                          keyboardType: (pickIsGram && _unitMode == 'Gram')
                              ? TextInputType.number
                              : const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: (pickIsGram && _unitMode == 'Gram')
                              ? const [NfThousandsInputFormatter(maxDigits: 7)]
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Jumlah (${pickIsGram ? _unitMode : (_pickProd?.unit ?? 'Pcs')})',
                            isDense: true,
                          ),
                        ),
                      ),
                      if (pickIsGram) ...[
                        const SizedBox(width: 6),
                        PosGramKgToggle(
                          unitMode: _unitMode,
                          accent: accent,
                          onChanged: (u) => setState(() {
                            _unitMode = u;
                            _qtyCtrl.clear();
                          }),
                        ),
                      ],
                      const SizedBox(width: 6),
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
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PosGradientButton(
                    label: 'Proses Mutasi Cabang (${_items.length} Item)',
                    icon: Icons.send_rounded,
                    colors: const [accent, Color(0xFF3730A3)],
                    loading: _busy,
                    onTap: _createTransfer,
                  ),
                ],

              // TAB 2: RIWAYAT + SELISIH SUSUT PERJALANAN
              ] else ...[
                if (historyList.isEmpty)
                  const PosEmptyCard(
                    icon: Icons.history_rounded,
                    title: 'Belum ada riwayat mutasi selesai',
                    color: accent,
                  )
                else
                  for (final t in historyList.take(30))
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
                                    '${vm.settings.branchById(t.fromBranchId).name} → ${vm.settings.branchById(t.toBranchId).name}',
                                    style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                PosStatusBadge(
                                  label: t.isReceived ? 'DITERIMA' : 'BATAL',
                                  color: t.isReceived ? const Color(0xFF15803D) : NfColors.danger,
                                  compact: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${t.transferCode} • ${formatDateTimeId(t.createdAt)}${t.receivedBy.isNotEmpty ? ' • Diterima ${t.receivedBy}' : ''}',
                              style: TextStyle(fontSize: 10.6, color: muted),
                            ),
                            const SizedBox(height: 6),
                            for (final it in t.items)
                              Builder(builder: (_) {
                                final rec = firstOrNullOf(
                                  t.receivedItems.where((r) => r.productId == it.productId),
                                );
                                final diff = rec != null ? (rec.qty - it.qty) : 0.0;
                                final hasDiff = t.isReceived && rec != null && diff.abs() > 0.5;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    hasDiff
                                        ? '• ${it.name}: Kirim ${formatQtyUnit(it.qty, it.unit)} → Terima ${formatQtyUnit(rec.qty, it.unit)} (${diff > 0 ? '+' : ''}${formatQtyUnit(diff, it.unit)})'
                                        : '• ${it.name}: ${formatQtyUnit(it.qty, it.unit)}',
                                    style: TextStyle(
                                      fontSize: 11.4,
                                      fontWeight: FontWeight.w700,
                                      color: (hasDiff && diff < 0) ? NfColors.danger : null,
                                    ),
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 5. EVENT CFD / BAZAR (DATE PICKER + MULTI-SESI + GRAM/KG + LIVE LABA PREVIEW)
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
  int _tab = 0; // 0 = Sesi Aktif, 1 = Berangkat Baru, 2 = Riwayat
  DateTime _eventDate = DateTime.now();
  final _titleCtrl = TextEditingController();
  final _crewCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  PosProduct? _pickProd;
  String _unitMode = 'Kg'; // 'Kg' | 'Gram'
  final List<PosCfdItem> _draftItems = [];

  // Input Tutup Sesi CFD Aktif (per sessionId agar aman multi-sesi!)
  String? _selectedActiveId;
  String _returnUnitMode = 'Kg';
  final _cashCtrl = TextEditingController(text: '0');
  final _qrisCtrl = TextEditingController(text: '0');
  final _expCtrl = TextEditingController(text: '0');
  final _closeNoteCtrl = TextEditingController();
  final Map<String, String> _retInputs = {};
  bool _busy = false;

  String get _eventDateIso =>
      '${_eventDate.year}-${_eventDate.month.toString().padLeft(2, '0')}-${_eventDate.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _titleCtrl.text = 'CFD Minggu (${todayStrWib()})';
    _crewCtrl.text = widget.vm.profile?.name ?? '';
    _pickProd = firstOrNullOf(
      widget.vm.products.where((p) => p.active && !p.isSupply && p.stock > 0),
    );
    final firstActive = firstOrNullOf(widget.vm.cfdSessions.where((c) => c.isActive));
    _selectedActiveId = firstActive?.id;
    _tab = firstActive != null ? 0 : 1;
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

  Future<void> _pickEventDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _eventDate,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (picked != null && mounted) {
      setState(() => _eventDate = picked);
    }
  }

  void _addDraft() {
    final p = _pickProd;
    if (p == null) return;
    final isGram = p.unit.toLowerCase() == 'gram';
    final double baseQty;
    if (isGram && _unitMode == 'Gram') {
      baseQty = parseFormattedInt(_qtyCtrl.text).toDouble();
    } else {
      final raw = parseFormattedDecimal(_qtyCtrl.text);
      baseQty = isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    }
    if (baseQty <= 0) {
      PosToast.show(context, 'Isi jumlah buah yang dibawa > 0.', isWarning: true);
      return;
    }
    NfMotion.tap();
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

  double _retBaseFor(PosCfdSession sess, int idx) {
    final it = sess.items[idx];
    final key = '${sess.id}_$idx';
    final text = _retInputs[key] ?? '0';
    final isGram = it.unit.toLowerCase() == 'gram';
    if (isGram && _returnUnitMode == 'Gram') {
      return parseFormattedInt(text).toDouble().clamp(0.0, it.broughtQty);
    }
    final raw = parseFormattedDecimal(text);
    final base = isGram ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    return base.clamp(0.0, it.broughtQty);
  }

  Future<void> _startCfd() async {
    if (_draftItems.isEmpty) {
      PosToast.show(context, 'Tambahkan minimal 1 buah yang dibawa ke CFD.', isWarning: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final saved = await widget.vm.startCfdSession(
        title: _titleCtrl.text.trim(),
        eventDate: _eventDateIso,
        crew: _crewCtrl.text.trim(),
        items: List<PosCfdItem>.from(_draftItems),
      );
      if (mounted) {
        setState(() {
          _draftItems.clear();
          _selectedActiveId = saved.id;
          _tab = 0;
        });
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
      final rets = <double>[
        for (var i = 0; i < sess.items.length; i++) _retBaseFor(sess, i),
      ];
      await widget.vm.closeCfdSession(
        session: sess,
        returnedBaseQtys: rets,
        cashTotal: parseFormattedInt(_cashCtrl.text),
        qrisTotal: parseFormattedInt(_qrisCtrl.text),
        expenseTotal: parseFormattedInt(_expCtrl.text),
        closeNote: _closeNoteCtrl.text.trim(),
      );
      if (mounted) {
        setState(() {
          _cashCtrl.text = '0';
          _qrisCtrl.text = '0';
          _expCtrl.text = '0';
          _closeNoteCtrl.clear();
          _retInputs.removeWhere((k, _) => k.startsWith('${sess.id}_'));
          _selectedActiveId = null;
          _tab = 2;
        });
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

    return _PosModalScaffold(
      icon: Icons.festival_rounded,
      color: accent,
      title: 'Event CFD / Bazar Luar Toko',
      subtitle: 'Pisahkan stok berangkat, kembalikan sisa pulang & setor kas otomatis',
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final activeList = vm.cfdSessions.where((c) => c.isActive).toList();
          final closedList = vm.cfdSessions.where((c) => !c.isActive).take(15).toList();
          final activeSess = firstOrNullOf(activeList.where((c) => c.id == _selectedActiveId)) ??
              firstOrNullOf(activeList);
          final fruits = vm.products.where((p) => p.active && !p.isSupply).toList();
          final pickIsGram = _pickProd?.unit.toLowerCase() == 'gram';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PosPillChip(
                      label: 'Aktif',
                      badge: activeList.isNotEmpty ? '${activeList.length}' : null,
                      selected: _tab == 0,
                      color: const Color(0xFFD97706),
                      compact: true,
                      onTap: () => setState(() => _tab = 0),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: PosPillChip(
                      label: '+ Berangkat',
                      selected: _tab == 1,
                      color: accent,
                      compact: true,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: PosPillChip(
                      label: 'Riwayat',
                      badge: closedList.isNotEmpty ? '${closedList.length}' : null,
                      selected: _tab == 2,
                      color: const Color(0xFF475569),
                      compact: true,
                      onTap: () => setState(() => _tab = 2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // TAB 0: SESI CFD AKTIF + LIVE PREVIEW LABA
              if (_tab == 0) ...[
                if (activeSess == null)
                  const PosEmptyCard(
                    icon: Icons.festival_outlined,
                    title: 'Tidak ada sesi CFD aktif',
                    subtitle: 'Ketuk tab "+ Berangkat" untuk mencatat stok berangkat CFD / Bazar.',
                    color: accent,
                  )
                else ...[
                  if (activeList.length > 1) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final s in activeList) ...[
                            PosPillChip(
                              label: '${s.title} (${s.eventDate})',
                              selected: activeSess.id == s.id,
                              color: const Color(0xFFD97706),
                              compact: true,
                              onTap: () => setState(() => _selectedActiveId = s.id),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Builder(builder: (_) {
                    final cashVal = parseFormattedInt(_cashCtrl.text);
                    final qrisVal = parseFormattedInt(_qrisCtrl.text);
                    final expVal = parseFormattedInt(_expCtrl.text);
                    final totalUang = cashVal + qrisVal;
                    var liveEstRev = 0;
                    var liveEstHpp = 0;
                    for (var i = 0; i < activeSess.items.length; i++) {
                      final it = activeSess.items[i];
                      final ret = _retBaseFor(activeSess, i);
                      final sold = (it.broughtQty - ret).clamp(0.0, it.broughtQty);
                      final div = unitDivisor(it.unit);
                      liveEstRev += ((sold / div) * it.unitPrice).round();
                      liveEstHpp += ((sold / div) * it.unitCost).round();
                    }
                    final liveNetProfit = totalUang - expVal - liveEstHpp;

                    return PosCard(
                      padding: const EdgeInsets.all(14),
                      radius: 18,
                      tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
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
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Input Sisa Buah Kembali (0 bila habis):',
                                  style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
                                ),
                              ),
                              PosGramKgToggle(
                                unitMode: _returnUnitMode,
                                accent: const Color(0xFFD97706),
                                onChanged: (u) => setState(() {
                                  _returnUnitMode = u;
                                  _retInputs.removeWhere((k, _) => k.startsWith('${activeSess.id}_'));
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < activeSess.items.length; i++)
                            Builder(builder: (_) {
                              final it = activeSess.items[i];
                              final retBase = _retBaseFor(activeSess, i);
                              final soldBase = (it.broughtQty - retBase).clamp(0.0, it.broughtQty);
                              final itIsGram = it.unit.toLowerCase() == 'gram';
                              final k = '${activeSess.id}_$i';
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.productName,
                                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                          ),
                                          Text(
                                            'Bawa ${formatQtyUnit(it.broughtQty, it.unit)} • Laku ${formatQtyUnit(soldBase, it.unit)}',
                                            style: TextStyle(
                                              fontSize: 10.4,
                                              color: soldBase > 0 ? const Color(0xFF15803D) : muted,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: TextFormField(
                                        key: ValueKey('cfd_ret_${k}_$_returnUnitMode'),
                                        initialValue: _retInputs[k] ?? '0',
                                        keyboardType: (itIsGram && _returnUnitMode == 'Gram')
                                            ? TextInputType.number
                                            : const TextInputType.numberWithOptions(decimal: true),
                                        inputFormatters: (itIsGram && _returnUnitMode == 'Gram')
                                            ? const [NfThousandsInputFormatter(maxDigits: 7)]
                                            : null,
                                        decoration: InputDecoration(
                                          labelText: 'Sisa (${itIsGram ? _returnUnitMode : it.unit})',
                                          isDense: true,
                                        ),
                                        onChanged: (v) => setState(() => _retInputs[k] = v),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _cashCtrl,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  inputFormatters: const [NfThousandsInputFormatter()],
                                  decoration: const InputDecoration(
                                    labelText: 'Tunai CFD',
                                    prefixText: 'Rp ',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: _qrisCtrl,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  inputFormatters: const [NfThousandsInputFormatter()],
                                  decoration: const InputDecoration(
                                    labelText: 'QRIS CFD',
                                    prefixText: 'Rp ',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _expCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: TextInputType.number,
                            inputFormatters: const [NfThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Biaya Parkir / Lapak',
                              prefixText: 'Rp ',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _closeNoteCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Catatan Pulang CFD (opsional)',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Live Preview Card (Total Uang, Est Harga Normal, Owner HPP & Laba Bersih)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isDark ? NfColors.cardDark : Colors.white,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Column(
                              children: [
                                _PreviewKV(label: 'Total Uang Masuk (Tunai+QRIS)', value: formatRupiah(totalUang), valueColor: accent),
                                _PreviewKV(label: 'Est. Nilai Laku (Harga Normal)', value: formatRupiah(liveEstRev)),
                                if (vm.canSeeHpp) ...[
                                  _PreviewKV(label: 'HPP Modal Buah Laku (Owner)', value: formatRupiah(liveEstHpp)),
                                  _PreviewKV(
                                    label: 'Est. Laba Bersih CFD (Owner)',
                                    value: formatRupiah(liveNetProfit),
                                    valueColor: liveNetProfit >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                                    bold: true,
                                  ),
                                ],
                              ],
                            ),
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
                    );
                  }),
                ],

              // TAB 1: CATAT BERANGKAT BARU
              ] else if (_tab == 1) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: TextField(
                        controller: _titleCtrl,
                        decoration: const InputDecoration(labelText: 'Nama Event / CFD', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 4,
                      child: InkWell(
                        onTap: _pickEventDate,
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Tanggal',
                            isDense: true,
                            suffixIcon: Icon(Icons.calendar_today_rounded, size: 15),
                          ),
                          child: Text(
                            formatShortDateId(_eventDate),
                            style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _crewCtrl,
                  decoration: const InputDecoration(labelText: 'Petugas / Tim Lapangan', isDense: true),
                ),
                const SizedBox(height: 10),
                PosProductPickerTrigger(
                  selected: _pickProd,
                  label: 'Pilih Buah yang Dibawa ke CFD',
                  accent: accent,
                  onTap: () async {
                    final chosen = await PosProductPickerSheet.show(
                      context,
                      products: fruits,
                      selected: _pickProd,
                      title: 'Pilih Buah Berangkat CFD',
                      accent: accent,
                    );
                    if (chosen != null && mounted) setState(() => _pickProd = chosen);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _qtyCtrl,
                        keyboardType: (pickIsGram && _unitMode == 'Gram')
                            ? TextInputType.number
                            : const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: (pickIsGram && _unitMode == 'Gram')
                            ? const [NfThousandsInputFormatter(maxDigits: 7)]
                            : null,
                        decoration: InputDecoration(
                          labelText: 'Jumlah Dibawa (${pickIsGram ? _unitMode : (_pickProd?.unit ?? 'Pcs')})',
                          isDense: true,
                        ),
                      ),
                    ),
                    if (pickIsGram) ...[
                      const SizedBox(width: 6),
                      PosGramKgToggle(
                        unitMode: _unitMode,
                        accent: accent,
                        onChanged: (u) => setState(() {
                          _unitMode = u;
                          _qtyCtrl.clear();
                        }),
                      ),
                    ],
                    const SizedBox(width: 6),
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

              // TAB 2: RIWAYAT EVENT CFD
              ] else ...[
                if (closedList.isEmpty)
                  const PosEmptyCard(
                    icon: Icons.history_rounded,
                    title: 'Belum ada riwayat CFD selesai',
                    color: accent,
                  )
                else
                  for (final s in closedList)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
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
                                  if (s.closeNote.isNotEmpty)
                                    Text('Catatan: ${s.closeNote}', style: TextStyle(fontSize: 10.4, color: muted)),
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
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: s.netProfit >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _PreviewKV extends StatelessWidget {
  const _PreviewKV({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
  });
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              color: muted,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 12.8 : 11.6,
              fontWeight: FontWeight.w900,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 6. TITIP (KEEP) & GARANSI / RETUR DURIAN (QUICK PICKER + GARANSI TUKAR + CHAT WA)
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

  Future<void> _pickDurianFromStock() async {
    final durians = widget.vm.products.where((p) => p.active && p.isDurian).toList();
    final pool = durians.isNotEmpty
        ? durians
        : widget.vm.products.where((p) => p.active && !p.isSupply).toList();
    final chosen = await PosProductPickerSheet.show(
      context,
      products: pool,
      title: 'Pilih Jenis Durian dari Stok',
      hintText: 'Cari Durian Bawor, Musang King, Duri Hitam...',
      accent: const Color(0xFFD97706),
    );
    if (chosen != null && mounted) {
      setState(() {
        _itemCtrl.text = chosen.name;
        if (chosen.price > 0 && _priceCtrl.text.trim().isEmpty) {
          _priceCtrl.text = formatIntThousands(chosen.price.round());
        }
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.vm.saveDurianHold(
        holdType: _type,
        customerName: _custCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim(),
        itemLabel: _itemCtrl.text.trim(),
        totalPrice: parseFormattedInt(_priceCtrl.text),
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
                            onTap: () => setState(() {
                              _type = 'retur';
                              _payStatus = 'Garansi Tukar';
                            }),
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
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _itemCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Jenis & Berat Durian *',
                              hintText: 'Mis. Durian Bawor 2,4 Kg (kupas mika)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PosPillChip(
                          label: 'Pilih',
                          icon: Icons.search_rounded,
                          selected: false,
                          color: accent,
                          compact: true,
                          onTap: _pickDurianFromStock,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _priceCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [NfThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Nominal',
                              prefixText: 'Rp ',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('dur_pay_$_payStatus'),
                            initialValue: _payStatus,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Status Bayar', isDense: true),
                            items: const [
                              DropdownMenuItem(value: 'Lunas', child: Text('Lunas')),
                              DropdownMenuItem(value: 'DP', child: Text('DP')),
                              DropdownMenuItem(value: 'Belum Bayar', child: Text('Belum Bayar')),
                              DropdownMenuItem(value: 'Garansi Tukar', child: Text('Garansi Tukar')),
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
                                  style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (h.customerPhone.isNotEmpty)
                                PosPillChip(
                                  label: 'Chat WA',
                                  icon: Icons.chat_rounded,
                                  selected: false,
                                  color: const Color(0xFF15803D),
                                  compact: true,
                                  onTap: () async {
                                    final msg = Uri.encodeComponent(
                                      'Halo Kak ${h.customerName}, durian titipan/garansi (${h.itemLabel}) di ${vm.settings.storeName} sudah siap diambil ya kak.',
                                    );
                                    final uri = Uri.parse('https://wa.me/${phoneToWa62(h.customerPhone)}?text=$msg');
                                    if (await canLaunchUrl(uri)) {
                                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                                    }
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(h.itemLabel, style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800)),
                          Text(
                            '${formatRupiah(h.totalPrice)} (${h.paymentStatus}) • Ambil: ${h.pickupEst}${h.customerPhone.isNotEmpty ? ' • ${h.customerPhone}' : ''}',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                          if (h.note.isNotEmpty)
                            Text(
                              'Catatan: ${h.note}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accent),
                            ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Dicatat: ${h.createdBy}${h.resolvedBy.isNotEmpty ? ' • Diserahkan: ${h.resolvedBy}' : ''}',
                                  style: TextStyle(fontSize: 10.2, color: muted),
                                ),
                              ),
                              if (h.isActive)
                                PosPillChip(
                                  label: 'Selesai / Diambil',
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
// 7. KARTU STOK PER PRODUK (`nf_get_stock_card`)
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
