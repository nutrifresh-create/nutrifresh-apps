import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_permission_helper.dart';
import '../../../../core/services/pos_update_service.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../data/services/pos_native_bridges.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/kasir_tab_view.dart';
import '../../kasir/views/pos_payment_modal.dart';
import '../../kelola/views/pos_kelola_tab_view.dart';
import '../../laporan/views/pos_laporan_tab_view.dart';
import '../../pesanan/views/pos_pesanan_tab_view.dart';
import '../../printer/views/pos_printer_sheet.dart';
import '../../shift/views/shift_modals.dart';
import '../../stok/views/pos_stock_ops_sheets.dart';
import '../../stok/views/pos_stok_tab_view.dart';
import '../../tabs/views/pos_update_dialog.dart';
import '../view_models/pos_view_model.dart';

/// Shell Utama Adaptif NutriFresh POS Flutter Native:
/// - Living Botanical Hero Header penuh warna (ganti palet otomatis tiap 10 detik di Kasir!)
/// - Tablet Landscape (`width >= 900`): Botanical Glass Navigation Rail kiri + 2-kolom Kasir
/// - HP Portrait (`width < 900`): 5-Tab GPU `NfGlassBottomDock` mengambang
/// - Jam WIB rolling odometer, pil Laci Kas Shift, ikon Printer BT, & kunci Strict Owner PIN!
class PosShellView extends StatefulWidget {
  const PosShellView({
    super.key,
    required this.vm,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final PosViewModel vm;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  @override
  State<PosShellView> createState() => _PosShellViewState();
}

class _PosShellViewState extends State<PosShellView>
    with SingleTickerProviderStateMixin {
  int _tabIndex = 0;
  int _ambientIdx = 0;
  Timer? _ambientTimer;
  late final AnimationController _artCtrl;
  DateTime? _lastBackAt;

  @override
  void initState() {
    super.initState();
    _artCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (!NfMotion.reducedMotion) {
      _artCtrl.repeat();
    }
    _ambientTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _tabIndex == 0 && !NfMotion.reducedMotion) {
        setState(() {
          _ambientIdx = (_ambientIdx + 1) % PosTabMood.kasirAmbient.length;
        });
      }
    });

    PosNotifBridge.listenTaps((payload) {
      if (!mounted) return;
      setState(() => _tabIndex = 1); // Loncat ke tab Pesanan
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkStartupNotifAndUpdate();
    });
  }

  Future<void> _checkStartupNotifAndUpdate() async {
    final initTap = await PosNotifBridge.consumeInitialTap();
    if (mounted && initTap != null && initTap.isNotEmpty) {
      setState(() => _tabIndex = 1);
    }
    if (kIsWeb) return;
    await Future<void>.delayed(const Duration(milliseconds: 2400));
    if (!mounted) return;
    await PosPermissionHelper.maybePromptNotification(context);
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (!mounted) return;
    final info = await PosUpdateService.instance.checkForUpdate(respectSnooze: true);
    if (mounted && info != null && info.hasUpdate) {
      await PosUpdateDialog.show(context, info: info);
    }
  }

  @override
  void dispose() {
    _ambientTimer?.cancel();
    _artCtrl.dispose();
    super.dispose();
  }

  PosTabMood _moodForTab(int idx) {
    switch (idx) {
      case 1:
        return PosTabMood.pesanan;
      case 2:
        return PosTabMood.stok;
      case 3:
        return PosTabMood.laporan;
      case 4:
        return PosTabMood.kelola;
      default:
        return PosTabMood.kasirAmbient[_ambientIdx];
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tabIndex != 0) {
          setState(() => _tabIndex = 0);
          return;
        }
        final now = DateTime.now();
        if (_lastBackAt == null || now.difference(_lastBackAt!).inSeconds > 2) {
          _lastBackAt = now;
          PosToast.show(context, 'Tekan sekali lagi untuk keluar dari POS.');
        } else {
          SystemNavigator.pop();
        }
      },
      child: AnimatedBuilder(
        animation: vm,
        builder: (context, _) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = constraints.maxWidth >= 860;
              final isDesktopOs = defaultTargetPlatform == TargetPlatform.windows ||
                  defaultTargetPlatform == TargetPlatform.macOS ||
                  defaultTargetPlatform == TargetPlatform.linux;
              // Mode Operasional HP: hanya di HP Android/iOS (bukan Desktop PC/Mac/Web Desktop) & role tanpa `kasir_on_phone`
              final isMobileKasirLocked = !isDesktopOs && !isTablet && !vm.canUseKasirOnPhone;

              final allDockMeta = <({int tabIdx, String key, NfDockItem item})>[
                (
                  tabIdx: 0,
                  key: 'kasir',
                  item: const NfDockItem(
                    icon: Icons.point_of_sale_outlined,
                    activeIcon: Icons.point_of_sale_rounded,
                    label: 'Kasir',
                  ),
                ),
                (
                  tabIdx: 1,
                  key: 'pesanan',
                  item: NfDockItem(
                    icon: Icons.shopping_bag_outlined,
                    activeIcon: Icons.shopping_bag_rounded,
                    label: 'Pesanan',
                    badgeCount: vm.activeOnlineOrdersCount,
                  ),
                ),
                (
                  tabIdx: 2,
                  key: 'stok',
                  item: NfDockItem(
                    icon: Icons.inventory_2_outlined,
                    activeIcon: Icons.inventory_2_rounded,
                    label: 'Stok',
                    badgeCount: vm.isStrictOwner ? vm.pendingOwnerPurchasesCount : 0,
                  ),
                ),
                (
                  tabIdx: 3,
                  key: 'laporan',
                  item: const NfDockItem(
                    icon: Icons.bar_chart_outlined,
                    activeIcon: Icons.bar_chart_rounded,
                    label: 'Laporan',
                  ),
                ),
                (
                  tabIdx: 4,
                  key: 'pengaturan',
                  item: const NfDockItem(
                    icon: Icons.tune_outlined,
                    activeIcon: Icons.tune_rounded,
                    label: 'Kelola',
                  ),
                ),
              ];

              final visibleDock = allDockMeta.where((e) {
                if (e.key == 'kasir' && isMobileKasirLocked) return false;
                return vm.canAccessTab(e.key);
              }).toList();
              final effDock = visibleDock.isNotEmpty
                  ? visibleDock
                  : [isMobileKasirLocked ? allDockMeta[2] : allDockMeta[0]];
              final effectiveTabIdx = effDock.any((e) => e.tabIdx == _tabIndex)
                  ? _tabIndex
                  : effDock.first.tabIdx;
              final activeDockPos = effDock
                  .indexWhere((e) => e.tabIdx == effectiveTabIdx)
                  .clamp(0, effDock.length - 1);
              final dockItems = effDock.map((e) => e.item).toList();
              final effectiveMood = _moodForTab(effectiveTabIdx);
              final bgCanvas = isDark ? effectiveMood.softDark : effectiveMood.softLight;
              final canOpenKasirHere = effDock.any((e) => e.tabIdx == 0);

              // Ambil viewInsets DI ATAS Scaffold (karena Scaffold mengonsumsi inset saat keyboard naik)
              final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
              return Scaffold(
                backgroundColor: bgCanvas,
                body: AnimatedContainer(
                  duration: NfMotion.d(const Duration(milliseconds: 650)),
                  curve: Curves.easeInOutCubic,
                  color: bgCanvas,
                  child: Column(
                    children: [
                      _buildLivingHeroHeader(
                        context,
                        vm,
                        effectiveMood,
                        isTablet: isTablet,
                        isMobileKasirLocked: isMobileKasirLocked,
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            if (isTablet)
                              _buildTabletRail(
                                context,
                                dockItems,
                                activeDockPos,
                                (pos) => setState(() => _tabIndex = effDock[pos].tabIdx),
                                effectiveMood,
                                isDark,
                              ),
                            Expanded(
                              child: Stack(
                                children: [
                                  AnimatedSwitcher(
                                    duration: NfMotion.d(const Duration(milliseconds: 280)),
                                    switchInCurve: NfMotion.glide,
                                    switchOutCurve: Curves.easeIn,
                                    transitionBuilder: (child, anim) {
                                      final slide = Tween<Offset>(
                                        begin: const Offset(0, 0.025),
                                        end: Offset.zero,
                                      ).animate(anim);
                                      return FadeTransition(
                                        opacity: anim,
                                        child: SlideTransition(position: slide, child: child),
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey('pos_tab_$effectiveTabIdx'),
                                      child: ColoredBox(
                                        color: bgCanvas,
                                        child: _buildActiveBody(
                                          vm,
                                          effectiveMood,
                                          effectiveTabIdx,
                                          canOpenKasirHere: canOpenKasirHere,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!isTablet && !keyboardOpen)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: NfGlassBottomDock(
                                        items: dockItems,
                                        currentIndex: activeDockPos,
                                        accentColor: effectiveMood.accent,
                                        onSelect: (pos) {
                                          final nextIdx = effDock[pos].tabIdx;
                                          if (nextIdx != _tabIndex) {
                                            NfMotion.tap();
                                            setState(() => _tabIndex = nextIdx);
                                          }
                                        },
                                      ),
                                    ),
                                ],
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
          );
        },
      ),
    );
  }

  Widget _buildActiveBody(
    PosViewModel vm,
    PosTabMood mood,
    int tabIdx, {
    required bool canOpenKasirHere,
  }) {
    switch (tabIdx) {
      case 1:
        return PosPesananTabView(
          vm: vm,
          onGoToKasir: ({bool openPayment = false}) {
            if (!canOpenKasirHere) {
              PosToast.show(
                context,
                'Mode Operasional HP: Selesaikan pembayaran pesanan ini di PC/Tablet Kasir.',
                isWarning: true,
              );
              return;
            }
            setState(() => _tabIndex = 0);
            if (openPayment) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) PosPaymentModal.show(context, vm);
              });
            }
          },
        );
      case 2:
        return PosStokTabView(vm: vm);
      case 3:
        return PosLaporanTabView(vm: vm);
      case 4:
        return PosKelolaTabView(
          vm: vm,
          onToggleTheme: widget.onToggleTheme,
          onLogout: widget.onLogout,
        );
      default:
        return KasirTabView(vm: vm, accentColor: mood.accent);
    }
  }

  /// Header Living Botanical Hero Penuh Warna (selaras Customer & Staff v2.1.0!).
  Widget _buildLivingHeroHeader(
    BuildContext context,
    PosViewModel vm,
    PosTabMood mood, {
    required bool isTablet,
    bool isMobileKasirLocked = false,
  }) {
    final topPad = MediaQuery.paddingOf(context).top;
    final liveShift = vm.liveShiftComputed;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedContainer(
      duration: NfMotion.d(const Duration(milliseconds: 900)),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  Color.lerp(mood.heroStart, Colors.black, 0.25)!,
                  Color.lerp(mood.heroEnd, Colors.black, 0.20)!,
                ]
              : [mood.heroStart, mood.heroEnd],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: mood.accent.withValues(alpha: isDark ? 0.28 : 0.22),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _artCtrl,
                  builder: (_, __) => CustomPaint(
                    painter: NfBotanicalLineArtPainter(
                      phase: NfMotion.reducedMotion ? 0.2 : _artCtrl.value,
                      opacity: 0.14,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                topPad + (isTablet ? 6 : 8),
                14,
                isTablet ? 8 : 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isTablet)
                    // TABLET LANDSCAPE: 1 Baris Ramping Terpadu (Hemat Tinggi Layar Kasir!)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.18),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            padding: const EdgeInsets.all(3.5),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    vm.profile?.name ?? 'Kasir POS',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.4,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: vm.isStrictOwner
                                        ? const Color(0xFFF59E0B)
                                        : Colors.white.withValues(alpha: 0.24),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    vm.isStrictOwner ? 'OWNER' : 'POS',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: GestureDetector(
                                    onTap: vm.isStrictOwner && vm.settings.branches.length > 1
                                        ? () => _showQuickBranchSwitcher(context, vm)
                                        : null,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.storefront_rounded, color: Colors.white, size: 12),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              vm.activeBranch.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.8,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          if (vm.isStrictOwner && vm.settings.branches.length > 1)
                                            const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 14),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          NfPressScale(
                            onTap: () {
                              if (liveShift.isOpen) {
                                PosShiftModals.showCloseShift(context, vm);
                              } else {
                                PosShiftModals.showOpenShift(context, vm);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7.5,
                                    height: 7.5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: liveShift.isOpen
                                          ? const Color(0xFF4ADE80)
                                          : const Color(0xFFFBBF24),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    liveShift.isOpen
                                        ? 'Laci: ${formatShortRupiah(liveShift.expectedCash)}'
                                        : 'Shift Tutup • Buka',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (liveShift.isOpen) ...[
                            const SizedBox(width: 6),
                            NfPressScale(
                              scale: 0.95,
                              onTap: () => PosShiftModals.showCashMovement(context, vm),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7).withValues(alpha: 0.96),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.outbox_rounded, color: Color(0xFFB45309), size: 13.5),
                                    SizedBox(width: 4),
                                    Text(
                                      'Kas Keluar',
                                      style: TextStyle(
                                        color: Color(0xFF92400E),
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (vm.offlineQueue.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            NfPressScale(
                              onTap: () => _showOfflineQueueSheet(context, vm),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD97706).withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 13),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${vm.offlineQueue.length}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 6),
                          const _PosLiveWibClockPill(),
                          const SizedBox(width: 8),
                          _heroIconBtn(
                            icon: Icons.print_rounded,
                            dotColor: vm.printerConnected
                                ? const Color(0xFF4ADE80)
                                : (vm.savedPrinter != null ? const Color(0xFFFBBF24) : null),
                            tooltip: vm.printerConnected
                                ? 'Printer Terhubung (${vm.savedPrinter?.name ?? ''})'
                                : (vm.savedPrinter != null
                                    ? 'Printer Belum Terhubung (${vm.savedPrinter!.name})'
                                    : 'Printer Bluetooth'),
                            onTap: () => PosPrinterSheet.show(context, vm),
                          ),
                          const SizedBox(width: 5),
                          _heroIconBtn(
                            icon: vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_rounded,
                            dotColor: vm.isStrictOwner ? const Color(0xFFF59E0B) : null,
                            tooltip: vm.isStrictOwner ? 'Kunci Akses Owner' : 'Buka PIN Owner',
                            onTap: () => PosShiftModals.showOwnerPinDialog(context, vm),
                          ),
                          const SizedBox(width: 5),
                          _heroIconBtn(
                            icon: Icons.refresh_rounded,
                            child: vm.loading
                                ? const NfFruitMorphLoader(
                                    size: 16,
                                    strokeWidth: 1.8,
                                    color: Colors.white,
                                  )
                                : null,
                            tooltip: 'Segarkan Data Cloud',
                            onTap: () => vm.refreshAllData(),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // HP PORTRAIT: Baris 1 Identitas + Aksi, Baris 2 Laci Kas + Kas Keluar + Jam WIB
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.18),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: GestureDetector(
                              onTap: vm.isStrictOwner && vm.settings.branches.length > 1
                                  ? () => _showQuickBranchSwitcher(context, vm)
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          vm.profile?.name ?? 'Kasir POS',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: vm.isStrictOwner
                                              ? const Color(0xFFF59E0B)
                                              : Colors.white.withValues(alpha: 0.24),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          vm.isStrictOwner ? 'OWNER' : 'POS',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    isMobileKasirLocked
                                        ? 'Mode HP • Pesanan & Stok (${vm.activeBranch.name})'
                                        : '${vm.profile?.role ?? 'Kasir'} • ${vm.activeBranch.name}${vm.isStrictOwner && vm.settings.branches.length > 1 ? ' ▾' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.86),
                                      fontSize: 10.6,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          _heroIconBtn(
                            icon: Icons.print_rounded,
                            dotColor: vm.printerConnected
                                ? const Color(0xFF4ADE80)
                                : (vm.savedPrinter != null ? const Color(0xFFFBBF24) : null),
                            tooltip: vm.printerConnected
                                ? 'Printer Terhubung (${vm.savedPrinter?.name ?? ''})'
                                : (vm.savedPrinter != null
                                    ? 'Printer Belum Terhubung (${vm.savedPrinter!.name})'
                                    : 'Printer Bluetooth'),
                            onTap: () => PosPrinterSheet.show(context, vm),
                          ),
                          const SizedBox(width: 6),
                          _heroIconBtn(
                            icon: vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_rounded,
                            dotColor: vm.isStrictOwner ? const Color(0xFFF59E0B) : null,
                            tooltip: vm.isStrictOwner ? 'Kunci Akses Owner' : 'Buka PIN Owner',
                            onTap: () => PosShiftModals.showOwnerPinDialog(context, vm),
                          ),
                          const SizedBox(width: 6),
                          _heroIconBtn(
                            icon: Icons.refresh_rounded,
                            child: vm.loading
                                ? const NfFruitMorphLoader(
                                    size: 16,
                                    strokeWidth: 1.8,
                                    color: Colors.white,
                                  )
                                : null,
                            tooltip: 'Segarkan Data Cloud',
                            onTap: () => vm.refreshAllData(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: isMobileKasirLocked
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.smartphone_rounded, color: Colors.white, size: 13.5),
                                      SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'Mode Operasional HP • Kasir aktif di PC/Tablet',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10.8,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : NfPressScale(
                                  onTap: () {
                                    if (liveShift.isOpen) {
                                      PosShiftModals.showCloseShift(context, vm);
                                    } else {
                                      PosShiftModals.showOpenShift(context, vm);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 7.5,
                                          height: 7.5,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: liveShift.isOpen
                                                ? const Color(0xFF4ADE80)
                                                : const Color(0xFFFBBF24),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            liveShift.isOpen
                                                ? 'Laci: ${formatShortRupiah(liveShift.expectedCash)}'
                                                : 'Shift Tutup • Buka',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                        if (liveShift.isOpen && !isMobileKasirLocked) ...[
                          const SizedBox(width: 6),
                          NfPressScale(
                            scale: 0.95,
                            onTap: () => PosShiftModals.showCashMovement(context, vm),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7).withValues(alpha: 0.95),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.outbox_rounded,
                                    color: Color(0xFFB45309),
                                    size: 13.5,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Kas Keluar',
                                    style: TextStyle(
                                      color: Color(0xFF92400E),
                                      fontSize: 10.8,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (vm.offlineQueue.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          NfPressScale(
                            onTap: () => _showOfflineQueueSheet(context, vm),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706).withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 13),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${vm.offlineQueue.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        const _PosLiveWibClockPill(),
                      ],
                    ),
                  ],
                  // Strip Pengingat Global Event CFD LIVE (agar tidak lupa tutup sesi CFD!)
                  if (vm.activeCfdCount > 0) ...[
                    const SizedBox(height: 6),
                    NfPressScale(
                      onTap: () => PosCfdEventSheet.show(context, vm: vm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E).withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.festival_rounded, color: Color(0xFFFDE047), size: 14),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${vm.activeCfdCount} Event CFD sedang berlangsung — ketuk untuk Input Pulang',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 14),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showQuickBranchSwitcher(BuildContext context, PosViewModel vm) {
    NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PosSectionHeader(
              title: 'Ganti Cabang Aktif (Owner)',
              subtitle: 'Stok, pesanan, dan laporan otomatis mengikuti cabang terpilih',
              color: Color(0xFF0F766E),
            ),
            const SizedBox(height: 12),
            for (final b in vm.settings.branches)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  tileColor: b.id == vm.activeBranchId
                      ? const Color(0xFF0F766E).withValues(alpha: 0.12)
                      : null,
                  leading: Icon(
                    Icons.storefront_rounded,
                    color: b.id == vm.activeBranchId
                        ? const Color(0xFF0F766E)
                        : Colors.grey,
                  ),
                  title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: b.address.isNotEmpty ? Text(b.address, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
                  trailing: b.id == vm.activeBranchId
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF0F766E))
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    if (b.id != vm.activeBranchId) {
                      await vm.switchActiveBranch(b.id);
                      if (context.mounted) {
                        PosToast.show(context, 'Pindah ke cabang ${b.name}!');
                      }
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _heroIconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? dotColor,
    Widget? child,
  }) {
    return Tooltip(
      message: tooltip,
      child: NfPressScale(
        onTap: () {
          NfMotion.tap();
          onTap();
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(
                child: child ?? Icon(icon, color: Colors.white, size: 18),
              ),
            ),
            if (dotColor != null)
              Positioned(
                right: -1,
                top: -1,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Navigation Rail Kaca Botanical khusus layar Tablet Landscape (`>= 900px`).
  Widget _buildTabletRail(
    BuildContext context,
    List<NfDockItem> items,
    int selectedPos,
    ValueChanged<int> onSelectPos,
    PosTabMood mood,
    bool isDark,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 14),
      child: NfGlassSurface(
        borderRadius: BorderRadius.circular(26),
        blur: 20,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: SizedBox(
          width: 74,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: NfPressScale(
                    onTap: () {
                      NfMotion.tap();
                      onSelectPos(i);
                    },
                    child: AnimatedContainer(
                      duration: NfMotion.d(NfMotion.fast),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: i == selectedPos
                            ? mood.accent.withValues(alpha: isDark ? 0.30 : 0.15)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                i == selectedPos ? items[i].activeIcon : items[i].icon,
                                size: 22,
                                color: i == selectedPos
                                    ? (isDark ? Color.lerp(mood.accent, Colors.white, 0.45)! : mood.accent)
                                    : (isDark ? Colors.white60 : Colors.black54),
                              ),
                              if (items[i].badgeCount > 0)
                                Positioned(
                                  right: -8,
                                  top: -5,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      items[i].badgeCount > 9 ? '9+' : '${items[i].badgeCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            items[i].label,
                            style: TextStyle(
                              fontSize: 10.2,
                              fontWeight: i == selectedPos ? FontWeight.w900 : FontWeight.w600,
                              color: i == selectedPos
                                  ? (isDark ? Color.lerp(mood.accent, Colors.white, 0.45)! : mood.accent)
                                  : (isDark ? Colors.white60 : Colors.black54),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showOfflineQueueSheet(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => _PosOfflineQueueSheet(vm: vm),
    );
  }
}

/// Widget jam WIB terisolasi agar timer 1 detik TIDAK me-rebuild seluruh Shell & Tab Kasir/Laporan.
class _PosLiveWibClockPill extends StatefulWidget {
  const _PosLiveWibClockPill();

  @override
  State<_PosLiveWibClockPill> createState() => _PosLiveWibClockPillState();
}

class _PosLiveWibClockPillState extends State<_PosLiveWibClockPill> {
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        '${formatClockWib(_now, withSeconds: true)} WIB',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.4,
          fontWeight: FontWeight.w900,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Sheet inspeksi & sinkronisasi Antrean Transaksi Offline agar kasir dapat melihat error
/// atau membuang entri rusak permanen yang menahan Tutup Shift.
class _PosOfflineQueueSheet extends StatefulWidget {
  const _PosOfflineQueueSheet({required this.vm});
  final PosViewModel vm;

  @override
  State<_PosOfflineQueueSheet> createState() => _PosOfflineQueueSheetState();
}

class _PosOfflineQueueSheetState extends State<_PosOfflineQueueSheet> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      final synced = await widget.vm.flushOfflineQueue();
      if (!mounted) return;
      PosToast.show(
        context,
        synced > 0
            ? '$synced transaksi offline berhasil tersinkron ke server!'
            : 'Belum ada transaksi yang berhasil tersinkron — cek koneksi internet.',
        isWarning: synced == 0,
      );
      if (widget.vm.offlineQueue.isEmpty && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.white60 : Colors.black54;

    return AnimatedBuilder(
      animation: widget.vm,
      builder: (context, _) {
        final queue = widget.vm.offlineQueue;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
              const SizedBox(height: 14),
              PosSectionHeader(
                title: 'Antrean Transaksi Offline',
                subtitle: 'Otomatis dikirim ulang ke server setiap 25 detik',
                badge: '${queue.length}',
                color: const Color(0xFFD97706),
              ),
              const SizedBox(height: 12),
              if (queue.isEmpty)
                const PosEmptyCard(
                  icon: Icons.cloud_done_rounded,
                  title: 'Semua Transaksi Sudah Tersinkron',
                  subtitle: 'Tidak ada antrean offline tersisa. Anda aman untuk Tutup Shift.',
                  color: Color(0xFF15803D),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: queue.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final q = queue[i];
                      final total = asInt(q.txPayload['total']);
                      final cust = asStr(q.txPayload['customerName'], 'Pelanggan Umum');
                      final method = asStr(q.txPayload['paymentMethod'], 'Tunai');
                      return PosCard(
                        padding: const EdgeInsets.all(12),
                        radius: 16,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${q.txId} • $cust',
                                    style: const TextStyle(
                                      fontSize: 12.6,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatRupiah(total),
                                  style: const TextStyle(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$method • ${formatDateTimeId(q.createdAt)} • Percobaan ke-${q.retryCount}',
                              style: TextStyle(
                                fontSize: 11,
                                color: muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (q.lastError.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                'Error terakhir: ${q.lastError}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.8,
                                  color: Color(0xFFDC2626),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                            if (widget.vm.canVoidReturn) ...[
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () async {
                                    await widget.vm.discardOfflineQueueEntry(q.txId);
                                    if (context.mounted) {
                                      PosToast.show(context, 'Entri ${q.txId} dihapus dari antrean offline.');
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                                  label: const Text(
                                    'Buang Entri Gagal',
                                    style: TextStyle(
                                      color: Color(0xFFDC2626),
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              if (queue.isNotEmpty) ...[
                const SizedBox(height: 14),
                PosGradientButton(
                  label: 'Sinkronkan ke Server Sekarang',
                  icon: Icons.cloud_upload_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  loading: _syncing,
                  onTap: _syncNow,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
