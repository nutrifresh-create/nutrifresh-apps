import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';

/// Pemilih Produk / Bahan Penuh Berbasis Pencarian (tanpa batas `.take(25)`!).
/// Mendukung pencarian nama, kategori, dan kode PLU/Barcode, serta highlight stok minus/kritis.
class PosProductPickerSheet {
  static Future<PosProduct?> show(
    BuildContext context, {
    required List<PosProduct> products,
    PosProduct? selected,
    String title = 'Pilih Buah / Produk',
    String hintText = 'Ketik nama buah, bahan, atau PLU...',
    Color accent = const Color(0xFF0F766E),
    bool prioritizeMinus = false,
  }) async {
    var search = '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return NfMotion.showSmoothSheet<PosProduct>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final ql = search.trim().toLowerCase();
          final items = products.where((p) {
            if (ql.isEmpty) return true;
            return p.name.toLowerCase().contains(ql) ||
                p.category.toLowerCase().contains(ql) ||
                p.barcode.toLowerCase().contains(ql);
          }).toList()
            ..sort((a, b) {
              if (prioritizeMinus && (a.stock < 0) != (b.stock < 0)) {
                return a.stock < 0 ? -1 : 1;
              }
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
                              '$title (${items.length})',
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
                        decoration: InputDecoration(
                          hintText: hintText,
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: PosEmptyCard(
                            icon: Icons.search_off_rounded,
                            title: 'Produk tidak ditemukan',
                            subtitle: 'Coba kata kunci lain atau periksa filter kategori.',
                            color: accent,
                          ),
                        )
                      : ListView.builder(
                          controller: sc,
                          padding: EdgeInsets.fromLTRB(
                            14,
                            0,
                            14,
                            MediaQuery.viewInsetsOf(ctx).bottom + 24,
                          ),
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final prod = items[i];
                            final isSel = selected?.id == prod.id;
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
                                      ? accent
                                      : (isMin ? NfColors.danger.withValues(alpha: 0.45) : null),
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
                                                    prod.name,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12.6,
                                                      fontWeight: FontWeight.w900,
                                                    ),
                                                  ),
                                                ),
                                                if (prod.isObral) ...[
                                                  const SizedBox(width: 4),
                                                  const PosStatusBadge(
                                                    label: 'OBRAL',
                                                    color: Color(0xFFEA580C),
                                                    compact: true,
                                                  ),
                                                ],
                                              ],
                                            ),
                                            Text(
                                              '${prod.category} • ${formatRupiah(prod.price)}/${formatPriceUnitLabel(prod.unit)}${prod.barcode.isNotEmpty ? ' • PLU ${prod.barcode}' : ''}',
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
                                                ? const Color(0xFFD97706)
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
  }
}

/// Tombol pemicu pemilih produk searchable yang ringkas & informatif (pengganti Dropdown panjang).
class PosProductPickerTrigger extends StatelessWidget {
  const PosProductPickerTrigger({
    super.key,
    required this.selected,
    required this.onTap,
    this.placeholder = 'Ketuk pilih buah / produk...',
    this.subtitleOverride,
    this.accent = const Color(0xFF0F766E),
    this.label,
  });

  final PosProduct? selected;
  final VoidCallback onTap;
  final String placeholder;
  final String? subtitleOverride;
  final Color accent;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final p = selected;
    final isMin = p != null && p.stock < 0;

    return NfPressScale(
      scale: 0.985,
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: isDark ? NfColors.cardDark : Colors.white,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: isMin ? NfColors.danger.withValues(alpha: 0.65) : accent.withValues(alpha: 0.38),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              size: 18,
              color: isMin ? NfColors.danger : accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null && label!.isNotEmpty)
                    Text(
                      label!,
                      style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w800, color: muted),
                    ),
                  Text(
                    p?.name ?? placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                  ),
                  if (p != null)
                    Text(
                      subtitleOverride ??
                          'Stok: ${formatQtyUnit(p.stock, p.unit)} • ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.4,
                        color: isMin ? NfColors.danger : muted,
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
    );
  }
}

/// Toggle pill ringkas `Gram` ↔ `Kg` (atau `ml` ↔ `Liter`) agar staf tidak pernah salah satuan!
class PosGramKgToggle extends StatelessWidget {
  const PosGramKgToggle({
    super.key,
    required this.unitMode,
    required this.onChanged,
    this.accent = const Color(0xFF0F766E),
    this.isLiquid = false,
  });

  /// `'Gram'` | `'Kg'` (atau `'ml'` | `'Liter'` jika `isLiquid == true`)
  final String unitMode;
  final ValueChanged<String> onChanged;
  final Color accent;
  final bool isLiquid;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final opts = isLiquid ? const ['ml', 'Liter'] : const ['Gram', 'Kg'];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: muted.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in opts)
            GestureDetector(
              onTap: () {
                if (unitMode != o) {
                  NfMotion.tap();
                  onChanged(o);
                }
              },
              child: AnimatedContainer(
                duration: NfMotion.d(NfMotion.fast),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: unitMode == o ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  o,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: unitMode == o
                        ? Colors.white
                        : (isDark ? Colors.white70 : const Color(0xFF475569)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Penampil foto layar penuh (Nota Kulakan, Bukti TF, Buah Rijek) dengan zoom pinch.
class PosImageLightbox {
  static Future<void> show(
    BuildContext context, {
    required String imageUrl,
    required String title,
  }) async {
    if (imageUrl.trim().isEmpty) return;
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.96,
          minChildSize: 0.55,
          builder: (_, __) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Center(
                    child: Image.network(
                      imageUrl,
                      fit: BoxFit.contain,
                      loadingBuilder: (_, child, prog) {
                        if (prog == null) return child;
                        return const Center(child: NfFruitMorphLoader(size: 36));
                      },
                      errorBuilder: (_, __, ___) => Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.broken_image_outlined, size: 42, color: muted),
                            const SizedBox(height: 8),
                            Text('Gagal memuat gambar', style: TextStyle(color: muted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
