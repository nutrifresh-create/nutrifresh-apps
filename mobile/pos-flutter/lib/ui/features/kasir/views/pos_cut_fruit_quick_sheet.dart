import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_item_modal.dart';

/// Popup 2-Tap Buah Potong Dadakan di Kasir (0 Ketik Gram!).
/// Rumus tepat dari staff:
///   Nilai Buah = Harga Jual - Biaya Thinwall (Rp 1.000 / Rp 2.000)
///   Gram per buah terpilih = (Nilai Buah / Jumlah Buah) / Harga Jual per Kg x 1000
/// Otomatis memprioritaskan buah yang ada di Wadah Olahan (kematangan) di bagian atas!
class PosCutFruitQuickSheet extends StatefulWidget {
  const PosCutFruitQuickSheet({
    super.key,
    required this.vm,
    required this.product,
  });

  final PosViewModel vm;
  final PosProduct product;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosProduct product,
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        maxWidth: MediaQuery.sizeOf(context).width >= 760 ? 640 : null,
        builder: (_) => PosCutFruitQuickSheet(vm: vm, product: product),
      );

  @override
  State<PosCutFruitQuickSheet> createState() => _PosCutFruitQuickSheetState();
}

class _PosCutFruitQuickSheetState extends State<PosCutFruitQuickSheet> {
  late int _thinwallFee; // 2000 | 1000 | 0
  int _qty = 1;
  String _search = '';
  final List<String> _selectedFruitIds = [];

  @override
  void initState() {
    super.initState();
    _thinwallFee = widget.product.defaultThinwallFee;
  }

  int get _sellPrice =>
      widget.vm.defaultPriceForCurrentBuyer(widget.product).round();

  int get _fruitBudget => (_sellPrice - _thinwallFee).clamp(1000, 9999999);

  PosProduct? get _thinwallProduct {
    if (_thinwallFee <= 0) return null;
    final prefId = widget.product.defaultThinwallId;
    return firstOrNullOf(widget.vm.products.where((p) => p.id == prefId)) ??
        firstOrNullOf(
          widget.vm.products.where(
            (p) => p.isSupply && p.name.toLowerCase().contains('thinwall'),
          ),
        );
  }

  List<PosProduct> get _allFruits {
    final q = _search.trim().toLowerCase();
    final list = widget.vm.products.where((p) {
      if (!p.active || p.isSupply || p.isMadeToOrderJuice || p.isParcel || p.isCutFruit) {
        return false;
      }
      if (p.id == widget.product.id) return false;
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    // Urutkan: buah dengan Stok Olahan > 0 di paling atas, lalu A–Z!
    list.sort((a, b) {
      final aHas = a.olahanStock > 0 ? 0 : 1;
      final bHas = b.olahanStock > 0 ? 0 : 1;
      if (aHas != bHas) return aHas.compareTo(bHas);
      if (a.olahanStock != b.olahanStock) {
        return b.olahanStock.compareTo(a.olahanStock);
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<PosRecipeIngredient> _computeRecipe() {
    final out = <PosRecipeIngredient>[];
    final selected = _selectedFruitIds
        .map((id) => firstOrNullOf(widget.vm.products.where((p) => p.id == id)))
        .whereType<PosProduct>()
        .toList();
    if (selected.isEmpty) return out;

    final sharePerFruitRp = _fruitBudget / selected.length;
    for (final f in selected) {
      final refPrice = f.price > 0 ? f.price : (f.cost > 0 ? f.cost : 25000.0);
      final isWeight = f.unit.toLowerCase() == 'gram' || f.unit.toLowerCase() == 'ml';
      double computedQty;
      if (isWeight) {
        computedQty = ((sharePerFruitRp / refPrice) * 1000.0).clamp(25.0, 2000.0).roundToDouble();
      } else {
        computedQty = double.parse(
          (sharePerFruitRp / refPrice).clamp(0.1, 10.0).toStringAsFixed(2),
        );
      }
      out.add(PosRecipeIngredient(
        id: f.id,
        name: f.name,
        unit: f.unit,
        qty: computedQty,
      ));
    }

    final tw = _thinwallProduct;
    if (tw != null) {
      out.add(PosRecipeIngredient(
        id: tw.id,
        name: tw.name,
        unit: tw.unit,
        qty: 1,
      ));
    }
    return out;
  }

  void _toggleFruit(String id) {
    NfMotion.tap();
    setState(() {
      if (_selectedFruitIds.contains(id)) {
        _selectedFruitIds.remove(id);
      } else {
        if (_selectedFruitIds.length >= 6) {
          PosToast.show(context, 'Maksimal 6 jenis buah per mika.', isWarning: true);
          return;
        }
        _selectedFruitIds.add(id);
      }
    });
  }

  void _addToCart() {
    final recipe = _computeRecipe();
    if (recipe.isEmpty) {
      PosToast.show(context, 'Ketuk minimal 1 buah yang masuk mika.', isWarning: true);
      return;
    }
    final fruitParts = recipe
        .where((r) => r.id != _thinwallProduct?.id)
        .map((r) => '${r.name} ${formatQtyUnit(r.qty, r.unit)}')
        .join(', ');
    final twLabel = _thinwallFee > 0 ? ' • Thinwall ${formatShortRupiah(_thinwallFee)}' : '';
    final note = 'Isi: $fruitParts$twLabel';

    // Hitung estimasi HPP per mika dari bahan aktual
    var estCost = 0.0;
    for (final ing in recipe) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p != null) {
        estCost += (ing.qty / unitDivisor(p.unit)) * p.cost;
      }
    }

    final p = widget.product;
    final price = widget.vm.defaultPriceForCurrentBuyer(p);
    final item = PosCartItem(
      productId: p.id,
      name: p.name,
      category: p.category,
      unit: p.unit,
      price: price,
      normalPrice: p.price,
      cost: estCost > 0 ? estCost.roundToDouble() : p.cost,
      qty: _qty.toDouble(),
      imgUrl: p.imgUrl,
      isDynamicPrice: p.isDynamicPrice,
      bundleQty: p.bundleQty,
      bundlePrice: p.bundlePrice,
      isObral: p.isObral,
      itemNote: note,
      juiceRecipe: recipe,
    );
    widget.vm.upsertCartItem(item);
    NfMotion.success();
    Navigator.of(context).pop();
    PosToast.show(context, '${p.name} ($_qty ${p.unit}) masuk keranjang.');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final fruits = _allFruits;
    final olahanFruits = fruits.where((f) => f.olahanStock > 0).toList();
    final regularFruits = fruits.where((f) => f.olahanStock <= 0).toList();
    final recipePreview = _computeRecipe();
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.84,
        maxChildSize: 0.94,
        minChildSize: 0.52,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  const PosSquircleIcon(
                    icon: Icons.restaurant_rounded,
                    color: Color(0xFFEA580C),
                    size: 40,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${widget.product.name} • ${formatRupiah(_sellPrice)}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Cukup tap buah (0 ketik) — gram otomatis dihitung dari sisa nilai buah',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      PosItemInputModal.show(
                        context,
                        vm: widget.vm,
                        product: widget.product,
                      );
                    },
                    child: const Text(
                      'Manual',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  // 1. Pilih Biaya Thinwall (Rumus Staff: Harga Jual - Thinwall = Nilai Buah)
                  Row(
                    children: [
                      const Text(
                        'Wadah Thinwall',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                      const Spacer(),
                      PosStatusBadge(
                        label: 'Nilai Buah: ${formatRupiah(_fruitBudget)}',
                        color: const Color(0xFF15803D),
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final opt in [
                        (fee: 2000, lbl: 'Thinwall Rp 2rb'),
                        (fee: 1000, lbl: 'Thinwall Rp 1rb'),
                        (fee: 0, lbl: 'Tanpa Wadah'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: NfPressScale(
                              onTap: () => setState(() => _thinwallFee = opt.fee),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: _thinwallFee == opt.fee
                                      ? const Color(0xFFEA580C)
                                      : (isDark ? NfColors.cardDark : Colors.white),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: _thinwallFee == opt.fee
                                        ? const Color(0xFFEA580C)
                                        : muted.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  opt.lbl,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w800,
                                    color: _thinwallFee == opt.fee ? Colors.white : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 2. Preview Auto-Hitung Gram (muncul segera setelah 1+ buah dipilih)
                  if (recipePreview.isNotEmpty) ...[
                    PosCard(
                      padding: const EdgeInsets.all(11),
                      radius: 15,
                      tintColor: const Color(0xFF15803D)
                          .withValues(alpha: isDark ? 0.20 : 0.08),
                      borderColor: const Color(0xFF15803D).withValues(alpha: 0.35),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 15,
                                color: Color(0xFF15803D),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Potongan Stok Otomatis (${_selectedFruitIds.length} Buah${_qty > 1 ? ' × $_qty mika' : ''})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ing in recipePreview)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark ? NfColors.cardDark : Colors.white,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                      color: const Color(0xFF15803D).withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    '${ing.name}: ${formatQtyUnit(ing.qty * _qty, ing.unit)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // 3. Pencarian Cepat Buah
                  TextField(
                    onChanged: (v) => setState(() => _search = v),
                    decoration: InputDecoration(
                      hintText: 'Cari buah (Melon, Naga, Semangka, Apel...)',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 4. Prioritas Buah di Wadah Olahan (Kematangan)
                  if (olahanFruits.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 15,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'Prioritas Wadah Olahan (Buah Matang)',
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final f in olahanFruits)
                          _fruitChip(f, isDark: isDark, muted: muted, highlightOlahan: true),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 5. Semua Buah Rak Segar
                  Text(
                    olahanFruits.isNotEmpty
                        ? 'Buah Rak Segar Lainnya'
                        : 'Pilih 1 Buah (Single) atau Beberapa Buah (Mix)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final f in regularFruits)
                        _fruitChip(f, isDark: isDark, muted: muted, highlightOlahan: false),
                    ],
                  ),
                ],
              ),
            ),

            // Footer: Stepper Qty + Tombol Masuk Keranjang
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                MediaQuery.paddingOf(context).bottom + 14,
              ),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                border: Border(
                  top: BorderSide(color: muted.withValues(alpha: 0.16)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                          icon: const Icon(Icons.remove_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '$_qty',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _qty++),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PosGradientButton(
                      label: _selectedFruitIds.isEmpty
                          ? 'Pilih Buah Dulu'
                          : 'Masuk Keranjang • ${formatRupiah(_sellPrice * _qty)}',
                      icon: Icons.add_shopping_cart_rounded,
                      colors: const [Color(0xFFEA580C), Color(0xFFD97706)],
                      disabled: _selectedFruitIds.isEmpty,
                      onTap: _addToCart,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fruitChip(
    PosProduct f, {
    required bool isDark,
    required Color muted,
    required bool highlightOlahan,
  }) {
    final sel = _selectedFruitIds.contains(f.id);
    final accent = highlightOlahan ? const Color(0xFFD97706) : const Color(0xFF0F766E);
    return NfPressScale(
      onTap: () => _toggleFruit(f.id),
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: sel
              ? accent
              : (highlightOlahan
                  ? accent.withValues(alpha: isDark ? 0.22 : 0.10)
                  : (isDark ? NfColors.cardDark : Colors.white)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: sel
                ? accent
                : (highlightOlahan
                    ? accent.withValues(alpha: 0.48)
                    : muted.withValues(alpha: 0.22)),
            width: sel ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sel) ...[
              const Icon(Icons.check_circle_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 5),
            ],
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  f.name,
                  style: TextStyle(
                    fontSize: 11.8,
                    fontWeight: FontWeight.w800,
                    color: sel ? Colors.white : null,
                  ),
                ),
                Text(
                  highlightOlahan
                      ? 'Olahan: ${formatQtyUnit(f.olahanStock, f.unit)} • ${formatShortRupiah(f.price)}/${formatPriceUnitLabel(f.unit)}'
                      : '${formatShortRupiah(f.price)}/${formatPriceUnitLabel(f.unit)}',
                  style: TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.w700,
                    color: sel
                        ? Colors.white.withValues(alpha: 0.88)
                        : (highlightOlahan ? const Color(0xFFB45309) : muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
