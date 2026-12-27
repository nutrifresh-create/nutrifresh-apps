import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Helper bersama untuk quick note chips (selaras `web/index.html:9910`).
List<String> quickNoteChipsForProduct(CatalogProduct product) {
  final cat = product.category.toLowerCase();
  if (cat.contains('jus')) {
    return const ['Es sedikit', 'Tanpa gula', 'Gula sedikit', 'Es pisah'];
  }
  if (cat.contains('potong')) {
    return const ['Siap santap dingin', 'Potongan sedang', 'Tanpa sendok/tusuk'];
  }
  return const [
    'Siap makan hari ini',
    'Jangan terlalu matang',
    'Pilih yang manis',
    'Ukuran sedang',
  ];
}

const List<String> kWeightPrefs = [
  'Paling mendekati',
  'Boleh lebih dikit',
  'Jangan lebih',
];

String _presetLabel(double q, String unit) {
  final u = unit.toLowerCase();
  if (u == 'gram') {
    if (q >= 1000) {
      final kg = q / 1000.0;
      final t = kg == kg.roundToDouble()
          ? kg.toInt().toString()
          : kg.toStringAsFixed(1).replaceAll('.', ',');
      return '$t Kg';
    }
    return '${q.round()} gr';
  }
  if (u == 'ml') {
    if (q >= 1000) {
      final l = q / 1000.0;
      final t = l == l.roundToDouble()
          ? l.toInt().toString()
          : l.toStringAsFixed(1).replaceAll('.', ',');
      return '$t L';
    }
    return '${q.round()} ml';
  }
  return '${q.round()} $unit';
}

/// Halaman Detail Produk penuh selaras dengan `web/index.html`:
/// - Animasi Hero foto, badge kategori & stok (`Tersedia: 1.000 Kg`), tombol Kembali & Keranjang.
/// - Sliding pill preset berat (`250 gr | 500 gr | 1 Kg | 1,5 Kg`) + input angka editable (`- [ 500 ] + gr`).
/// - Kotak kuning **Jika Berat Buah Tidak Pas Persis** (`Paling mendekati`, `Boleh lebih dikit`, `Jangan lebih`).
/// - Quick note chips 1-tap + kolom catatan bebas.
/// - **Buah & Produk Serupa** horizontal scroll row.
class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({
    super.key,
    required this.product,
    required this.mood,
    this.shopVm,
    this.heroTag,
    this.existingItem,
    this.relatedProducts = const [],
    this.reviews = const [],
    this.averageRating = 0,
    this.cartCount = 0,
    this.onOpenCart,
    this.onOpenParcel,
    this.onOpenWa,
    this.onSelectRelated,
    required this.onSaveToCart,
    this.onRemoveFromCart,
  });

  final CatalogProduct product;
  final NfCategoryMood mood;
  final ShopViewModel? shopVm;
  final String? heroTag;
  final CartItem? existingItem;
  final List<CatalogProduct> relatedProducts;
  final List<OrderReview> reviews;
  final double averageRating;
  final int cartCount;
  final VoidCallback? onOpenCart;
  final ValueChanged<int?>? onOpenParcel;
  final ValueChanged<CatalogProduct>? onOpenWa;
  final ValueChanged<CatalogProduct>? onSelectRelated;
  final ValueChanged<CartItem> onSaveToCart;
  final VoidCallback? onRemoveFromCart;

  /// Membuka Quick-Add / Edit Sheet seperti `+` pada `web/index.html`.
  static Future<void> showQuickSheet(
    BuildContext context, {
    required CatalogProduct product,
    required NfCategoryMood mood,
    CartItem? existingItem,
    required ValueChanged<CartItem> onSaveToCart,
    VoidCallback? onRemoveFromCart,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.48),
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
  int? _selectedParcelBudget;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _noteCtrl;

  ParcelTypeConfig? get _parcelConfig {
    final p = widget.product;
    if (!p.isPreOrderParcel) return null;
    final low = p.cleanName.toLowerCase();
    if (low.contains('piring') || low.contains('keranjang') || low.contains('box')) {
      return ParcelTypeConfig.forKey(p.cleanName);
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _qty = _clampQty(widget.existingItem?.qty ?? widget.product.defaultOrderQty);
    final pCfg = _parcelConfig;
    if (pCfg != null) {
      _selectedParcelBudget = pCfg.snapBudget(widget.product.effectiveDisplayPrice.round());
    }
    _weightPref = widget.existingItem?.weightPref ?? kWeightPrefs.first;
    _qtyCtrl = TextEditingController(text: _qty.round().toString());
    _noteCtrl = TextEditingController(text: widget.existingItem?.itemNote ?? '');
    widget.shopVm?.loadProductReviews(widget.product.cleanName);
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isGram => widget.product.unit.toLowerCase() == 'gram';
  bool get _isWeightOrVol => widget.product.isWeightOrVolumeUnit;
  bool get _isOutOfStock =>
      !widget.product.isJuice &&
      !widget.product.isParcel &&
      widget.product.stock <= 0;
  double get _step => _isWeightOrVol ? 250.0 : 1.0;
  List<double> get _presets =>
      _isWeightOrVol ? const [250, 500, 1000, 1500] : const [1, 2, 3, 4];

  double _clampQty(double raw) {
    final p = widget.product;
    var safe = raw < 1 ? (_isWeightOrVol ? 100.0 : 1.0) : raw;
    if (!p.isJuice && !p.isParcel && p.stock > 0 && safe > p.stock) {
      safe = p.stock;
    }
    return safe;
  }

  void _setQty(double next) {
    final p = widget.product;
    final safe = _clampQty(next);
    if (!p.isJuice && !p.isParcel && p.stock > 0 && next > p.stock) {
      NfToast.show(context, 'Maksimal sesuai stok tersedia (${p.displayStock}).');
    }
    setState(() {
      _qty = safe;
      _qtyCtrl.text = safe.round().toString();
      _qtyCtrl.selection = TextSelection.collapsed(offset: _qtyCtrl.text.length);
    });
  }

  void _toggleQuickNote(String label) {
    NfMotion.tap();
    final parts = _noteCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final idx = parts.indexWhere((e) => e.toLowerCase() == label.toLowerCase());
    if (idx >= 0) {
      parts.removeAt(idx);
    } else {
      parts.add(label);
    }
    setState(() => _noteCtrl.text = parts.join(', '));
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
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final noteChips = quickNoteChipsForProduct(p);
    final activeNotes = _noteCtrl.text
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();

    final liveReviews = widget.shopVm != null
        ? widget.shopVm!.reviewsForProduct(p.cleanName)
        : widget.reviews;
    final liveAvg = widget.shopVm != null
        ? widget.shopVm!.averageRatingForProduct(p.cleanName)
        : widget.averageRating;
    final liveReviewCount = widget.shopVm != null
        ? widget.shopVm!.reviewCountForProduct(p.cleanName)
        : widget.reviews.length;
    final liveCartCount = widget.shopVm?.cartItemCount ?? widget.cartCount;
    final kbBottom = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      backgroundColor: isDark ? NfColors.obsidian : NfColors.ivory,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.36,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: widget.heroTag ?? 'prod_img_${p.id}',
                        child: NfFruitImage(
                          url: p.imgUrl,
                          fit: BoxFit.cover,
                          placeholderColor:
                              isDark ? NfColors.elevatedDark : Colors.white,
                          accentColor: accent,
                          loaderSize: 42,
                          fallbackIconSize: 60,
                        ),
                      ),
                      if (p.needsCatalogWatermark)
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: Image.asset(
                              'assets/images/logo.png',
                              height: 18,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 128),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: isDark ? NfColors.mint : accent,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Tersedia: ${p.displayStock}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _isOutOfStock
                                ? NfColors.danger
                                : (isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      p.cleanName,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 6),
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
                        Flexible(
                          child: Text(
                            formatRupiah(p.effectiveDisplayPrice),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              color: isDark ? NfColors.mint : accent,
                            ),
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
                      ],
                    ),
                    if (p.bundleQty >= 2 && p.bundlePrice > 0) ...[
                      const SizedBox(height: 12),
                      NfPressScale(
                        onTap: () => _setQty(p.bundleQty.toDouble()),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.20 : 0.08),
                            borderRadius: BorderRadius.circular(16),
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
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Paket Hemat: ${_presetLabel(p.bundleQty.toDouble(), p.unit)} = ${formatRupiah(p.bundlePrice)}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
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
                      const SizedBox(height: 12),
                      Text(
                        p.description,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    if (p.isPreOrderParcel) ...[
                      if (_parcelConfig != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xFFB45309).withValues(alpha: 0.28),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Pilih Harga Parsel',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${_parcelConfig!.presets.length} kelas harga',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final b in _parcelConfig!.presets)
                                    ChoiceChip(
                                      label: Text(
                                        '${(b / 1000).round()}rb',
                                        style: const TextStyle(fontWeight: FontWeight.w800),
                                      ),
                                      selected: _selectedParcelBudget == b,
                                      onSelected: (_) {
                                        NfMotion.tap();
                                        setState(() => _selectedParcelBudget = b);
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _SpecialOrderInfoCard(
                        isDark: isDark,
                        accent: const Color(0xFFB45309),
                        icon: Icons.card_giftcard_rounded,
                        title: 'Pesanan Pre-Order Parsel',
                        body:
                            'Dirakit segar sesuai pesanan. Pilih kelas harga di atas lalu atur pilihan buah, kartu ucapan, serta jadwal antar pada langkah berikutnya.',
                      ),
                    ]
                    else if (p.isDynamicPrice)
                      _SpecialOrderInfoCard(
                        isDark: isDark,
                        accent: const Color(0xFFB45309),
                        icon: Icons.chat_rounded,
                        title: 'Harga Menyesuaikan Ukuran & Stok',
                        body:
                            'Harga akhir mengikuti ukuran buah dan stok segar hari ini. Konsultasikan langsung lewat WhatsApp agar tim memilihkan yang terbaik.',
                      )
                    else ...[
                      // Kartu Tentukan Berat / Jumlah (sliding pill + input editable + clamp stok!)
                      _QtyEditorCard(
                        cardBg: cardBg,
                        isDark: isDark,
                        accent: accent,
                        isGram: _isGram,
                        unit: p.unit,
                        presets: _presets,
                        qty: _qty,
                        qtyCtrl: _qtyCtrl,
                        onSelectPreset: _setQty,
                        onStep: (delta) => _setQty(_qty + delta * _step),
                        onTyped: (v) {
                          final parsed = double.tryParse(v);
                          if (parsed != null && parsed > 0) {
                            final clamped = _clampQty(parsed);
                            setState(() {
                              _qty = clamped;
                              if (clamped != parsed) {
                                _qtyCtrl.text = clamped.round().toString();
                                _qtyCtrl.selection = TextSelection.collapsed(
                                  offset: _qtyCtrl.text.length,
                                );
                              }
                            });
                          }
                        },
                      ),

                      if (_isGram) ...[
                        const SizedBox(height: 12),
                        _WeightPrefCard(
                          isDark: isDark,
                          accent: accent,
                          selected: _weightPref,
                          onSelect: (v) => setState(() => _weightPref = v),
                        ),
                      ],

                      const SizedBox(height: 12),
                      _NotesCard(
                        cardBg: cardBg,
                        isDark: isDark,
                        accent: accent,
                        chips: noteChips,
                        activeNotes: activeNotes,
                        controller: _noteCtrl,
                        onToggleChip: _toggleQuickNote,
                        onChanged: () => setState(() {}),
                      ),
                    ],

                    if (liveReviews.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 20,
                                  color: NfColors.amber,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${liveAvg.toStringAsFixed(1)} • $liveReviewCount Ulasan Pelanggan',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (final r in liveReviews.take(5)) ...[
                              const Divider(height: 12),
                              Row(
                                children: [
                                  Text(
                                    r.reviewerName,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '★' * r.rating,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: NfColors.amber,
                                    ),
                                  ),
                                ],
                              ),
                              if (r.tags.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    r.tags.join(' • '),
                                    style: TextStyle(
                                      fontSize: 10.8,
                                      color: isDark ? NfColors.mint : accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              if (r.comment.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    r.comment,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    if (widget.relatedProducts.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Text(
                        'Buah & Produk Serupa',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 174,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: widget.relatedProducts.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                          itemBuilder: (_, i) {
                            final rp = widget.relatedProducts[i];
                            return NfPressScale(
                              onTap: () {
                                Navigator.of(context).pop();
                                widget.onSelectRelated?.call(rp);
                              },
                              child: Container(
                                width: 132,
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: isDark
                                        ? NfColors.hairlineDark
                                        : NfColors.hairlineLight,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: NfFruitImage(
                                          url: rp.imgUrl,
                                          fit: BoxFit.cover,
                                          placeholderColor: isDark
                                              ? NfColors.elevatedDark
                                              : NfColors.ivory,
                                          accentColor: accent,
                                          loaderSize: 22,
                                          fallbackIconSize: 24,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            rp.cleanName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${formatRupiah(rp.price)}/${rp.displayPriceUnit}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: isDark
                                                  ? NfColors.mint
                                                  : accent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          ),

          // Header atas melayang (Kembali + judul singkat + Keranjang)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    NfGlassIconButton(
                      size: 42,
                      tintColor: isDark
                          ? NfColors.obsidian.withValues(alpha: 0.65)
                          : Colors.white.withValues(alpha: 0.88),
                      onTap: () => Navigator.of(context).pop(),
                      child: const Icon(Icons.arrow_back_rounded, size: 20),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NfGlassIconButton(
                          size: 42,
                          tintColor: isDark
                              ? NfColors.obsidian.withValues(alpha: 0.65)
                              : Colors.white.withValues(alpha: 0.88),
                          onTap: () {
                            NfMotion.tap();
                            final q = Uri.encodeQueryComponent(p.cleanName);
                            Share.share(
                              'Cek ${p.cleanName} segar di NutriFresh (${formatRupiah(p.price)}/${p.displayPriceUnit})!\nhttps://nutrifresh.my.id/?cari=$q',
                              subject: '${p.cleanName} — NutriFresh',
                            );
                          },
                          child: const Icon(Icons.share_rounded, size: 19),
                        ),
                        if (widget.onOpenCart != null) ...[
                          const SizedBox(width: 8),
                          NfGlassIconButton(
                            size: 42,
                            tintColor: isDark
                                ? NfColors.obsidian.withValues(alpha: 0.65)
                                : Colors.white.withValues(alpha: 0.88),
                            onTap: widget.onOpenCart,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                const Icon(Icons.shopping_bag_outlined, size: 20),
                                if (liveCartCount > 0)
                                  Positioned(
                                    right: -6,
                                    top: -6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4.5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        '$liveCartCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Bar bawah Estimasi Subtotal + + Keranjang (naik halus bila keyboard muncul)
          Positioned(
            left: 0,
            right: 0,
            bottom: kbBottom,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 18,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          p.isPreOrderParcel
                              ? (_selectedParcelBudget != null ? 'Harga Dipilih' : 'Mulai Dari')
                              : (p.isDynamicPrice
                                  ? 'Harga Mulai'
                                  : 'Estimasi Subtotal'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        NfRollingPrice(
                          amount: p.isPreOrderParcel
                              ? (_selectedParcelBudget ?? p.effectiveDisplayPrice.round())
                              : (p.isDynamicPrice
                                  ? p.effectiveDisplayPrice.round()
                                  : _subtotal),
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: p.isPreOrderParcel
                          ? NfPrimaryButton(
                              label: 'Pesan Parsel',
                              height: 48,
                              accentColor: const Color(0xFFB45309),
                              onPressed: () {
                                NfMotion.tap();
                                Navigator.of(context).pop();
                                widget.onOpenParcel?.call(_selectedParcelBudget);
                              },
                            )
                          : p.isDynamicPrice
                              ? NfPrimaryButton(
                                  label: 'Tanya & Pilih via WA',
                                  height: 48,
                                  accentColor: const Color(0xFFB45309),
                                  onPressed: () {
                                    NfMotion.tap();
                                    widget.onOpenWa?.call(p);
                                  },
                                )
                              : NfPrimaryButton(
                                  label: _isOutOfStock
                                      ? 'Stok Habis'
                                      : (widget.existingItem != null
                                          ? 'Simpan Perubahan'
                                          : '+ Keranjang'),
                                  height: 48,
                                  accentColor: accent,
                                  onPressed: _isOutOfStock
                                      ? null
                                      : () {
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
        ],
      ),
    );
  }
}

/// Bottom sheet ringkas untuk tombol `+` pada kartu buah & edit cepat dari keranjang
/// (selaras persis dengan `Tambah ke Keranjang` di `web/index.html`).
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
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _qty = _clampQty(widget.existingItem?.qty ?? widget.product.defaultOrderQty);
    _weightPref = widget.existingItem?.weightPref ?? kWeightPrefs.first;
    _qtyCtrl = TextEditingController(text: _qty.round().toString());
    _noteCtrl = TextEditingController(text: widget.existingItem?.itemNote ?? '');
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isGram => widget.product.unit.toLowerCase() == 'gram';
  bool get _isWeightOrVol => widget.product.isWeightOrVolumeUnit;
  bool get _isOutOfStock =>
      !widget.product.isJuice &&
      !widget.product.isParcel &&
      widget.product.stock <= 0;
  double get _step => _isWeightOrVol ? 250.0 : 1.0;
  List<double> get _presets =>
      _isWeightOrVol ? const [250, 500, 1000, 1500] : const [1, 2, 3, 4];

  double _clampQty(double raw) {
    final p = widget.product;
    var safe = raw < 1 ? (_isWeightOrVol ? 100.0 : 1.0) : raw;
    if (!p.isJuice && !p.isParcel && p.stock > 0 && safe > p.stock) {
      safe = p.stock;
    }
    return safe;
  }

  void _setQty(double next) {
    final p = widget.product;
    final safe = _clampQty(next);
    if (!p.isJuice && !p.isParcel && p.stock > 0 && next > p.stock) {
      NfToast.show(context, 'Maksimal sesuai stok tersedia (${p.displayStock}).');
    }
    setState(() {
      _qty = safe;
      _qtyCtrl.text = safe.round().toString();
      _qtyCtrl.selection = TextSelection.collapsed(offset: _qtyCtrl.text.length);
    });
  }

  void _toggleQuickNote(String label) {
    NfMotion.tap();
    final parts = _noteCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final idx = parts.indexWhere((e) => e.toLowerCase() == label.toLowerCase());
    if (idx >= 0) {
      parts.removeAt(idx);
    } else {
      parts.add(label);
    }
    setState(() => _noteCtrl.text = parts.join(', '));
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
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final noteChips = quickNoteChipsForProduct(p);
    final activeNotes = _noteCtrl.text
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      widget.existingItem != null
                          ? 'Ubah Pesanan'
                          : 'Tambah ke Keranjang',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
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
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Header kartu hijau lembut seperti web
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.08),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.20),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 64,
                          height: 64,
                          child: NfFruitImage(
                            url: p.imgUrl,
                            fit: BoxFit.cover,
                            placeholderColor:
                                isDark ? NfColors.surfaceDark : Colors.white,
                            accentColor: accent,
                            loaderSize: 22,
                            fallbackIconSize: 26,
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
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${formatRupiah(p.price)} / ${p.displayPriceUnit}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: isDark ? NfColors.mint : accent,
                              ),
                            ),
                            Text(
                              'Tersedia: ${p.displayStock}',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (p.bundleQty >= 2 && p.bundlePrice > 0) ...[
                  const SizedBox(height: 10),
                  NfPressScale(
                    onTap: () {
                      NfMotion.tap();
                      _setQty(p.bundleQty.toDouble());
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.22 : 0.09),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.34),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.local_offer_rounded,
                            size: 16,
                            color: isDark ? NfColors.mint : accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Paket Hemat: ${_presetLabel(p.bundleQty.toDouble(), p.unit)} = ${formatRupiah(p.bundlePrice)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'Ambil Paket',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _QtyEditorCard(
                  cardBg: cardBg,
                  isDark: isDark,
                  accent: accent,
                  isGram: _isGram,
                  unit: p.unit,
                  presets: _presets,
                  qty: _qty,
                  qtyCtrl: _qtyCtrl,
                  onSelectPreset: _setQty,
                  onStep: (delta) => _setQty(_qty + delta * _step),
                  onTyped: (v) {
                    final parsed = double.tryParse(v);
                    if (parsed != null && parsed > 0) {
                      final clamped = _clampQty(parsed);
                      setState(() {
                        _qty = clamped;
                        if (clamped != parsed) {
                          _qtyCtrl.text = clamped.round().toString();
                          _qtyCtrl.selection = TextSelection.collapsed(
                            offset: _qtyCtrl.text.length,
                          );
                        }
                      });
                    }
                  },
                ),
                if (_isGram) ...[
                  const SizedBox(height: 10),
                  _WeightPrefCard(
                    isDark: isDark,
                    accent: accent,
                    selected: _weightPref,
                    onSelect: (v) => setState(() => _weightPref = v),
                  ),
                ],
                const SizedBox(height: 10),
                _NotesCard(
                  cardBg: cardBg,
                  isDark: isDark,
                  accent: accent,
                  chips: noteChips,
                  activeNotes: activeNotes,
                  controller: _noteCtrl,
                  onToggleChip: _toggleQuickNote,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Estimasi Subtotal',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        NfRollingPrice(
                          amount: _subtotal,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: NfPrimaryButton(
                        label: _isOutOfStock
                            ? 'Stok Habis'
                            : (widget.existingItem != null
                                ? 'Simpan Perubahan'
                                : '+ Keranjang'),
                        height: 48,
                        accentColor: accent,
                        onPressed: _isOutOfStock
                            ? null
                            : () {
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

class _QtyEditorCard extends StatelessWidget {
  const _QtyEditorCard({
    required this.cardBg,
    required this.isDark,
    required this.accent,
    required this.isGram,
    required this.unit,
    required this.presets,
    required this.qty,
    required this.qtyCtrl,
    required this.onSelectPreset,
    required this.onStep,
    required this.onTyped,
  });

  final Color cardBg;
  final bool isDark;
  final Color accent;
  final bool isGram;
  final String unit;
  final List<double> presets;
  final double qty;
  final TextEditingController qtyCtrl;
  final ValueChanged<double> onSelectPreset;
  final ValueChanged<int> onStep;
  final ValueChanged<String> onTyped;

  @override
  Widget build(BuildContext context) {
    final opts = presets.map((q) => '${q.round()}').toList();
    final labels = presets.map((q) => _presetLabel(q, unit)).toList();
    final matched = presets.any((q) => (qty - q).abs() < 0.01)
        ? '${qty.round()}'
        : '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tentukan Berat / Jumlah:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          NfSlidingSegment(
            options: opts,
            labels: labels,
            selected: matched,
            accentColor: accent,
            onSelect: (v) {
              final d = double.tryParse(v);
              if (d != null) onSelectPreset(d);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _SquareStepBtn(
                icon: Icons.remove_rounded,
                isDark: isDark,
                onTap: () => onStep(-1),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: isDark ? NfColors.surfaceDark : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: qtyCtrl,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                    onChanged: onTyped,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _SquareStepBtn(
                icon: Icons.add_rounded,
                isDark: isDark,
                onTap: () => onStep(1),
              ),
              const SizedBox(width: 10),
              Text(
                isGram ? 'gr' : unit,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SquareStepBtn extends StatelessWidget {
  const _SquareStepBtn({
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: onTap,
      scale: 0.90,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
        child: Icon(icon, size: 20),
      ),
    );
  }
}

class _WeightPrefCard extends StatelessWidget {
  const _WeightPrefCard({
    required this.isDark,
    required this.accent,
    required this.selected,
    required this.onSelect,
  });

  final bool isDark;
  final Color accent;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2B220F) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? const Color(0xFF854D0E)
              : const Color(0xFFFDE68A),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.scale_rounded,
                size: 16,
                color: NfColors.amber,
              ),
              const SizedBox(width: 6),
              Text(
                'Jika Berat Buah Tidak Pas Persis:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFF78350F),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final pref in kWeightPrefs)
                NfPressScale(
                  onTap: () {
                    NfMotion.tap();
                    onSelect(pref);
                  },
                  child: AnimatedContainer(
                    duration: NfMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected == pref
                          ? (isDark ? accent.withValues(alpha: 0.35) : Colors.white)
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.white.withValues(alpha: 0.72)),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        width: selected == pref ? 1.6 : 1.0,
                        color: selected == pref
                            ? (isDark ? NfColors.mint : accent)
                            : (isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight),
                      ),
                    ),
                    child: Text(
                      pref,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: selected == pref
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: selected == pref
                            ? (isDark ? Colors.white : accent)
                            : (isDark
                                ? NfColors.inkDark
                                : NfColors.inkLight),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Total akhir mengikuti foto & hasil timbangan asli toko sebelum dikirim.',
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? const Color(0xFFFCD34D)
                  : const Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotesCard extends StatelessWidget {
  const _NotesCard({
    required this.cardBg,
    required this.isDark,
    required this.accent,
    required this.chips,
    required this.activeNotes,
    required this.controller,
    required this.onToggleChip,
    required this.onChanged,
  });

  final Color cardBg;
  final bool isDark;
  final Color accent;
  final List<String> chips;
  final Set<String> activeNotes;
  final TextEditingController controller;
  final ValueChanged<String> onToggleChip;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Catatan Buah / Pesanan ',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              Text(
                '(Opsional)',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final ch in chips)
                NfPressScale(
                  onTap: () => onToggleChip(ch),
                  child: AnimatedContainer(
                    duration: NfMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: activeNotes.contains(ch.toLowerCase())
                          ? accent.withValues(alpha: isDark ? 0.30 : 0.12)
                          : (isDark
                              ? NfColors.surfaceDark
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: activeNotes.contains(ch.toLowerCase())
                            ? accent
                            : (isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight),
                      ),
                    ),
                    child: Text(
                      ch,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: activeNotes.contains(ch.toLowerCase())
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: activeNotes.contains(ch.toLowerCase())
                            ? (isDark ? NfColors.mint : accent)
                            : (isDark
                                ? NfColors.inkDark
                                : NfColors.inkLight),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark ? NfColors.surfaceDark : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: TextField(
              controller: controller,
              onChanged: (_) => onChanged(),
              decoration: const InputDecoration(
                border: InputBorder.none,
                labelText: 'Catatan Khusus (opsional)',
                hintText: 'Contoh: Pilih yang agak mengkal / kupas sekalian',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpecialOrderInfoCard extends StatelessWidget {
  const _SpecialOrderInfoCard({
    required this.isDark,
    required this.accent,
    required this.icon,
    required this.title,
    required this.body,
  });

  final bool isDark;
  final Color accent;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.20 : 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: isDark ? const Color(0xFFFDE68A) : accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12.2,
                    height: 1.4,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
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
