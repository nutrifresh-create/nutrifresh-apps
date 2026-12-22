import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../data/services/pos_storage_service.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/pos_receipt_modal.dart';
import '../../printer/views/pos_printer_sheet.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../shift/views/shift_modals.dart';
import 'pos_update_dialog.dart';
export 'pos_update_dialog.dart';

/// Tab 3 (Pantau Stok, Stok Minus & Kritis Live — CRUD & Smart Purchase penuh hadir di Gelombang 4).
class PosStokTabView extends StatefulWidget {
  const PosStokTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosStokTabView> createState() => _PosStokTabViewState();
}

class _PosStokTabViewState extends State<PosStokTabView> {
  String _filter = 'ALL'; // ALL | MINUS | KRITIS | DURIAN
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.stok.accent;

    final activeProds = vm.products.where((p) => p.active && !p.isHiddenInternal).toList();
    final minusCount = activeProds.where((p) => p.stock < 0).length;
    final lowCount = activeProds.where((p) => p.stock >= 0 && p.stock <= p.minStock && p.minStock > 0).length;

    final shown = activeProds.where((p) {
      if (_q.isNotEmpty && !p.name.toLowerCase().contains(_q.toLowerCase())) return false;
      switch (_filter) {
        case 'MINUS':
          return p.stock < 0;
        case 'KRITIS':
          return p.stock <= p.minStock && p.minStock > 0;
        case 'DURIAN':
          return p.isDurian;
        default:
          return true;
      }
    }).toList();

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
        children: [
          NfStaggeredEntrance(
            index: 0,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: PosKpiTile(
                      label: 'Produk',
                      value: '${activeProds.length}',
                      icon: Icons.inventory_2_rounded,
                      color: accent,
                      subtitle: 'Aktif dijual',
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
                      color: const Color(0xFFDC2626),
                      subtitle: 'Belum Kulak',
                      compact: true,
                      onTap: () => setState(() => _filter = 'MINUS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosKpiTile(
                      label: 'Kritis',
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
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: const InputDecoration(
              hintText: 'Cari stok produk...',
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
                  (id: 'MINUS', label: 'Minus ($minusCount)', c: const Color(0xFFDC2626)),
                  (id: 'KRITIS', label: 'Kritis ($lowCount)', c: const Color(0xFFD97706)),
                  (id: 'DURIAN', label: 'Durian', c: const Color(0xFFEA580C)),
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
          if (shown.isEmpty)
            PosEmptyCard(
              icon: Icons.check_circle_outline_rounded,
              title: 'Tidak ada item pada filter ini',
              subtitle: 'Menu CRUD Produk, Smart Purchase 3 Pola, Timbang Ulang & Mutasi Cabang hadir di Gelombang 4.',
              color: accent,
            )
          else
            for (var i = 0; i < shown.length && i < 60; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Builder(builder: (_) {
                  final p = shown[i];
                  final isMinus = p.stock < 0;
                  return PosCard(
                    padding: const EdgeInsets.all(12),
                    radius: 18,
                    borderColor: isMinus ? const Color(0xFFDC2626).withValues(alpha: 0.40) : null,
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: p.imgUrl.isNotEmpty
                                ? Image.network(
                                    p.imgUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => PosSquircleIcon(
                                      icon: p.isDurian
                                          ? Icons.workspace_premium_rounded
                                          : Icons.eco_rounded,
                                      color: isMinus ? const Color(0xFFDC2626) : accent,
                                      size: 44,
                                      iconSize: 20,
                                    ),
                                  )
                                : PosSquircleIcon(
                                    icon: p.isDurian
                                        ? Icons.workspace_premium_rounded
                                        : Icons.eco_rounded,
                                    color: isMinus ? const Color(0xFFDC2626) : accent,
                                    size: 44,
                                    iconSize: 20,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                              ),
                              Text(
                                '${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}${vm.canSeeHpp ? ' • Modal: ${formatRupiah(p.cost)}' : ''}',
                                style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                        PosStatusBadge(
                          label: isMinus
                              ? 'MINUS ${formatQtyUnit(p.stock, p.unit)}'
                              : formatQtyUnit(p.stock, p.unit),
                          color: isMinus ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                        ),
                      ],
                    ),
                  );
                }),
              ),
        ],
      ),
    );
  }
}

/// Tab 4: Ringkasan Penjualan Hari Ini, Rekap Khusus Durian & Riwayat Nota + Reprint Thermal/WA.
/// (Aturan RBAC Ketat: Laba/Modal HANYA muncul untuk Strict Owner!)
class PosLaporanTabView extends StatefulWidget {
  const PosLaporanTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosLaporanTabView> createState() => _PosLaporanTabViewState();
}

class _PosLaporanTabViewState extends State<PosLaporanTabView> {
  String _filter = 'ALL'; // ALL | DURIAN | QRIS | PIUTANG

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.laporan.accent;

    final now = nowWib();
    final todayStart = DateTime.utc(now.year, now.month, now.day)
        .subtract(const Duration(hours: 7));
    final todayTxs = vm.transactions
        .where((t) => !t.isCancelled && !t.date.isBefore(todayStart))
        .toList();

    final omsetToday = todayTxs.fold<int>(0, (s, t) => s + t.total);
    final profitToday = todayTxs.fold<int>(0, (s, t) => s + t.grossProfit);
    final qrisToday = todayTxs.fold<int>(0, (s, t) => s + t.effectiveQris);
    final cashToday = todayTxs.fold<int>(0, (s, t) => s + t.effectiveCashInShift);
    final durToday = vm.todayDurianRecap;

    final shownTxs = vm.transactions.where((t) {
      if (_filter == 'DURIAN') return t.hasDurian;
      if (_filter == 'QRIS') return t.paymentMethod == 'QRIS' || t.paymentMethod == 'Split';
      if (_filter == 'PIUTANG') return t.paymentMethod == 'Piutang';
      return true;
    }).take(40).toList();

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
        children: [
          NfStaggeredEntrance(
            index: 0,
            child: Row(
              children: [
                Expanded(
                  child: PosKpiTile(
                    label: 'Omset Hari Ini',
                    value: formatRupiah(omsetToday),
                    priceAmount: omsetToday,
                    icon: Icons.trending_up_rounded,
                    color: accent,
                    subtitle: '${todayTxs.length} nota lunas',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: vm.canSeeHpp
                      ? PosKpiTile(
                          label: 'Laba Kotor (Owner)',
                          value: formatRupiah(profitToday),
                          priceAmount: profitToday,
                          icon: Icons.account_balance_wallet_rounded,
                          color: const Color(0xFF0F766E),
                          subtitle: 'Khusus Owner',
                        )
                      : PosKpiTile(
                          label: 'Tunai / QRIS',
                          value: formatShortRupiah(cashToday + qrisToday),
                          icon: Icons.payments_rounded,
                          color: const Color(0xFF0284C7),
                          subtitle:
                              'Tunai ${formatShortRupiah(cashToday)} • QRIS ${formatShortRupiah(qrisToday)}',
                        ),
                ),
              ],
            ),
          ),

          if (durToday.txCount > 0) ...[
            const SizedBox(height: 12),
            NfStaggeredEntrance(
              index: 1,
              child: PosCard(
                tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
                borderColor: const Color(0xFFD97706).withValues(alpha: 0.30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const PosSquircleIcon(
                          icon: Icons.workspace_premium_rounded,
                          color: Color(0xFFD97706),
                          size: 36,
                          iconSize: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Rekap Khusus Nutri Durian (Hari Ini)',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                              ),
                              Text(
                                '${durToday.txCount} nota (${durToday.mixedTxCount} campur buah lain, terpisah murni)',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        ),
                        NfRollingPrice(
                          amount: durToday.totalNet,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tunai: ${formatShortRupiah(durToday.cash)} • QRIS: ${formatShortRupiah(durToday.qris)} • TF: ${formatShortRupiah(durToday.transfer)}${vm.canSeeHpp ? ' • Est. Laba: ${formatShortRupiah(durToday.totalProfit)}' : ''}',
                      style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),
          PosSectionHeader(
            title: 'Riwayat Transaksi & Cetak Ulang Struk',
            badge: '${shownTxs.length}',
            color: accent,
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in [
                  (id: 'ALL', label: 'Semua', c: accent),
                  (id: 'DURIAN', label: 'Khusus Durian', c: const Color(0xFFD97706)),
                  (id: 'QRIS', label: 'QRIS / Split', c: const Color(0xFF0F766E)),
                  (id: 'PIUTANG', label: 'Piutang', c: const Color(0xFFDC2626)),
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
          const SizedBox(height: 10),
          if (shownTxs.isEmpty)
            PosEmptyCard(
              icon: Icons.receipt_long_rounded,
              title: 'Belum ada transaksi di filter ini',
              subtitle: 'Selesaikan penjualan di tab Kasir untuk melihat nota & cetak ulang struk.',
              color: accent,
            )
          else
            for (var i = 0; i < shownTxs.length; i++)
              NfStaggeredEntrance(
                index: i.clamp(0, 8),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Builder(builder: (_) {
                    final tx = shownTxs[i];
                    return NfPressScale(
                      scale: 0.98,
                      onTap: () => PosReceiptModal.show(
                        context,
                        vm: vm,
                        tx: tx,
                        isReprint: true,
                      ),
                      child: PosCard(
                        padding: const EdgeInsets.all(12),
                        radius: 18,
                        child: Row(
                          children: [
                            PosSquircleIcon(
                              icon: tx.hasDurian
                                  ? Icons.workspace_premium_rounded
                                  : Icons.receipt_rounded,
                              color: tx.isCancelled
                                  ? NfColors.danger
                                  : (tx.hasDurian ? const Color(0xFFD97706) : accent),
                              size: 38,
                              iconSize: 19,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          tx.customerName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.2,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      if (tx.hasDurian)
                                        const PosStatusBadge(
                                          label: 'DURIAN',
                                          color: Color(0xFFD97706),
                                          compact: true,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${tx.id} • ${formatClockWib(tx.date)} WIB • ${tx.paymentMethod}',
                                    style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  formatRupiah(tx.total),
                                  style: TextStyle(
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w900,
                                    decoration: tx.isCancelled ? TextDecoration.lineThrough : null,
                                    color: tx.isCancelled ? NfColors.danger : accent,
                                  ),
                                ),
                                Text(
                                  tx.isOfflinePending ? 'Antre Offline' : '${tx.items.length} item',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: tx.isOfflinePending ? const Color(0xFF4F46E5) : muted,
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

/// Tab 5: Kelola, Shift, Printer Thermal BT, Multi-Cabang, Perizinan HP & Update APK In-App.
class PosKelolaTabView extends StatefulWidget {
  const PosKelolaTabView({
    super.key,
    required this.vm,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final PosViewModel vm;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  @override
  State<PosKelolaTabView> createState() => _PosKelolaTabViewState();
}

class _PosKelolaTabViewState extends State<PosKelolaTabView> {
  final _storage = PosStorageService.instance;
  Map<Permission, PermissionStatus> _perms = {};
  bool _batteryOk = true;
  bool _checkingUpd = false;

  @override
  void initState() {
    super.initState();
    _loadPerms();
  }

  Future<void> _loadPerms() async {
    if (kIsWeb) return;
    try {
      final res = <Permission, PermissionStatus>{
        Permission.notification: await Permission.notification.status,
        Permission.camera: await Permission.camera.status,
      };
      final bat = await PosUpdateService.instance.isIgnoringBatteryOptimizations();
      if (mounted) {
        setState(() {
          _perms = res;
          _batteryOk = bat;
        });
      }
    } catch (_) {}
  }

  Future<void> _checkUpdate() async {
    setState(() => _checkingUpd = true);
    final info = await PosUpdateService.instance.checkForUpdate(respectSnooze: false);
    if (!mounted) return;
    setState(() => _checkingUpd = false);
    if (info != null && info.hasUpdate) {
      await PosUpdateDialog.show(context, info: info);
    } else {
      await PosUpdateDialog.showUpToDate(
        context,
        localVersionName: info?.localVersionName ?? PosConfig.appVersion,
        localVersionCode: info?.localVersionCode ?? PosConfig.buildNumber,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final liveShift = vm.liveShiftComputed;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
      children: [
        // 1. Kartu Identitas Kasir / Owner Botanical Gradient
        NfStaggeredEntrance(
          index: 0,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0B3F3B), Color(0xFF0F766E), Color(0xFF15803D)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 25,
                            backgroundColor: Colors.white,
                            child: Text(
                              (vm.profile?.name.isNotEmpty == true ? vm.profile!.name[0] : 'P')
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF0F766E),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  vm.profile?.name ?? 'Kasir POS',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.20),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        vm.profile?.role ?? 'Staff',
                                        style: const TextStyle(
                                          color: Color(0xFFD1FAE5),
                                          fontSize: 10.8,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (vm.isStrictOwner)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF59E0B),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: const Text(
                                          'OWNER TERBUKA',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          NfPressScale(
                            onTap: () => PosShiftModals.showOwnerPinDialog(context, vm),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '🏪 ${vm.activeBranch.name}\n🔐 Akses Modal/HPP: ${vm.canSeeHpp ? 'Terbuka (Strict Owner)' : 'Disembunyikan Otomatis'}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.6,
                            height: 1.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: NfBotanicalLineArtPainter(phase: 0.4, opacity: 0.15),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),
        // 2. Kartu Shift Kasir & Laci Kas
        NfStaggeredEntrance(
          index: 1,
          child: PosCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Laci Kas & Shift Kasir',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                    ),
                    PosStatusBadge(
                      label: liveShift.isOpen ? 'SHIFT BUKA' : 'SHIFT TUTUP',
                      color: liveShift.isOpen ? const Color(0xFF15803D) : const Color(0xFFD97706),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (liveShift.isOpen) ...[
                  NfRollingPrice(
                    amount: liveShift.expectedCash,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                  Text(
                    'Modal ${formatShortRupiah(liveShift.initialCash)} • Tunai +${formatShortRupiah(liveShift.cashSales)} • Keluar -${formatShortRupiah(liveShift.cashExpenses)}',
                    style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PosGradientButton(
                          label: 'Kas Laci',
                          icon: Icons.swap_vert_rounded,
                          colors: const [Color(0xFF0284C7), Color(0xFF0EA5E9)],
                          height: 44,
                          onTap: () => PosShiftModals.showCashMovement(context, vm),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PosGradientButton(
                          label: 'Tutup Kasir',
                          icon: Icons.lock_clock_rounded,
                          colors: const [Color(0xFFDC2626), Color(0xFFEA580C)],
                          height: 44,
                          onTap: () => PosShiftModals.showCloseShift(context, vm),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    'Buka shift terlebih dahulu agar kasir dapat memproses transaksi.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 10),
                  PosGradientButton(
                    label: 'Buka Shift Kasir',
                    icon: Icons.play_arrow_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 46,
                    onTap: () => PosShiftModals.showOpenShift(context, vm),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),
        // 3. Pengaturan Perangkat, Printer & Cabang
        NfStaggeredEntrance(
          index: 2,
          child: PosCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const PosSquircleIcon(
                    icon: Icons.print_rounded,
                    color: Color(0xFF0F766E),
                  ),
                  title: const Text(
                    'Printer Thermal Bluetooth & Suara',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    vm.savedPrinter != null
                        ? (vm.printerConnected
                            ? 'Terhubung: ${vm.savedPrinter!.name} • ${vm.thermalWidth} • ${vm.autoPrint ? 'Auto-Print' : 'Manual'}'
                            : 'Tersimpan: ${vm.savedPrinter!.name} (Belum terhubung)')
                        : 'Belum ada printer • Ketuk untuk hubungkan',
                    style: TextStyle(fontSize: 11.2, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => PosPrinterSheet.show(context, vm),
                ),
                if (vm.isStrictOwner) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(
                      icon: Icons.travel_explore_rounded,
                      color: Color(0xFF059669),
                    ),
                    title: const Text(
                      'Pencarian Peta TomTom & GMaps (Owner)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      vm.settings.tomtomApiKey.isNotEmpty
                          ? 'TomTom Search Aktif (2.500 cari/hari gratis) • Ketuk untuk ubah'
                          : 'Belum diisi • Pasang TomTom API Key gratis (tanpa kartu)',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _openMapApiKeysSheet(context, vm),
                  ),
                ],
                if (vm.isStrictOwner && vm.settings.branches.length > 1) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(
                      icon: Icons.store_rounded,
                      color: Color(0xFFD97706),
                    ),
                    title: const Text(
                      'Ganti Cabang Aktif (Owner)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(vm.activeBranch.name, style: TextStyle(fontSize: 11.2, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _pickBranch(context, vm),
                  ),
                ],
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(
                    icon: Icons.dark_mode_rounded,
                    color: Color(0xFF4F46E5),
                  ),
                  title: const Text('Mode Gelap (Dark Obsidian)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(isDark ? 'Tema Dark aktif' : 'Tema Natural aktif', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: isDark,
                  onChanged: (_) => widget.onToggleTheme(),
                ),
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(
                    icon: Icons.motion_photos_off_rounded,
                    color: Color(0xFF0284C7),
                  ),
                  title: const Text('Kurangi Gerakan (Hemat Baterai)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('Mempersingkat transisi & animasi layar', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: NfMotion.reducedMotion,
                  onChanged: (v) async {
                    setState(() => NfMotion.reducedMotion = v);
                    await _storage.saveReducedMotion(v);
                  },
                ),
                if (!kIsWeb) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(
                      icon: Icons.cloud_download_rounded,
                      color: Color(0xFF15803D),
                    ),
                    title: const Text('Update Aplikasi POS (APK)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      _checkingUpd
                          ? 'Memeriksa rilis terbaru...'
                          : 'Versi v${PosConfig.appVersion} (build ${PosConfig.buildNumber})',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _checkUpdate,
                  ),
                ],
              ],
            ),
          ),
        ),

        if (!kIsWeb) ...[
          const SizedBox(height: 14),
          const PosSectionHeader(
            title: 'Perizinan Perangkat Kasir',
            color: Color(0xFF0284C7),
          ),
          const SizedBox(height: 8),
          PosCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _permRow(
                  icon: Icons.notifications_active_rounded,
                  title: 'Notifikasi Pesanan Masuk',
                  ok: _perms[Permission.notification]?.isGranted == true,
                  onTap: () async {
                    await Permission.notification.request();
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.camera_alt_rounded,
                  title: 'Kamera Scanner Barcode & Bukti Bayar',
                  ok: _perms[Permission.camera]?.isGranted == true,
                  onTap: () async {
                    await Permission.camera.request();
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Baterai Tanpa Batas (Anti-Delay)',
                  ok: _batteryOk,
                  onTap: () async {
                    await PosUpdateService.instance.requestIgnoreBatteryOptimizations();
                    await _loadPerms();
                  },
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () {
            NfMotion.tap();
            widget.onLogout();
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: NfColors.danger,
            side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.logout_rounded),
          label: Text(
            vm.storeTerminalMode ? 'Kunci Layar & Ganti Kasir (PIN)' : 'Keluar dari Akun POS',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'NutriFresh POS Native • v${PosConfig.appVersion} (Gelombang 1–3)',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }

  Widget _permRow({
    required IconData icon,
    required String title,
    required bool ok,
    required VoidCallback onTap,
  }) {
    final tone = ok ? const Color(0xFF15803D) : const Color(0xFFD97706);
    return ListTile(
      dense: true,
      leading: PosSquircleIcon(icon: icon, color: tone, size: 36, iconSize: 18, radius: 11),
      title: Text(title, style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800)),
      trailing: PosStatusBadge(label: ok ? 'Aktif' : 'Izinkan', color: tone, compact: true),
      onTap: onTap,
    );
  }

  Future<void> _openMapApiKeysSheet(BuildContext context, PosViewModel vm) async {
    final ttCtrl = TextEditingController(text: vm.settings.tomtomApiKey);
    final gmCtrl = TextEditingController(text: vm.settings.googleMapsApiKey);
    var showTt = false;
    var showGm = false;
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
            padding: EdgeInsets.fromLTRB(18, 16, 18, bottomInset + bottomPad + 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Pengaturan Pencarian Peta (Owner)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: isDark ? 0.20 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF059669).withValues(alpha: 0.30),
                    ),
                  ),
                  child: Text(
                    'TomTom Search API 100% gratis 2.500 pencarian/hari tanpa kartu kredit & tanpa deposit! Daftar di developer.tomtom.com → salin API Key lalu tempel di bawah agar pencarian kantor, bank & ruko di aplikasi Customer jauh lebih akurat.',
                    style: TextStyle(fontSize: 11.4, height: 1.42, color: muted),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ttCtrl,
                  obscureText: !showTt,
                  decoration: InputDecoration(
                    labelText: 'TomTom Search API Key (Gratis Rp 0)',
                    hintText: 'Tempel API Key dari developer.tomtom.com',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(showTt ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setS(() => showTt = !showTt),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: gmCtrl,
                  obscureText: !showGm,
                  decoration: InputDecoration(
                    labelText: 'Google Maps API Key (Opsional)',
                    hintText: 'Kosongkan untuk pakai OpenFreeMap Vektor Rp 0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(showGm ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setS(() => showGm = !showGm),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                PosGradientButton(
                  label: saving ? 'Menyimpan...' : 'Simpan & Sinkronkan ke Katalog',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 46,
                  onTap: saving
                      ? null
                      : () async {
                          setS(() => saving = true);
                          try {
                            await vm.saveMapApiKeys(
                              tomtomApiKey: ttCtrl.text,
                              googleMapsApiKey: gmCtrl.text,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (context.mounted) {
                              PosToast.show(
                                context,
                                ttCtrl.text.trim().isNotEmpty
                                    ? 'TomTom Search API Key tersimpan & langsung aktif di aplikasi Customer!'
                                    : 'Pengaturan API Key Peta berhasil disimpan.',
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setS(() => saving = false);
                              PosToast.show(context, 'Gagal simpan: $e', isError: true);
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
    ttCtrl.dispose();
    gmCtrl.dispose();
  }

  Future<void> _pickBranch(BuildContext context, PosViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pilih Cabang Aktif POS', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final b in vm.settings.branches)
              ListTile(
                leading: PosSquircleIcon(
                  icon: Icons.storefront_rounded,
                  color: b.id == vm.activeBranchId ? const Color(0xFF15803D) : const Color(0xFF0284C7),
                ),
                title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                trailing: b.id == vm.activeBranchId
                    ? const PosStatusBadge(label: 'Aktif', color: Color(0xFF15803D), compact: true)
                    : null,
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await vm.switchActiveBranch(b.id);
                  if (context.mounted) PosToast.show(context, 'Cabang beralih ke ${b.name}.');
                },
              ),
          ],
        ),
      ),
    );
  }
}

