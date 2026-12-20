import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';

/// Halaman detail buah penuh dengan animasi **Hero** foto dari kartu ke header,
/// preset berat, promo paket hemat, catatan, dan tombol kaca melayang.
class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({
    super.key,
    required this.product,
    required this.mood,
    this.heroTag,
    this.existingItem,
    required this.onSaveToCart,
    this.onRemoveFromCart,
    this.isQuickSheet = false,
  });

  final CatalogProduct product;
  final NfCategoryMood mood;
  final String? heroTag;
  final CartItem? existingItem;
  final ValueChanged<CartItem> onSaveToCart;
  final VoidCallback? onRemoveFromCart;
  final bool isQuickSheet;

  /// Membuka Quick-Add / Edit Sheet seperti `+` di `web/index.html` (`nf-mode-quicksheet`).
  static Future<void> showQuickSheet(
    BuildContext context, {
    required CatalogProduct product,
    required NfCategoryMood mood,
    CartItem? existingItem,
    required ValueChanged<CartItem> onSaveToCart,
    VoidCallback? onRemoveFromCart,
  }) {
    NfMotion.light();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.46),
      builder: (_) => _ProductQuickSheet(
        product: product,
        mood: mood,
        existingItem: existingItem,
        onSaveToCart: onSaveToCart,
        onRemoveFromCart: onRemoveFromCart,
      ),
    );
  }

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  late double _qty;
  late String _weightPref;
  late final TextEditingController _noteCtrl;

  static const _weightPrefs = [
    'Boleh lebih sedikit',
    'Pas / semaksimal mungkin',
    'Pilih yang agak mentah',
    'Pilih yang langsung matang',
  ];

  @override
  void initState() {
    super.initState();
    _qty = widget.existingItem?.qty ?? widget.product.defaultOrderQty;
    _weightPref =
        widget.existingItem?.weightPref ?? 'Boleh lebih sedikit';
    _noteCtrl = TextEditingController(text: widget.existingItem?.itemNote ?? '');
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isGram => widget.product.unit.toLowerCase() == 'gram';
  double get _step => _isGram ? 250.0 : 1.0;

  List<double> get _presets {
    if (_isGram) return const [250, 500, 750, 1000, 1500, 2000];
    return const [1, 2, 3, 4];
  }

  String _presetLabel(double q) {
    if (_isGram) {
      if (q >= 1000) {
        final kg = q / 1000.0;
        return '${kg == kg.roundToDouble() ? kg.toInt() : kg.toStringAsFixed(1).replaceAll('.', ',')} Kg';
      }
      return '${q.round()} gr';
    }
    return '${q.round()} ${widget.product.unit}';
  }

  int get _subtotal => calculateLineAmount(
        price: widget.product.price,
        unit: widget.product.unit,
        qty: _qty,
        bundleQty: widget.product.bundleQty,
        bundlePrice: widget.product.bundlePrice,
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.mood.accent;
    final p = widget.product;

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: isDark ? NfColors.obsidian : NfColors.ivory,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.42,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: widget.heroTag ?? 'prod_img_${p.id}',
                        child: Container(
                          color: isDark ? NfColors.elevatedDark : NfColors.limeMist.withValues(alpha: 0.45),
                          child: p.imgUrl.startsWith('http')
                              ? Image.network(
                                  p.imgUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.eco_rounded,
                                    size: 64,
                                    color: accent.withValues(alpha: 0.55),
                                  ),
                                )
                              : Icon(
                                  Icons.eco_rounded,
                                  size: 64,
                                  color: accent.withValues(alpha: 0.55),
                                ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        height: 80,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                (isDark ? NfColors.obsidian : NfColors.ivory),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 140),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.28 : 0.12),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            p.displayCategory,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Color.lerp(accent, Colors.white, 0.55)!
                                  : accent,
                            ),
                          ),
                        ),
                        if (p.isPromo && p.discountPercent > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFB4322B),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'Hemat ${p.discountPercent}%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      p.cleanName,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        if (p.isDynamicPrice)
                          const Text(
                            'Mulai ',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: NfColors.amber,
                            ),
                          ),
                        Text(
                          formatRupiah(p.price),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Color.lerp(accent, Colors.white, 0.55)!
                                : accent,
                          ),
                        ),
                        Text(
                          ' / ${p.displayPriceUnit}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        if (p.origPrice > p.price) ...[
                          const SizedBox(width: 10),
                          Text(
                            formatRupiah(p.origPrice),
                            style: TextStyle(
                              fontSize: 13.5,
                              decoration: TextDecoration.lineThrough,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Stok toko: ${p.displayStock}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color:
                            isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                    if (p.bundleQty >= 2 && p.bundlePrice > 0) ...[
                      const SizedBox(height: 14),
                      NfPressScale(
                        onTap: () => setState(() => _qty = p.bundleQty.toDouble()),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.20 : 0.08),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.30),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.local_offer_rounded,
                                size: 18,
                                color: isDark ? NfColors.mint : accent,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Paket Hemat: ${_presetLabel(p.bundleQty.toDouble())} = ${formatRupiah(p.bundlePrice)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const Text(
                                'Pakai',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (p.description.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        p.description,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: isDark
                              ? NfColors.inkDark.withValues(alpha: 0.85)
                              : NfColors.inkLight.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Text(
                      _isGram ? 'Pilih Berat' : 'Pilih Jumlah',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in _presets)
                          NfPressScale(
                            onTap: () => setState(() => _qty = preset),
                            child: AnimatedContainer(
                              duration: NfMotion.fast,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: (_qty - preset).abs() < 0.01
                                    ? accent
                                    : (isDark
                                        ? NfColors.surfaceDark
                                        : Colors.white),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: (_qty - preset).abs() < 0.01
                                      ? accent
                                      : (isDark
                                          ? NfColors.hairlineDark
                                          : NfColors.hairlineLight),
                                ),
                              ),
                              child: Text(
                                _presetLabel(preset),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: (_qty - preset).abs() < 0.01
                                      ? Colors.white
                                      : (isDark
                                          ? NfColors.inkDark
                                          : NfColors.inkLight),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        NfGlassIconButton(
                          size: 46,
                          onTap: () {
                            if (_qty - _step >= _step) {
                              setState(() => _qty -= _step);
                            }
                          },
                          child: const Icon(Icons.remove_rounded),
                        ),
                        Expanded(
                          child: Text(
                            _presetLabel(_qty),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        NfGlassIconButton(
                          size: 46,
                          onTap: () => setState(() => _qty += _step),
                          child: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                    if (_isGram) ...[
                      const SizedBox(height: 22),
                      Text(
                        'Preferensi Timbangan',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final pref in _weightPrefs)
                            NfPressScale(
                              onTap: () => setState(() => _weightPref = pref),
                              child: AnimatedContainer(
                                duration: NfMotion.fast,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: _weightPref == pref
                                      ? accent.withValues(
                                          alpha: isDark ? 0.30 : 0.14,
                                        )
                                      : (isDark
                                          ? NfColors.surfaceDark
                                          : Colors.white),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: _weightPref == pref
                                        ? accent
                                        : (isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight),
                                  ),
                                ),
                                child: Text(
                                  pref,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _weightPref == pref
                                        ? (isDark ? Colors.white : accent)
                                        : (isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    NfUnderlineField(
                      controller: _noteCtrl,
                      label: 'Catatan (mis. kupas, potong, manis)',
                      icon: Icons.edit_note_rounded,
                      textInputAction: TextInputAction.done,
                    ),
                  ]),
                ),
              ),
            ],
          ),

          // Tombol kembali kaca melayang
          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: NfGlassIconButton(
                  size: 44,
                  tintColor: isDark
                      ? NfColors.obsidian.withValues(alpha: 0.55)
                      : Colors.white.withValues(alpha: 0.72),
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(Icons.arrow_back_rounded, size: 20),
                ),
              ),
            ),
          ),

          // Bar simpan ke keranjang kaca melayang di bawah
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: NfGlassSurface(
                  borderRadius: BorderRadius.circular(26),
                  blur: 24,
                  padding: const EdgeInsets.all(14),
                  tintColor: isDark
                      ? NfColors.surfaceDark.withValues(alpha: 0.80)
                      : Colors.white.withValues(alpha: 0.82),
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Estimasi',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            formatRupiah(_subtotal),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: NfPrimaryButton(
                          label: widget.existingItem != null
                              ? 'Perbarui Keranjang'
                              : 'Tambah ke Keranjang',
                          height: 50,
                          accentColor: accent,
                          onPressed: () {
                            NfMotion.success();
                            widget.onSaveToCart(
                              CartItem(
                                productId: p.id,
                                name: p.cleanName,
                                category: p.category,
                                unit: p.unit,
                                price: p.price,
                                qty: _qty,
                                imgUrl: p.imgUrl,
                                bundleQty: p.bundleQty,
                                bundlePrice: p.bundlePrice,
                                weightPref: _weightPref,
                                itemNote: _noteCtrl.text.trim(),
                              ),
                            );
                            Navigator.of(context).pop();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet ringkas untuk tombol `+` pada kartu buah & edit cepat dari keranjang
/// (selaras dengan `openCustomerItemModal(id, 'quick')` pada `web/index.html`).
class _ProductQuickSheet extends StatefulWidget {
  const _ProductQuickSheet({
    required this.product,
    required this.mood,
    this.existingItem,
    required this.onSaveToCart,
    this.onRemoveFromCart,
  });

  final CatalogProduct product;
  final NfCategoryMood mood;
  final CartItem? existingItem;
  final ValueChanged<CartItem> onSaveToCart;
  final VoidCallback? onRemoveFromCart;

  @override
  State<_ProductQuickSheet> createState() => _ProductQuickSheetState();
}

class _ProductQuickSheetState extends State<_ProductQuickSheet> {
  late double _qty;
  late String _weightPref;
  late final TextEditingController _noteCtrl;

  static const _weightPrefs = [
    'Boleh lebih sedikit',
    'Pas / semaksimal mungkin',
    'Pilih yang agak mentah',
    'Pilih yang langsung matang',
  ];

  @override
  void initState() {
    super.initState();
    _qty = widget.existingItem?.qty ?? widget.product.defaultOrderQty;
    _weightPref = widget.existingItem?.weightPref ?? 'Boleh lebih sedikit';
    _noteCtrl = TextEditingController(text: widget.existingItem?.itemNote ?? '');
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isGram => widget.product.unit.toLowerCase() == 'gram';
  double get _step => _isGram ? 250.0 : 1.0;

  List<double> get _presets =>
      _isGram ? const [250, 500, 750, 1000, 1500, 2000] : const [1, 2, 3, 4];

  String _labelFor(double q) {
    if (_isGram) {
      if (q >= 1000) {
        final kg = q / 1000.0;
        return '${kg == kg.roundToDouble() ? kg.toInt() : kg.toStringAsFixed(1).replaceAll('.', ',')} Kg';
      }
      return '${q.round()} gr';
    }
    return '${q.round()} ${widget.product.unit}';
  }

  int get _subtotal => calculateLineAmount(
        price: widget.product.price,
        unit: widget.product.unit,
        qty: _qty,
        bundleQty: widget.product.bundleQty,
        bundlePrice: widget.product.bundlePrice,
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = widget.product;
    final accent = widget.mood.accent;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 72,
                        height: 72,
                        color: isDark ? NfColors.elevatedDark : NfColors.ivory,
                        child: p.imgUrl.startsWith('http')
                            ? Image.network(
                                p.imgUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(
                                  Icons.eco_rounded,
                                  color: accent.withValues(alpha: 0.6),
                                ),
                              )
                            : Icon(
                                Icons.eco_rounded,
                                color: accent.withValues(alpha: 0.6),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.cleanName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatRupiah(p.price)} / ${p.displayPriceUnit}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: isDark ? NfColors.mint : accent,
                            ),
                          ),
                          Text(
                            'Stok: ${p.displayStock}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.existingItem != null &&
                        widget.onRemoveFromCart != null)
                      IconButton(
                        tooltip: 'Hapus dari keranjang',
                        onPressed: () {
                          widget.onRemoveFromCart!();
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: NfColors.danger,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _presets)
                      NfPressScale(
                        onTap: () => setState(() => _qty = preset),
                        child: AnimatedContainer(
                          duration: NfMotion.fast,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: (_qty - preset).abs() < 0.01
                                ? accent
                                : (isDark
                                    ? NfColors.elevatedDark
                                    : NfColors.ivory),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: (_qty - preset).abs() < 0.01
                                  ? accent
                                  : (isDark
                                      ? NfColors.hairlineDark
                                      : NfColors.hairlineLight),
                            ),
                          ),
                          child: Text(
                            _labelFor(preset),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: (_qty - preset).abs() < 0.01
                                  ? Colors.white
                                  : (isDark
                                      ? NfColors.inkDark
                                      : NfColors.inkLight),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    NfGlassIconButton(
                      size: 42,
                      onTap: () {
                        if (_qty - _step >= _step) {
                          setState(() => _qty -= _step);
                        }
                      },
                      child: const Icon(Icons.remove_rounded),
                    ),
                    Expanded(
                      child: Text(
                        _labelFor(_qty),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    NfGlassIconButton(
                      size: 42,
                      onTap: () => setState(() => _qty += _step),
                      child: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                if (_isGram) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pref in _weightPrefs)
                        ChoiceChip(
                          label: Text(pref, style: const TextStyle(fontSize: 11.5)),
                          selected: _weightPref == pref,
                          onSelected: (_) => setState(() => _weightPref = pref),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                NfUnderlineField(
                  controller: _noteCtrl,
                  label: 'Catatan (opsional, mis. kupas/matang)',
                  icon: Icons.edit_note_rounded,
                  textInputAction: TextInputAction.done,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Estimasi',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        Text(
                          formatRupiah(_subtotal),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: NfPrimaryButton(
                        label: widget.existingItem != null
                            ? 'Simpan Perubahan'
                            : '+ Keranjang',
                        height: 48,
                        accentColor: accent,
                        onPressed: () {
                          NfMotion.success();
                          widget.onSaveToCart(
                            CartItem(
                              productId: p.id,
                              name: p.cleanName,
                              category: p.category,
                              unit: p.unit,
                              price: p.price,
                              qty: _qty,
                              imgUrl: p.imgUrl,
                              bundleQty: p.bundleQty,
                              bundlePrice: p.bundlePrice,
                              weightPref: _weightPref,
                              itemNote: _noteCtrl.text.trim(),
                            ),
                          );
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
