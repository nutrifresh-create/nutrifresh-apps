import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_update_service.dart';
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
  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  Timer? _ambientTimer;
  late final AnimationController _artCtrl;
  DateTime? _lastBackAt;

  @override
  void initState() {
    super.initState();
    _artCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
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
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!mounted) return;
    final info = await PosUpdateService.instance.checkForUpdate(respectSnooze: true);
    if (mounted && info != null && info.hasUpdate) {
      await PosUpdateDialog.show(context, info: info);
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ambientTimer?.cancel();
    _artCtrl.dispose();
    super.dispose();
  }

  PosTabMood get _currentMood {
    switch (_tabIndex) {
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
          final mood = _currentMood;
          final bgCanvas = isDark ? mood.softDark : mood.softLight;
          final dockItems = [
            const NfDockItem(
              icon: Icons.point_of_sale_outlined,
              activeIcon: Icons.point_of_sale_rounded,
              label: 'Kasir',
            ),
            NfDockItem(
              icon: Icons.shopping_bag_outlined,
              activeIcon: Icons.shopping_bag_rounded,
              label: 'Pesanan',
              badgeCount: vm.activeOnlineOrdersCount,
            ),
            const NfDockItem(
              icon: Icons.inventory_2_outlined,
              activeIcon: Icons.inventory_2_rounded,
              label: 'Stok',
            ),
            const NfDockItem(
              icon: Icons.bar_chart_outlined,
              activeIcon: Icons.bar_chart_rounded,
              label: 'Laporan',
            ),
            const NfDockItem(
              icon: Icons.tune_outlined,
              activeIcon: Icons.tune_rounded,
              label: 'Kelola',
            ),
          ];

          return LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = constraints.maxWidth >= 900;
              return Scaffold(
                backgroundColor: bgCanvas,
                body: AnimatedContainer(
                  duration: NfMotion.d(const Duration(milliseconds: 650)),
                  curve: Curves.easeInOutCubic,
                  color: bgCanvas,
                  child: Column(
                    children: [
                      _buildLivingHeroHeader(context, vm, mood, isTablet: isTablet),
                      Expanded(
                        child: Row(
                          children: [
                            if (isTablet)
                              _buildTabletRail(context, dockItems, mood, isDark),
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
                                      key: ValueKey('pos_tab_$_tabIndex'),
                                      child: ColoredBox(
                                        color: bgCanvas,
                                        child: _buildActiveBody(vm, mood),
                                      ),
                                    ),
                                  ),
                                  if (!isTablet)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: NfGlassBottomDock(
                                        items: dockItems,
                                        currentIndex: _tabIndex,
                                        accentColor: mood.accent,
                                        onSelect: (idx) {
                                          if (idx != _tabIndex) {
                                            NfMotion.tap();
                                            setState(() => _tabIndex = idx);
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

  Widget _buildActiveBody(PosViewModel vm, PosTabMood mood) {
    switch (_tabIndex) {
      case 1:
        return PosPesananTabView(
          vm: vm,
          onGoToKasir: ({bool openPayment = false}) {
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
              padding: EdgeInsets.fromLTRB(14, topPad + 8, 14, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Baris 1: Pil Identitas Kaca Melayang + Tombol Cepat Printer, Owner PIN, Sync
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
                                '${vm.profile?.role ?? 'Kasir'} • ${vm.activeBranch.name}',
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
                  // Baris 2: Strip Status Kontekstual — Shift Laci Kas Live + Jam WIB Odometer
                  Row(
                    children: [
                      Expanded(
                        child: NfPressScale(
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
                              color: Colors.black.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: liveShift.isOpen
                                        ? const Color(0xFF4ADE80)
                                        : const Color(0xFFFBBF24),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    liveShift.isOpen
                                        ? 'Laci Kas: ${formatShortRupiah(liveShift.expectedCash)} • Ketuk Shift'
                                        : 'Shift Tutup • Ketuk Buka Kasir',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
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
                      ),
                    ],
                  ),
                ],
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
                      setState(() => _tabIndex = i);
                    },
                    child: AnimatedContainer(
                      duration: NfMotion.d(NfMotion.fast),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: i == _tabIndex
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
                                i == _tabIndex ? items[i].activeIcon : items[i].icon,
                                size: 22,
                                color: i == _tabIndex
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
                              fontWeight: i == _tabIndex ? FontWeight.w900 : FontWeight.w600,
                              color: i == _tabIndex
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
}
