import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_form_sheet.dart';
import 'pos_smart_purchase_sheet.dart';
import 'pos_stock_ops_sheets.dart';

/// Tab 3: Stok Penuh (Gelombang 4)
/// - KPI Ringkas (Aktif, Minus, Kritis) yang bisa diketuk langsung untuk filter
/// - Grab-Style Squircle Action Hub (2x4 tombol operasional rapi, nol tumpukan tombol!)
/// - Master Produk dengan Pencarian, Filter Status/Kategori, & Action Sheet per produk
/// - Strict RBAC: HPP/Modal HANYA muncul untuk Strict Owner (`vm.canSeeHpp`).
class PosStokTabView extends StatefulWidget {
  const PosStokTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosStokTabView> createState() => _PosStokTabViewState();
}

class _PosStokTabViewState extends State<PosStokTabView> {
  String _filter = 'ALL'; // ALL | MINUS | KRITIS | DURIAN | OBRAL | BAHAN | NONAKTIF
  String _q = '';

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
                        '${p.category} • ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}'
                        '${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}',
                        style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                PosStatusBadge(
                  label: p.stock < 0
                      ? 'MINUS ${formatQtyUnit(p.stock, p.unit)}'
                      : formatQtyUnit(p.stock, p.unit),
                  color: p.stock < 0 ? NfColors.danger : const Color(0xFF15803D),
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
                  icon: Icons.delete_sweep_rounded,
                  label: p.isSupply ? 'Pakai Bahan' : 'Catat Rusak',
                  color: NfColors.danger,
                  onTap: () {
                    Navigator.pop(ctx);
                    PosWasteAndSupplySheet.show(context, vm: vm, initialProduct: p);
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
                if (vm.canStoreMgmt)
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
                    label: 'Edit Produk',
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
                  icon: p.isDurian ? Icons.workspace_premium_rounded : Icons.eco_rounded,
                  color: isMinus ? NfColors.danger : accent,
                  size: 44,
                  iconSize: 20,
                ),
              )
            : PosSquircleIcon(
                icon: p.isDurian ? Icons.workspace_premium_rounded : Icons.eco_rounded,
                color: isMinus ? NfColors.danger : accent,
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

    final allProds = vm.products;
    final activeProds = allProds.where((p) => p.active && !p.isHiddenInternal).toList();
    final minusCount = allProds.where((p) => p.active && p.stock < 0).length;
    final lowCount =
        activeProds.where((p) => p.stock >= 0 && p.stock <= p.minStock && p.minStock > 0).length;

    final shown = allProds.where((p) {
      if (_q.isNotEmpty) {
        final ql = _q.toLowerCase();
        if (!p.name.toLowerCase().contains(ql) && !p.barcode.toLowerCase().contains(ql)) {
          return false;
        }
      }
      switch (_filter) {
        case 'MINUS':
          return p.active && p.stock < 0;
        case 'KRITIS':
          return p.active && !p.isHiddenInternal && p.stock <= p.minStock && p.minStock > 0;
        case 'DURIAN':
          return p.active && p.isDurian;
        case 'OBRAL':
          return p.active && p.isObral;
        case 'BAHAN':
          return p.active && p.isSupply;
        case 'NONAKTIF':
          return !p.active;
        default:
          return p.active && !p.isHiddenInternal;
      }
    }).toList()
      ..sort((a, b) {
        if ((a.stock < 0) != (b.stock < 0)) return a.stock < 0 ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
        children: [
          // 1. Strip KPI Ringkas
          NfStaggeredEntrance(
            index: 0,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: PosKpiTile(
                      label: 'Produk Aktif',
                      value: '${activeProds.length}',
                      icon: Icons.inventory_2_rounded,
                      color: accent,
                      subtitle: 'Siap jual',
                      compact: true,
                      onTap: () => setState(() => _filter = 'ALL'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosKpiTile(
                      label: 'Stok Minus',
                      value: '$minusCount',
                      icon: Icons.warning_amber_rounded,
                      color: NfColors.danger,
                      subtitle: 'Belum Kulak',
                      compact: true,
                      onTap: () => setState(() => _filter = 'MINUS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosKpiTile(
                      label: 'Stok Kritis',
                      value: '$lowCount',
                      icon: Icons.trending_down_rounded,
                      color: const Color(0xFFD97706),
                      subtitle: 'Perlu restok',
                      compact: true,
                      onTap: () => setState(() => _filter = 'KRITIS'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Grab-Style Squircle Action Hub (2x4 rapi & mudah dipahami!)
          NfStaggeredEntrance(
            index: 1,
            child: PosCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PosSectionHeader(
                    title: 'Aksi Operasional Stok',
                    subtitle: 'Ketuk menu untuk kulak, opname, dapur, atau mutasi cabang',
                    color: Color(0xFF0284C7),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (_, box) {
                      final cols = box.maxWidth >= 600 ? 8 : 4;
                      return GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: cols,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 8,
                        childAspectRatio: cols == 8 ? 0.92 : 0.88,
                        children: [
                          _HubSquircleBtn(
                            icon: Icons.local_shipping_rounded,
                            label: 'Smart Kulak',
                            color: const Color(0xFFD97706),
                            badge: minusCount > 0 ? '$minusCount' : null,
                            onTap: () => PosSmartPurchaseSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.scale_rounded,
                            label: 'Timbang Ulang',
                            color: const Color(0xFF0284C7),
                            onTap: () => PosOpnameSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.delete_sweep_rounded,
                            label: 'Buah Rusak',
                            color: NfColors.danger,
                            onTap: () => PosWasteAndSupplySheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.blender_rounded,
                            label: 'Dapur & Parsel',
                            color: const Color(0xFF7C3AED),
                            onTap: () => PosKitchenSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.local_offer_rounded,
                            label: 'Obral / Grade',
                            color: const Color(0xFFEA580C),
                            onTap: () => PosObralGradeSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.compare_arrows_rounded,
                            label: 'Mutasi Cabang',
                            color: const Color(0xFF4F46E5),
                            badge: vm.pendingTransfersCount > 0
                                ? '${vm.pendingTransfersCount}'
                                : null,
                            onTap: () => PosBranchTransferSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.festival_rounded,
                            label: 'Event CFD',
                            color: const Color(0xFF0F766E),
                            badge: vm.activeCfdCount > 0 ? 'LIVE' : null,
                            onTap: () => PosCfdEventSheet.show(context, vm: vm),
                          ),
                          _HubSquircleBtn(
                            icon: Icons.workspace_premium_rounded,
                            label: 'Keep Durian',
                            color: const Color(0xFFB45309),
                            badge: vm.activeDurianHoldsCount > 0
                                ? '${vm.activeDurianHoldsCount}'
                                : null,
                            onTap: () => PosDurianHoldsSheet.show(context, vm: vm),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 3. Master Produk Header + Tombol Tambah Produk (Owner / Kepala Toko)
          PosSectionHeader(
            title: 'Master Produk & Stok Cabang',
            badge: '${shown.length}',
            color: accent,
            trailing: vm.canStoreMgmt
                ? PosPillChip(
                    label: '+ Produk',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => PosProductFormSheet.show(context, vm: vm),
                  )
                : null,
          ),
          const SizedBox(height: 10),
          TextField(
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: const InputDecoration(
              hintText: 'Cari nama buah, bahan, atau barcode...',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in [
                  (id: 'ALL', label: 'Semua (${activeProds.length})', c: accent),
                  (id: 'MINUS', label: 'Minus ($minusCount)', c: NfColors.danger),
                  (id: 'KRITIS', label: 'Kritis ($lowCount)', c: const Color(0xFFD97706)),
                  (id: 'DURIAN', label: 'Durian', c: const Color(0xFFEA580C)),
                  (id: 'OBRAL', label: 'Obral', c: const Color(0xFFDB2777)),
                  (id: 'BAHAN', label: 'Bahan', c: const Color(0xFF7C3AED)),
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

          // 4. Daftar Produk (Ketuk kartu -> Quick Action Sheet)
          if (shown.isEmpty)
            PosEmptyCard(
              icon: Icons.check_circle_outline_rounded,
              title: 'Tidak ada produk pada filter ini',
              subtitle: _filter == 'MINUS'
                  ? 'Semua saldo stok buah sudah aman tanpa minus!'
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
                    final isLow = !isMinus && p.minStock > 0 && p.stock <= p.minStock;
                    return NfPressScale(
                      scale: 0.985,
                      onTap: () => _openProductActions(p),
                      child: PosCard(
                        padding: const EdgeInsets.all(12),
                        radius: 18,
                        borderColor: isMinus
                            ? NfColors.danger.withValues(alpha: 0.42)
                            : (isLow ? const Color(0xFFD97706).withValues(alpha: 0.35) : null),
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
                                      if (p.isObral)
                                        const PosStatusBadge(
                                          label: 'OBRAL',
                                          color: Color(0xFFDB2777),
                                          compact: true,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}'
                                    '${vm.canSeeHpp ? ' • Modal ${formatRupiah(p.cost)}' : ''}',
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
                                      : formatQtyUnit(p.stock, p.unit),
                                  color: isMinus
                                      ? NfColors.danger
                                      : (isLow ? const Color(0xFFD97706) : const Color(0xFF15803D)),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Ketuk aksi ›',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: muted,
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

class _HubSquircleBtn extends StatelessWidget {
  const _HubSquircleBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      scale: 0.93,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              PosSquircleIcon(
                icon: icon,
                color: color,
                size: 48,
                iconSize: 23,
                radius: 16,
              ),
              if (badge != null && badge!.isNotEmpty)
                Positioned(
                  right: -5,
                  top: -5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                    decoration: BoxDecoration(
                      color: NfColors.danger,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        fontSize: 8.8,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.6,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ],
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
