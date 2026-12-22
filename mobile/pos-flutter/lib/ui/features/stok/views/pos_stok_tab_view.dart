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
import 'pos_product_form_sheet.dart';
import 'pos_smart_purchase_sheet.dart';
import 'pos_stock_ops_sheets.dart';
import 'pos_stok_extra_sheets.dart';

/// Tab 3: Stok Penuh (Redesign Berbasis Referensi Square / Shopify POS / Moka / Majoo)
/// - Memantau SELURUH produk & Bahan Internal (termasuk Wrapping Film, Cheffy Film, Mika!)
/// - Banner Peringatan Merah otomatis bila ada item/bahan menipis atau minus
/// - Hanya 3 Aksi Utama harian di layar depan (Kulakan, Harga Cepat, Menu Stok 4-Kelompok)
/// - Pencarian + Scan Barcode Kamera + Action Sheet kontekstual sesuai jenis barang!
class PosStokTabView extends StatefulWidget {
  const PosStokTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosStokTabView> createState() => _PosStokTabViewState();
}

class _PosStokTabViewState extends State<PosStokTabView> {
  String _filter = 'ALL'; // ALL | KRITIS | MINUS | MINTA | BUAH | DURIAN | OBRAL | BAHAN | NONAKTIF
  String _q = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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

  Future<void> _openQuickPriceDialog(PosProduct p) async {
    final priceCtrl = TextEditingController(text: '${p.price.round()}');
    final costCtrl = TextEditingController(text: '${p.cost.round()}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ubah Harga • ${p.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: priceCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Harga Jual / ${formatPriceUnitLabel(p.unit)}',
                prefixText: 'Rp ',
              ),
            ),
            if (widget.vm.canSeeHpp) ...[
              const SizedBox(height: 10),
              TextField(
                controller: costCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'HPP Modal (Khusus Owner)',
                  prefixText: 'Rp ',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan Harga'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) {
      try {
        await widget.vm.quickUpdateProductPrice(
          product: p,
          newPrice: asDouble(priceCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''), p.price),
          newCost: widget.vm.canSeeHpp
              ? asDouble(costCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''), p.cost)
              : null,
        );
        if (mounted) PosToast.show(context, 'Harga ${p.name} diperbarui!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Minta Kulakan • ${p.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        content: TextField(
          controller: noteCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Catatan kebutuhan belanja',
            hintText: 'Mis. 2 krat / 3 roll segera',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tandai')),
        ],
      ),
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
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
                _buildThumb(p, accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                      Text(
                        p.isHiddenInternal
                            ? 'Bahan Internal • Min ${formatQtyUnit(p.minStock, p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}'
                            : '${p.category} • ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}',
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

  Widget _buildThumb(PosProduct p, Color accent) {
    final isMinus = p.stock < 0;
    final isCrit = p.isCriticalStock;
    final icon = p.isSupply
        ? Icons.inventory_2_rounded
        : (p.isDurian ? Icons.workspace_premium_rounded : Icons.eco_rounded);
    final iconColor = isMinus
        ? NfColors.danger
        : (isCrit ? const Color(0xFFD97706) : (p.isSupply ? const Color(0xFF7C3AED) : accent));

    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: SizedBox(
        width: 44,
        height: 44,
        child: p.imgUrl.isNotEmpty
            ? Image.network(
                p.imgUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => PosSquircleIcon(
                  icon: icon,
                  color: iconColor,
                  size: 44,
                  iconSize: 20,
                ),
              )
            : PosSquircleIcon(
                icon: icon,
                color: iconColor,
                size: 44,
                iconSize: 20,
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

    // SEMUA produk & bahan aktif masuk pengawasan Tab Stok! (perbaikan bug Wrapping Film dll.)
    final allProds = vm.products;
    final activeAll = allProds.where((p) => p.active).toList();
    final minusItems = activeAll.where((p) => p.stock < 0).toList();
    final criticalItems = activeAll.where((p) => p.isCriticalStock).toList();
    final alertItems = [...minusItems, ...criticalItems];
    final reqCount = vm.lowStockRequestsCount;
    final menuBadgeCount = vm.pendingTransfersCount + vm.activeCfdCount + reqCount;

    final ql = _q.toLowerCase();
    final shown = allProds.where((p) {
      if (ql.isNotEmpty) {
        if (!p.name.toLowerCase().contains(ql) &&
            !p.barcode.toLowerCase().contains(ql) &&
            !p.category.toLowerCase().contains(ql)) {
          return false;
        }
      }
      switch (_filter) {
        case 'MINUS':
          return p.active && p.stock < 0;
        case 'KRITIS':
          return p.isCriticalStock || (p.active && p.stock < 0);
        case 'MINTA':
          return p.active && p.lowStockRequested;
        case 'BUAH':
          return p.active && !p.isSupply;
        case 'DURIAN':
          return p.active && p.isDurian;
        case 'OBRAL':
          return p.active && p.isObral;
        case 'BAHAN':
          return p.active && p.isSupply;
        case 'NONAKTIF':
          return !p.active;
        default:
          return p.active;
      }
    }).toList()
      ..sort((a, b) {
        if ((a.stock < 0) != (b.stock < 0)) return a.stock < 0 ? -1 : 1;
        if (a.isCriticalStock != b.isCriticalStock) return a.isCriticalStock ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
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
                      onTap: () => setState(() => _filter = 'ALL'),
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
                      onTap: () => setState(() => _filter = 'MINUS'),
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
                      onTap: () => setState(() => _filter = 'KRITIS'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Banner Peringatan Stok Menipis & Minus (pola Moka POS — mencakup Wrapping Film & Bahan!)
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
                          onTap: () => setState(() => _filter = 'KRITIS'),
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

          // 3. HANYA 3 AKSI UTAMA HARIAN (Bersih, bebas tumpukan 8 ikon!)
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

          // 4. Master Produk & Bahan + Tombol + Produk (1 tanda plus saja!)
          PosSectionHeader(
            title: 'Stok Buah & Bahan',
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _q = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Cari buah, bahan (Wrapping), atau barcode...',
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in [
                  (id: 'ALL', label: 'Semua (${activeAll.length})', c: accent),
                  (id: 'KRITIS', label: 'Kritis (${alertItems.length})', c: const Color(0xFFD97706)),
                  (id: 'MINUS', label: 'Minus (${minusItems.length})', c: NfColors.danger),
                  if (reqCount > 0)
                    (id: 'MINTA', label: 'Minta Kulak ($reqCount)', c: const Color(0xFFDB2777)),
                  (id: 'BUAH', label: 'Buah', c: const Color(0xFF15803D)),
                  (id: 'DURIAN', label: 'Durian', c: const Color(0xFFEA580C)),
                  (id: 'OBRAL', label: 'Obral', c: const Color(0xFFDB2777)),
                  (id: 'BAHAN', label: 'Bahan & Packing', c: const Color(0xFF7C3AED)),
                  (id: 'NONAKTIF', label: 'Non-Aktif', c: muted),
                ]) ...[
                  PosPillChip(
                    label: f.label,
                    selected: _filter == f.id,
                    color: f.c,
                    compact: true,
                    onTap: () => setState(() => _filter = f.id),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 5. Daftar Barang & Bahan
          if (shown.isEmpty)
            PosEmptyCard(
              icon: Icons.check_circle_outline_rounded,
              title: 'Tidak ada item pada filter ini',
              subtitle: _filter == 'MINUS'
                  ? 'Semua saldo stok sudah aman tanpa minus!'
                  : 'Coba ubah filter atau kata kunci pencarian.',
              color: accent,
            )
          else
            for (var i = 0; i < shown.length; i++)
              NfStaggeredEntrance(
                index: i.clamp(0, 8),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Builder(builder: (_) {
                    final p = shown[i];
                    final isMinus = p.stock < 0;
                    final isLow = p.isCriticalStock;
                    return NfPressScale(
                      scale: 0.985,
                      onTap: () => _openProductActions(p),
                      child: PosCard(
                        padding: const EdgeInsets.all(12),
                        radius: 18,
                        borderColor: isMinus
                            ? NfColors.danger.withValues(alpha: 0.42)
                            : (isLow ? const Color(0xFFD97706).withValues(alpha: 0.36) : null),
                        child: Row(
                          children: [
                            _buildThumb(p, accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.4,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      if (p.isSupply)
                                        const PosStatusBadge(
                                          label: 'BAHAN',
                                          color: Color(0xFF7C3AED),
                                          compact: true,
                                        )
                                      else if (p.isObral)
                                        const PosStatusBadge(
                                          label: 'OBRAL',
                                          color: Color(0xFFDB2777),
                                          compact: true,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    p.isHiddenInternal
                                        ? 'Bahan Internal • Min ${formatQtyUnit(p.minStock, p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}'
                                        : '${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}',
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      color: muted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                PosStatusBadge(
                                  label: isMinus
                                      ? 'MINUS ${formatQtyUnit(p.stock, p.unit)}'
                                      : (isLow
                                          ? 'MENIPIS ${formatQtyUnit(p.stock, p.unit)}'
                                          : formatQtyUnit(p.stock, p.unit)),
                                  color: isMinus
                                      ? NfColors.danger
                                      : (isLow ? const Color(0xFFD97706) : const Color(0xFF15803D)),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  p.lowStockRequested ? 'Minta Kulak ●' : 'Ketuk aksi ›',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: p.lowStockRequested ? NfColors.danger : muted,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
        ],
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
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      scale: 0.94,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: isDark ? 0.30 : 0.18)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: isDark ? Color.lerp(color, Colors.white, 0.30) : color),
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
