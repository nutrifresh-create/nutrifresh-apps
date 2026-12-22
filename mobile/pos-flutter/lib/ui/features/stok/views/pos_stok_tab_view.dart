import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/pos_scanner_page.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_barcode_label_sheet.dart';
import 'pos_product_form_sheet.dart';
import 'pos_smart_purchase_sheet.dart';
import 'pos_stock_ops_sheets.dart';
import 'pos_stok_extra_sheets.dart';

/// Tab 3: Stok Buah & Bahan Modern (Adaptif HP & Tablet — Referensi Web POS + Square/Shopify)
/// - Memantau SELURUH produk & Bahan Internal (termasuk Wrapping Film, Cheffy Film, Mika)
/// - Banner Peringatan Merah otomatis bila ada item/bahan menipis atau minus
/// - 3 Aksi Utama harian (Kulakan, Harga Cepat, Menu Stok 4-Kelompok)
/// - Filter 2-kolom persis Web POS: Status & Kategori (dengan jumlah item per pilihan)
/// - Urutan default 100% ABJAD A–Z + tampilan kartu/tabel modern lengkap dengan Status Aktif/Non-Aktif,
///   Kategori, Harga Jual/Modal, Stok & Min., PLU/Barcode, tombol cepat + Kulak & Aksi!
class PosStokTabView extends StatefulWidget {
  const PosStokTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosStokTabView> createState() => _PosStokTabViewState();
}

class _PosStokTabViewState extends State<PosStokTabView> {
  // Filter Status persis Web POS + filter operasional cepat:
  // 'SEMUA' | 'AKTIF' | 'KRITIS' | 'MINUS' | 'MINTA' | 'NONAKTIF'
  String _statusFilter = 'SEMUA';
  // Filter Kategori persis Web POS: 'SEMUA' atau nama kategori
  String _categoryFilter = 'SEMUA';
  String _q = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static Color _categoryColor(String cat, {bool isSupply = false}) {
    final l = cat.toLowerCase();
    if (isSupply || l.contains('bahan') || l.contains('perlengkapan')) {
      return const Color(0xFF4F46E5);
    }
    if (l.contains('durian')) return const Color(0xFFB45309);
    if (l.contains('impor')) return const Color(0xFF7C3AED);
    if (l.contains('lokal')) return const Color(0xFF15803D);
    if (l.contains('jus')) return const Color(0xFF0284C7);
    if (l.contains('potong') || l.contains('pack')) return const Color(0xFFEA580C);
    if (l.contains('parsel') || l.contains('gift') || l.contains('paket')) {
      return const Color(0xFFDB2777);
    }
    return const Color(0xFF0F766E);
  }

  static String _cleanCategoryLabel(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^\x20-\x7EÀ-ÿ&/()\- ]'), '').trim();
    return cleaned.isEmpty ? raw.trim() : cleaned;
  }

  bool _matchesCategory(PosProduct p, String selectedCat) {
    if (selectedCat == 'SEMUA') return true;
    final pClean = _cleanCategoryLabel(p.category).toLowerCase();
    final sClean = _cleanCategoryLabel(selectedCat).toLowerCase();
    if (pClean == sClean) return true;
    if (sClean.contains('bahan') && p.isSupply) return true;
    if (sClean.contains('durian') && p.isDurian) return true;
    return pClean.contains(sClean) || sClean.contains(pClean);
  }

  bool _matchesStatus(PosProduct p, String status) {
    switch (status) {
      case 'AKTIF':
        return p.active;
      case 'KRITIS':
        return p.isCriticalStock || (p.active && p.stock < 0);
      case 'MINUS':
        return p.active && p.stock < 0;
      case 'MINTA':
        return p.active && p.lowStockRequested;
      case 'NONAKTIF':
        return !p.active;
      default:
        return true;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'AKTIF':
        return 'Aktif (Dijual)';
      case 'KRITIS':
        return 'Stok Menipis / Kritis';
      case 'MINUS':
        return 'Stok Minus';
      case 'MINTA':
        return 'Minta Kulakan';
      case 'NONAKTIF':
        return 'Non-Aktif (Arsip)';
      default:
        return 'Semua Status';
    }
  }

  Color _statusColor(String status, Color accent, Color muted) {
    switch (status) {
      case 'AKTIF':
        return const Color(0xFF15803D);
      case 'KRITIS':
        return const Color(0xFFD97706);
      case 'MINUS':
        return NfColors.danger;
      case 'MINTA':
        return const Color(0xFFDB2777);
      case 'NONAKTIF':
        return muted;
      default:
        return accent;
    }
  }

  List<String> _buildCategoryList(List<PosProduct> allProds) {
    const standard = [
      'Buah Lokal',
      'Buah Impor',
      'Durian',
      'Aneka Jus Buah',
      'Buah Potong / Pack',
      'Parsel & Gift',
      'Bahan & Perlengkapan',
    ];
    final out = <String>[...standard];
    for (final p in allProds) {
      final clean = _cleanCategoryLabel(p.category);
      if (clean.isEmpty) continue;
      final exists = out.any(
        (e) => _cleanCategoryLabel(e).toLowerCase() == clean.toLowerCase(),
      );
      if (!exists) out.add(clean);
    }
    return out;
  }

  Future<void> _openStatusPicker(List<PosProduct> allProds, Color accent) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final options = [
      (id: 'SEMUA', label: 'Semua Status', sub: 'Tampilkan seluruh item aktif & arsip', ic: Icons.apps_rounded, c: accent),
      (id: 'AKTIF', label: 'Aktif (Dijual)', sub: 'Tampil di Kasir & dipantau alarm stok', ic: Icons.check_circle_rounded, c: const Color(0xFF15803D)),
      (id: 'KRITIS', label: 'Stok Menipis / Kritis', sub: 'Stok 0 atau di bawah batas minimal', ic: Icons.trending_down_rounded, c: const Color(0xFFD97706)),
      (id: 'MINUS', label: 'Stok Minus (Belum Kulak)', sub: 'Terjual sebelum kulakan dicatat', ic: Icons.warning_amber_rounded, c: NfColors.danger),
      (id: 'MINTA', label: 'Daftar Minta Kulakan', sub: 'Item yang ditandai staf untuk dibeli', ic: Icons.assignment_late_rounded, c: const Color(0xFFDB2777)),
      (id: 'NONAKTIF', label: 'Non-Aktif (Arsip)', sub: 'Disembunyikan sementara dari kasir', ic: Icons.archive_outlined, c: const Color(0xFF64748B)),
    ];

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.paddingOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4.5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const Text('Filter Status Stok', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final opt in options) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: NfPressScale(
                  onTap: () {
                    setState(() => _statusFilter = opt.id);
                    Navigator.pop(ctx);
                  },
                  child: PosCard(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                    radius: 16,
                    tintColor: _statusFilter == opt.id
                        ? (isDark ? Color.lerp(NfColors.cardDark, opt.c, 0.18) : Color.lerp(Colors.white, opt.c, 0.08))
                        : null,
                    borderColor: _statusFilter == opt.id ? opt.c.withValues(alpha: 0.5) : null,
                    child: Row(
                      children: [
                        PosSquircleIcon(icon: opt.ic, color: opt.c, size: 36, iconSize: 18, radius: 11),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(opt.label, style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900)),
                              Text(opt.sub, style: TextStyle(fontSize: 11, color: muted)),
                            ],
                          ),
                        ),
                        PosStatusBadge(
                          label: '${allProds.where((p) => _matchesStatus(p, opt.id) && _matchesCategory(p, _categoryFilter)).length}',
                          color: opt.c,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openCategoryPicker(List<PosProduct> allProds, Color accent) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final cats = _buildCategoryList(allProds);

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.90,
        minChildSize: 0.45,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.paddingOf(ctx).bottom + 24),
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4.5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const Text('Filter Kategori Produk & Bahan', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: NfPressScale(
                onTap: () {
                  setState(() => _categoryFilter = 'SEMUA');
                  Navigator.pop(ctx);
                },
                child: PosCard(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                  radius: 16,
                  tintColor: _categoryFilter == 'SEMUA'
                      ? (isDark ? Color.lerp(NfColors.cardDark, accent, 0.18) : Color.lerp(Colors.white, accent, 0.08))
                      : null,
                  borderColor: _categoryFilter == 'SEMUA' ? accent.withValues(alpha: 0.5) : null,
                  child: Row(
                    children: [
                      PosSquircleIcon(icon: Icons.category_rounded, color: accent, size: 36, iconSize: 18, radius: 11),
                      const SizedBox(width: 11),
                      const Expanded(
                        child: Text('Semua Kategori', style: TextStyle(fontSize: 13.6, fontWeight: FontWeight.w900)),
                      ),
                      PosStatusBadge(
                        label: '${allProds.where((p) => _matchesStatus(p, _statusFilter)).length}',
                        color: accent,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            for (final cat in cats) ...[
              Builder(builder: (_) {
                final c = _categoryColor(cat, isSupply: cat.toLowerCase().contains('bahan'));
                final count = allProds
                    .where((p) => _matchesStatus(p, _statusFilter) && _matchesCategory(p, cat))
                    .length;
                final sel = _categoryFilter == cat;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: NfPressScale(
                    onTap: () {
                      setState(() => _categoryFilter = cat);
                      Navigator.pop(ctx);
                    },
                    child: PosCard(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                      radius: 16,
                      tintColor: sel
                          ? (isDark ? Color.lerp(NfColors.cardDark, c, 0.18) : Color.lerp(Colors.white, c, 0.08))
                          : null,
                      borderColor: sel ? c.withValues(alpha: 0.5) : null,
                      child: Row(
                        children: [
                          PosSquircleIcon(
                            icon: cat.toLowerCase().contains('bahan')
                                ? Icons.inventory_2_rounded
                                : (cat.toLowerCase().contains('durian')
                                    ? Icons.workspace_premium_rounded
                                    : Icons.eco_rounded),
                            color: c,
                            size: 36,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(cat, style: const TextStyle(fontSize: 13.6, fontWeight: FontWeight.w900)),
                          ),
                          PosStatusBadge(label: '$count', color: c, compact: true),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _scanBarcode() async {
    final code = await PosScannerPage.open(context);
    if (!mounted || code == null || code.isEmpty) return;
    final clean = code.trim().toLowerCase();
    final exact = firstOrNullOf(
      widget.vm.products.where((p) => p.barcode.trim().toLowerCase() == clean && p.barcode.isNotEmpty),
    );
    if (exact != null) {
      await _openProductActions(exact);
      return;
    }
    _searchCtrl.text = code;
    setState(() => _q = code.trim());
    PosToast.show(context, 'Hasil scan "$code" difilter di daftar stok.');
  }

  Future<void> _toggleStatusQuick(PosProduct p) async {
    if (!widget.vm.canStoreMgmt) {
      PosToast.show(context, 'Hanya Owner / Kepala Toko yang dapat mengubah status Aktif.', isError: true);
      return;
    }
    try {
      await widget.vm.toggleProductActive(p);
      if (mounted) {
        PosToast.show(
          context,
          '${p.name} kini ${!p.active ? 'AKTIF (tampil di kasir)' : 'NON-AKTIF (diarsipkan)'}.',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openQuickPriceDialog(PosProduct p) async {
    final priceCtrl = TextEditingController(text: '${p.price.round()}');
    final costCtrl = TextEditingController(text: '${p.cost.round()}');
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4.5,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.sell_rounded, color: Color(0xFF15803D)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ubah Harga • ${p.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          Text('Langsung berubah di Kasir & Katalog Pelanggan', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Harga Jual / ${formatPriceUnitLabel(p.unit)}',
                    prefixText: 'Rp ',
                  ),
                ),
                if (widget.vm.canSeeHpp) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: costCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'HPP Modal (Khusus Strict Owner)',
                      prefixText: 'Rp ',
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                PosGradientButton(
                  label: 'Simpan Harga',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
                  loading: saving,
                  onTap: () async {
                    setS(() => saving = true);
                    try {
                      await widget.vm.quickUpdateProductPrice(
                        product: p,
                        newPrice: asDouble(priceCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''), p.price),
                        newCost: widget.vm.canSeeHpp
                            ? asDouble(costCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''), p.cost)
                            : null,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'Harga ${p.name} diperbarui!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    priceCtrl.dispose();
    costCtrl.dispose();
  }

  Future<void> _toggleRequestLowStock(PosProduct p) async {
    if (p.lowStockRequested) {
      await widget.vm.setLowStockRequest(p, requested: false);
      if (mounted) PosToast.show(context, '${p.name} dihapus dari Daftar Minta Kulakan.');
      return;
    }
    final noteCtrl = TextEditingController();
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.assignment_late_rounded, color: NfColors.danger),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Minta Kulakan • ${p.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('Akan masuk ke Daftar Minta Kulakan untuk dibeli', style: TextStyle(fontSize: 11.4, color: muted)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: noteCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Catatan kebutuhan belanja',
                  hintText: 'Mis. 2 krat / 3 roll segera',
                ),
              ),
              const SizedBox(height: 16),
              PosGradientButton(
                label: 'Tandai Minta Kulakan',
                icon: Icons.check_circle_rounded,
                colors: const [Color(0xFFDC2626), Color(0xFFEA580C)],
                onTap: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        );
      },
    );
    if (ok == true && mounted) {
      await widget.vm.setLowStockRequest(p, requested: true, note: noteCtrl.text.trim());
      if (mounted) PosToast.show(context, '${p.name} ditandai masuk Daftar Minta Kulakan!');
    }
    noteCtrl.dispose();
  }

  /// Action Sheet kontekstual sesuai jenis item (Buah vs Bahan Internal!).
  Future<void> _openProductActions(PosProduct p) async {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.stok.accent;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.paddingOf(ctx).bottom + 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _buildThumb(p, accent, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                      Text(
                        p.isHiddenInternal
                            ? 'Bahan Internal • Min ${formatQtyUnit(p.minStock, p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}'
                            : '${_cleanCategoryLabel(p.category)} • ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}',
                        style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                PosStatusBadge(
                  label: p.stock < 0
                      ? 'MINUS ${formatQtyUnit(p.stock, p.unit)}'
                      : formatQtyUnit(p.stock, p.unit),
                  color: p.stock < 0
                      ? NfColors.danger
                      : (p.isCriticalStock ? const Color(0xFFD97706) : const Color(0xFF15803D)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.12,
              children: [
                _ActionGridTile(
                  icon: Icons.local_shipping_rounded,
                  label: p.stock < 0 ? 'Lunasi Minus' : 'Kulak / Restok',
                  color: const Color(0xFFD97706),
                  onTap: () {
                    Navigator.pop(ctx);
                    PosSmartPurchaseSheet.show(context, vm: vm, initialProduct: p);
                  },
                ),
                _ActionGridTile(
                  icon: Icons.scale_rounded,
                  label: 'Timbang Ulang',
                  color: const Color(0xFF0284C7),
                  onTap: () {
                    Navigator.pop(ctx);
                    PosOpnameSheet.show(context, vm: vm, initialProduct: p);
                  },
                ),
                _ActionGridTile(
                  icon: p.isSupply ? Icons.category_rounded : Icons.delete_sweep_rounded,
                  label: p.isSupply ? 'Pakai Bahan' : 'Catat Rusak',
                  color: p.isSupply ? const Color(0xFF7C3AED) : NfColors.danger,
                  onTap: () {
                    Navigator.pop(ctx);
                    PosWasteAndSupplySheet.show(context, vm: vm, initialProduct: p);
                  },
                ),
                _ActionGridTile(
                  icon: Icons.assignment_late_rounded,
                  label: p.lowStockRequested ? 'Batal Minta' : 'Minta Kulak',
                  color: p.lowStockRequested ? muted : NfColors.danger,
                  onTap: () {
                    Navigator.pop(ctx);
                    _toggleRequestLowStock(p);
                  },
                ),
                _ActionGridTile(
                  icon: Icons.history_rounded,
                  label: 'Kartu Stok',
                  color: const Color(0xFF0F766E),
                  onTap: () {
                    Navigator.pop(ctx);
                    PosStockCardSheet.show(context, vm: vm, product: p);
                  },
                ),
                _ActionGridTile(
                  icon: Icons.qr_code_rounded,
                  label: 'Stiker Barcode',
                  color: const Color(0xFF0284C7),
                  onTap: () {
                    Navigator.pop(ctx);
                    PosBarcodeLabelSheet.show(context, vm: vm, initialProduct: p);
                  },
                ),
                if (!p.isSupply)
                  _ActionGridTile(
                    icon: Icons.local_offer_rounded,
                    label: 'Obral / Grade',
                    color: const Color(0xFFEA580C),
                    onTap: () {
                      Navigator.pop(ctx);
                      PosObralGradeSheet.show(context, vm: vm, initialProduct: p);
                    },
                  ),
                if (vm.canStoreMgmt && !p.isHiddenInternal)
                  _ActionGridTile(
                    icon: Icons.sell_rounded,
                    label: 'Ubah Harga',
                    color: const Color(0xFF15803D),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openQuickPriceDialog(p);
                    },
                  ),
                if (vm.canStoreMgmt)
                  _ActionGridTile(
                    icon: p.active ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    label: p.active ? 'Non-Aktifkan' : 'Aktifkan',
                    color: p.active ? const Color(0xFF64748B) : const Color(0xFF15803D),
                    onTap: () {
                      Navigator.pop(ctx);
                      _toggleStatusQuick(p);
                    },
                  ),
                if (vm.canStoreMgmt)
                  _ActionGridTile(
                    icon: Icons.edit_rounded,
                    label: p.isSupply ? 'Edit Bahan' : 'Edit Produk',
                    color: const Color(0xFF4F46E5),
                    onTap: () {
                      Navigator.pop(ctx);
                      PosProductFormSheet.show(context, vm: vm, existing: p);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumb(PosProduct p, Color accent, {double size = 46}) {
    final isMinus = p.stock < 0;
    final isCrit = p.isCriticalStock;
    final catColor = _categoryColor(p.category, isSupply: p.isSupply);
    final icon = p.isSupply
        ? Icons.inventory_2_rounded
        : (p.isDurian ? Icons.workspace_premium_rounded : Icons.eco_rounded);
    final iconColor = isMinus
        ? NfColors.danger
        : (isCrit ? const Color(0xFFD97706) : catColor);

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: size,
        height: size,
        child: p.imgUrl.isNotEmpty
            ? Image.network(
                p.imgUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => PosSquircleIcon(
                  icon: icon,
                  color: iconColor,
                  size: size,
                  iconSize: size * 0.45,
                  radius: 14,
                ),
              )
            : PosSquircleIcon(
                icon: icon,
                color: iconColor,
                size: size,
                iconSize: size * 0.45,
                radius: 14,
              ),
      ),
    );
  }

  /// Tampilan baris tabel modern untuk Tablet / layar lebar (`width >= 760`) — mirip Web POS tapi modern.
  Widget _buildWideProductRow(PosProduct p, PosViewModel vm, Color accent) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final isMinus = p.stock < 0;
    final isLow = p.isCriticalStock;
    final catColor = _categoryColor(p.category, isSupply: p.isSupply);
    final stockColor = isMinus
        ? NfColors.danger
        : (isLow ? const Color(0xFFD97706) : (isDark ? Colors.white : const Color(0xFF0F172A)));

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PosCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        radius: 18,
        borderColor: isMinus
            ? NfColors.danger.withValues(alpha: 0.40)
            : (isLow ? const Color(0xFFD97706).withValues(alpha: 0.34) : null),
        child: Row(
          children: [
            // Kolom 1: Foto, Nama & Kategori (flex 34)
            Expanded(
              flex: 34,
              child: Row(
                children: [
                  _buildThumb(p, accent, size: 46),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            PosStatusBadge(
                              label: _cleanCategoryLabel(p.category),
                              color: catColor,
                              compact: true,
                            ),
                            if (p.isObral)
                              const PosStatusBadge(
                                label: 'OBRAL',
                                color: Color(0xFFDB2777),
                                compact: true,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Kolom 2: Status Aktif / Non-Aktif (flex 14)
            Expanded(
              flex: 14,
              child: Align(
                alignment: Alignment.centerLeft,
                child: NfPressScale(
                  onTap: vm.canStoreMgmt ? () => _toggleStatusQuick(p) : null,
                  child: PosStatusBadge(
                    label: p.active ? 'Aktif' : 'Non-Aktif',
                    color: p.active ? const Color(0xFF15803D) : const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Kolom 3: Harga Jual / Modal (flex 20)
            Expanded(
              flex: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.isHiddenInternal
                        ? 'Bahan Internal'
                        : '${formatRupiah(p.price)} / ${formatPriceUnitLabel(p.unit)}',
                    style: TextStyle(
                      fontSize: 12.8,
                      fontWeight: FontWeight.w900,
                      color: p.isHiddenInternal ? const Color(0xFF4F46E5) : const Color(0xFFB45309),
                    ),
                  ),
                  if (vm.canSeeHpp)
                    Text(
                      'Modal: ${formatRupiah(p.cost)}/${formatPriceUnitLabel(p.unit)}',
                      style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Kolom 4: Stok & Min. (flex 15)
            Expanded(
              flex: 15,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatQtyUnit(p.stock, p.unit),
                    style: TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900, color: stockColor),
                  ),
                  Text(
                    'Min: ${formatQtyUnit(p.minStock, p.unit)}',
                    style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                  ),
                  if (isMinus || isLow)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: PosStatusBadge(
                        label: isMinus ? 'Minus' : 'Menipis',
                        color: isMinus ? NfColors.danger : const Color(0xFFD97706),
                        compact: true,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Kolom 5: PLU / Barcode (flex 11)
            Expanded(
              flex: 11,
              child: Text(
                p.barcode.isNotEmpty ? p.barcode : '-',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.8, color: muted, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            // Kolom 6: Aksi Cepat (+ Kulak & Menu ⋮)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NfPressScale(
                  onTap: () => PosSmartPurchaseSheet.show(context, vm: vm, initialProduct: p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.40)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 15, color: Color(0xFFB45309)),
                        SizedBox(width: 3),
                        Text(
                          'Kulak',
                          style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: Color(0xFFB45309)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openProductActions(p),
                  icon: const Icon(Icons.more_vert_rounded, size: 19),
                  tooltip: 'Aksi Produk',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Tampilan kartu modern terstruktur untuk HP Portrait (`width < 760`) — memuat seluruh info Web POS dengan lega.
  Widget _buildMobileProductCard(PosProduct p, PosViewModel vm, Color accent) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final isMinus = p.stock < 0;
    final isLow = p.isCriticalStock;
    final catColor = _categoryColor(p.category, isSupply: p.isSupply);
    final stockColor = isMinus
        ? NfColors.danger
        : (isLow ? const Color(0xFFD97706) : const Color(0xFF15803D));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PosCard(
        padding: const EdgeInsets.all(13),
        radius: 20,
        borderColor: isMinus
            ? NfColors.danger.withValues(alpha: 0.42)
            : (isLow ? const Color(0xFFD97706).withValues(alpha: 0.36) : null),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Baris 1: Foto + Nama + Kategori + Status Aktif/Non-Aktif
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildThumb(p, accent, size: 48),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900, height: 1.2),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          PosStatusBadge(
                            label: _cleanCategoryLabel(p.category),
                            color: catColor,
                            compact: true,
                          ),
                          if (p.isObral)
                            const PosStatusBadge(
                              label: 'OBRAL',
                              color: Color(0xFFDB2777),
                              compact: true,
                            ),
                          if (p.lowStockRequested)
                            const PosStatusBadge(
                              label: 'Minta Kulak',
                              color: NfColors.danger,
                              compact: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NfPressScale(
                  onTap: vm.canStoreMgmt ? () => _toggleStatusQuick(p) : null,
                  child: PosStatusBadge(
                    label: p.active ? 'Aktif' : 'Non-Aktif',
                    color: p.active ? const Color(0xFF15803D) : const Color(0xFF64748B),
                    compact: true,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 11),
            // Baris 2: 2 Blok Rapi (Harga Jual / Modal vs Stok & Min.)
            Row(
              children: [
                Expanded(
                  flex: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF7F9F8),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.isHiddenInternal ? 'STATUS HARGA' : 'HARGA JUAL',
                          style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w800, color: muted, letterSpacing: 0.4),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p.isHiddenInternal
                              ? 'Bahan Internal'
                              : '${formatRupiah(p.price)} / ${formatPriceUnitLabel(p.unit)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.6,
                            fontWeight: FontWeight.w900,
                            color: p.isHiddenInternal ? const Color(0xFF4F46E5) : const Color(0xFFB45309),
                          ),
                        ),
                        if (vm.canSeeHpp)
                          Text(
                            'Modal: ${formatRupiah(p.cost)}/${formatPriceUnitLabel(p.unit)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: (isMinus || isLow)
                          ? stockColor.withValues(alpha: isDark ? 0.16 : 0.08)
                          : (isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF7F9F8)),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'STOK',
                              style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w800, color: muted, letterSpacing: 0.4),
                            ),
                            if (isMinus || isLow) ...[
                              const Spacer(),
                              Text(
                                isMinus ? 'MINUS' : 'MENIPIS',
                                style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w900, color: stockColor),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatQtyUnit(p.stock, p.unit),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900, color: stockColor),
                        ),
                        Text(
                          'Min: ${formatQtyUnit(p.minStock, p.unit)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),
            // Baris 3: PLU + Tombol Cepat + Kulak & Aksi
            Row(
              children: [
                if (p.barcode.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'PLU ${p.barcode}',
                      style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w800, color: muted),
                    ),
                  )
                else
                  Text(
                    'Ketuk Aksi untuk kelola',
                    style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w600),
                  ),
                const Spacer(),
                NfPressScale(
                  onTap: () => PosSmartPurchaseSheet.show(context, vm: vm, initialProduct: p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.40)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 15, color: Color(0xFFB45309)),
                        SizedBox(width: 3),
                        Text(
                          'Kulak',
                          style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: Color(0xFFB45309)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                NfPressScale(
                  onTap: () => _openProductActions(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune_rounded, size: 14, color: accent),
                        const SizedBox(width: 4),
                        Text(
                          'Aksi',
                          style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900, color: accent),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.stok.accent;
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    final allProds = vm.products;
    final activeAll = allProds.where((p) => p.active).toList();
    final minusItems = activeAll.where((p) => p.stock < 0).toList();
    final criticalItems = activeAll.where((p) => p.isCriticalStock).toList();
    final alertItems = [...minusItems, ...criticalItems];
    final reqCount = vm.lowStockRequestsCount;
    final menuBadgeCount = vm.pendingTransfersCount + vm.activeCfdCount + reqCount;

    final ql = _q.toLowerCase();
    // Filter Status + Kategori + Pencarian lalu URUT ABJAD A–Z!
    final shown = allProds.where((p) {
      if (!_matchesStatus(p, _statusFilter)) return false;
      if (!_matchesCategory(p, _categoryFilter)) return false;
      if (ql.isNotEmpty) {
        if (!p.name.toLowerCase().contains(ql) &&
            !p.barcode.toLowerCase().contains(ql) &&
            !p.category.toLowerCase().contains(ql)) {
          return false;
        }
      }
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final stColor = _statusColor(_statusFilter, accent, muted);
    final catColor = _categoryFilter == 'SEMUA'
        ? accent
        : _categoryColor(_categoryFilter, isSupply: _categoryFilter.toLowerCase().contains('bahan'));

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Strip KPI Ringkas (semua aktif termasuk bahan!)
          NfStaggeredEntrance(
            index: 0,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: PosKpiTile(
                      label: 'Item Aktif',
                      value: '${activeAll.length}',
                      icon: Icons.inventory_2_rounded,
                      color: accent,
                      subtitle: 'Buah & bahan',
                      compact: true,
                      onTap: () => setState(() => _statusFilter = 'AKTIF'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosKpiTile(
                      label: 'Stok Minus',
                      value: '${minusItems.length}',
                      icon: Icons.warning_amber_rounded,
                      color: NfColors.danger,
                      subtitle: 'Belum kulak',
                      compact: true,
                      onTap: () => setState(() => _statusFilter = 'MINUS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosKpiTile(
                      label: 'Stok Kritis',
                      value: '${criticalItems.length}',
                      icon: Icons.trending_down_rounded,
                      color: const Color(0xFFD97706),
                      subtitle: 'Menipis / 0',
                      compact: true,
                      onTap: () => setState(() => _statusFilter = 'KRITIS'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Banner Peringatan Stok Menipis & Minus (mencakup Wrapping Film & Bahan!)
          if (alertItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            NfStaggeredEntrance(
              index: 1,
              child: PosCard(
                padding: const EdgeInsets.all(13),
                radius: 20,
                tintColor: NfColors.danger.withValues(alpha: isDark ? 0.18 : 0.07),
                borderColor: NfColors.danger.withValues(alpha: 0.30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const PosSquircleIcon(
                          icon: Icons.warning_rounded,
                          color: NfColors.danger,
                          size: 36,
                          iconSize: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Perhatian: ${alertItems.length} Item Stok Menipis / Minus!',
                                style: const TextStyle(
                                  fontSize: 13.2,
                                  fontWeight: FontWeight.w900,
                                  color: NfColors.danger,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                alertItems
                                    .take(3)
                                    .map((e) => '${e.name} (${formatQtyUnit(e.stock, e.unit)})')
                                    .join(', '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        PosPillChip(
                          label: 'Lihat Stok Kritis',
                          selected: true,
                          color: NfColors.danger,
                          compact: true,
                          onTap: () => setState(() {
                            _statusFilter = 'KRITIS';
                            _categoryFilter = 'SEMUA';
                          }),
                        ),
                        const SizedBox(width: 8),
                        PosPillChip(
                          label: 'Minta Kulak ($reqCount)',
                          icon: Icons.assignment_late_rounded,
                          selected: false,
                          color: const Color(0xFFD97706),
                          compact: true,
                          onTap: () => PosRestockRequestSheet.show(context, vm: vm),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 3. 3 AKSI UTAMA HARIAN
          NfStaggeredEntrance(
            index: 2,
            child: Row(
              children: [
                Expanded(
                  child: _PrimaryStockActionCard(
                    icon: Icons.local_shipping_rounded,
                    label: 'Kulakan',
                    sub: '3 Pola',
                    color: const Color(0xFFD97706),
                    badge: minusItems.isNotEmpty ? '${minusItems.length}' : null,
                    onTap: () => PosSmartPurchaseSheet.show(context, vm: vm),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PrimaryStockActionCard(
                    icon: Icons.bolt_rounded,
                    label: 'Harga Cepat',
                    sub: 'Edit Massal',
                    color: const Color(0xFF15803D),
                    onTap: () => PosQuickPricelistSheet.show(context, vm: vm),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PrimaryStockActionCard(
                    icon: Icons.layers_rounded,
                    label: 'Menu Stok',
                    sub: '4 Kelompok',
                    color: accent,
                    badge: menuBadgeCount > 0 ? '$menuBadgeCount' : null,
                    onTap: () => PosStockMenuSheet.show(context, vm: vm),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 4. Header Stok Produk (Abjad A-Z) + Tombol + Produk
          PosSectionHeader(
            title: 'Stok Produk & Bahan',
            subtitle: 'Urut Abjad A–Z • Item Aktif tampil di Kasir & dipantau alarm stok',
            badge: '${shown.length}',
            color: accent,
            trailing: vm.canStoreMgmt
                ? PosPillChip(
                    label: 'Produk',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => PosProductFormSheet.show(context, vm: vm),
                  )
                : null,
          ),
          const SizedBox(height: 10),

          // Bar Pencarian + Scanner Barcode Kamera
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _q = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Cari nama buah, bahan, atau PLU...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _q.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _q = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              NfPressScale(
                onTap: _scanBarcode,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.13),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.28)),
                  ),
                  child: Icon(Icons.qr_code_scanner_rounded, color: accent, size: 22),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Filter 2-Kolom Persis Web POS (Status + Kategori) — Modern & Mudah Diketuk!
          Row(
            children: [
              Expanded(
                child: _DropdownFilterButton(
                  icon: Icons.verified_outlined,
                  label: _statusLabel(_statusFilter),
                  color: stColor,
                  active: _statusFilter != 'SEMUA',
                  onTap: () => _openStatusPicker(allProds, accent),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DropdownFilterButton(
                  icon: Icons.category_outlined,
                  label: _categoryFilter == 'SEMUA' ? 'Semua Kategori' : _categoryFilter,
                  color: catColor,
                  active: _categoryFilter != 'SEMUA',
                  onTap: () => _openCategoryPicker(allProds, accent),
                ),
              ),
            ],
          ),

          if (_statusFilter != 'SEMUA' || _categoryFilter != 'SEMUA') ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: NfPressScale(
                onTap: () => setState(() {
                  _statusFilter = 'SEMUA';
                  _categoryFilter = 'SEMUA';
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.filter_alt_off_rounded, size: 14, color: muted),
                      const SizedBox(width: 5),
                      Text(
                        'Reset Filter (Tampilkan Semua A–Z)',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Header Kolom Tabel untuk Tablet / Layar Lebar (persis Web POS)
          if (isWide && shown.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF1F5F4),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(flex: 34, child: Text('PRODUK & KATEGORI (A–Z)', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                  const SizedBox(width: 10),
                  Expanded(flex: 14, child: Text('STATUS', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                  const SizedBox(width: 10),
                  Expanded(flex: 20, child: Text(vm.canSeeHpp ? 'HARGA JUAL / MODAL' : 'HARGA JUAL', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                  const SizedBox(width: 10),
                  Expanded(flex: 15, child: Text('STOK & MIN.', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                  const SizedBox(width: 8),
                  Expanded(flex: 11, child: Text('PLU', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                  const SizedBox(width: 8),
                  SizedBox(width: 124, child: Text('AKSI', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted))),
                ],
              ),
            ),
                ],
              ),
            ),
          ),

          // 5. Daftar Barang & Bahan (Urut Abjad A–Z, Lazy Builder 120fps)
          if (shown.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 124),
              sliver: SliverToBoxAdapter(
                child: PosEmptyCard(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Tidak ada item pada filter ini',
                  subtitle: _statusFilter == 'MINUS'
                      ? 'Semua saldo stok sudah aman tanpa minus!'
                      : 'Coba ubah filter Status, Kategori, atau kata kunci pencarian.',
                  color: accent,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 124),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => isWide
                    ? _buildWideProductRow(shown[i], vm, accent)
                    : _buildMobileProductCard(shown[i], vm, accent),
              ),
            ),
        ],
      ),
    );
  }
}

class _DropdownFilterButton extends StatelessWidget {
  const _DropdownFilterButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: isDark ? 0.22 : 0.10)
              : (isDark ? NfColors.cardDark : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? color.withValues(alpha: 0.55) : muted.withValues(alpha: 0.24),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: active ? color : muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: active ? color : null,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 19, color: active ? color : muted),
          ],
        ),
      ),
    );
  }
}

class _PrimaryStockActionCard extends StatelessWidget {
  const _PrimaryStockActionCard({
    required this.icon,
    required this.label,
    required this.sub,
    required this.color,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final String sub;
  final Color color;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      scale: 0.95,
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: PosCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        radius: 20,
        tintColor: isDark
            ? Color.lerp(NfColors.cardDark, color, 0.14)
            : Color.lerp(Colors.white, color, 0.06),
        borderColor: color.withValues(alpha: isDark ? 0.30 : 0.20),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                PosSquircleIcon(icon: icon, color: color, size: 42, iconSize: 21, radius: 14),
                if (badge != null && badge!.isNotEmpty)
                  Positioned(
                    right: -6,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                      decoration: BoxDecoration(
                        color: NfColors.danger,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: Colors.white, width: 1.4),
                      ),
                      child: Text(
                        badge!,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionGridTile extends StatelessWidget {
  const _ActionGridTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NfPressScale(
      scale: 0.94,
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}
