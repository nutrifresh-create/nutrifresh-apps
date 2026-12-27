import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/staff_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_permission_helper.dart';
import '../../../../core/services/staff_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../domain/models/staff_models.dart';
import '../../absensi/views/absensi_tab_view.dart';
import '../../ajuan/views/ajuan_tab_view.dart';
import '../../antaran/views/antaran_tab_view.dart';
import '../../antaran/views/courier_order_detail_page.dart';
import '../../gaji/views/gaji_tab_view.dart';
import '../../profil/views/profil_tab_view.dart';
import '../../tim/views/tim_tab_view.dart';
import '../view_models/staff_view_model.dart';

class _DockEntry {
  const _DockEntry({
    required this.key,
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badge = 0,
  });

  final String key;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badge;
}

/// Shell utama NutriFresh Staff & Kurir v2.1:
/// - **Living Botanical Hero Header** berwarna penuh (identik DNA Customer Flutter!)
///   dengan perubahan warna alami lembut tiap 10 detik di Beranda + ilustrasi garis botani.
/// - **Floating White/Glass Identity Bar** & **Live Status Strip** kontekstual tiap tab.
/// - **NfGlassBottomDock** kaca GPU nyata (`BackdropFilter`) dengan kapsul geser elastis.
class StaffShellView extends StatefulWidget {
  const StaffShellView({
    super.key,
    required this.vm,
    required this.onLogout,
    required this.onToggleTheme,
  });

  final StaffViewModel vm;
  final VoidCallback onLogout;
  final VoidCallback onToggleTheme;

  @override
  State<StaffShellView> createState() => _StaffShellViewState();
}

class _StaffShellViewState extends State<StaffShellView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String _activeKey = 'absensi';
  int _ambientIdx = 0;
  Timer? _ambientTimer;
  Timer? _clockTimer;
  Timer? _updateTimer;
  Timer? _notifPromptTimer;
  bool _updateChecked = false;
  DateTime _now = DateTime.now();
  late final AnimationController _artCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _artCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (!NfMotion.reducedMotion) _artCtrl.repeat();

    // Perubahan warna lembut tiap 10 detik di Beranda Absensi (identik Customer!)
    _ambientTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || NfMotion.reducedMotion) return;
      if (_activeKey == 'absensi') {
        setState(() {
          _ambientIdx = (_ambientIdx + 1) % StaffTabMood.absensiAmbient.length;
        });
      }
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _activeKey == 'absensi') {
        setState(() => _now = DateTime.now());
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.vm.bindPushNotifications(
        onForeground: (push) {
          if (!mounted) return;
          NfToast.show(
            context,
            push.body.isNotEmpty ? '${push.title}: ${push.body}' : push.title,
          );
        },
        onTap: (push) {
          if (!mounted) return;
          final ref = push.refId.toUpperCase();
          if (ref.startsWith('ORD-') || ref.startsWith('PO-')) {
            setState(() => _activeKey = 'antaran');
            final found = widget.vm.findOrderById(push.refId);
            if (found != null) {
              CourierOrderDetailPage.open(
                context,
                orderId: found.id,
                vm: widget.vm,
              );
            }
          } else {
            setState(() => _activeKey = 'absensi');
          }
        },
      );
    });
    _updateTimer = Timer(const Duration(seconds: 3), _checkAutoUpdate);
    _notifPromptTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) StaffPermissionHelper.maybePromptNotification(context);
    });
  }

  Future<void> _checkAutoUpdate() async {
    if (_updateChecked || !mounted) return;
    _updateChecked = true;
    try {
      final info = await StaffUpdateService.instance.checkForUpdate();
      if (!mounted || !info.hasUpdate) return;
      final ok = await StaffUpdateService.instance.shouldAutoPrompt(info);
      if (mounted && ok) {
        await StaffUpdateDialog.show(context, info: info);
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      widget.vm.loadAllData(silent: true);
    }
  }

  @override
  void dispose() {
    _ambientTimer?.cancel();
    _clockTimer?.cancel();
    _updateTimer?.cancel();
    _notifPromptTimer?.cancel();
    _artCtrl.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<_DockEntry> _buildTabs(StaffViewModel vm) => [
        const _DockEntry(
          key: 'absensi',
          label: 'Absensi',
          icon: Icons.fingerprint_rounded,
          activeIcon: Icons.fingerprint_rounded,
        ),
        _DockEntry(
          key: 'antaran',
          label: 'Antaran',
          icon: Icons.two_wheeler_outlined,
          activeIcon: Icons.two_wheeler_rounded,
          badge: vm.activeDeliveryCount,
        ),
        const _DockEntry(
          key: 'ajuan',
          label: 'Ajuan',
          icon: Icons.edit_calendar_outlined,
          activeIcon: Icons.edit_calendar_rounded,
        ),
        const _DockEntry(
          key: 'gaji',
          label: 'Gaji',
          icon: Icons.receipt_long_outlined,
          activeIcon: Icons.receipt_long_rounded,
        ),
        if (vm.isLeadOrOwner)
          _DockEntry(
            key: 'tim',
            label: 'Tim',
            icon: Icons.groups_outlined,
            activeIcon: Icons.groups_rounded,
            badge: vm.pendingTeamApprovalCount,
          ),
        const _DockEntry(
          key: 'profil',
          label: 'Profil',
          icon: Icons.person_outline_rounded,
          activeIcon: Icons.person_rounded,
        ),
      ];

  StaffTabMood _resolveMood(String key) {
    if (key == 'absensi') {
      return StaffTabMood.absensiAmbient[_ambientIdx];
    }
    return StaffTabMood.forKey(key);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.vm,
      builder: (context, _) {
        final vm = widget.vm;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final tabs = _buildTabs(vm);
        final activeIdx = tabs.indexWhere((t) => t.key == _activeKey);
        final safeIdx = activeIdx >= 0 ? activeIdx : 0;
        final currentKey = tabs[safeIdx].key;
        final mood = _resolveMood(currentKey);
        final accent = isDark ? mood.accentDark : mood.accent;

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: PopScope(
            canPop: currentKey == 'absensi',
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && currentKey != 'absensi') {
                NfMotion.tap();
                setState(() => _activeKey = 'absensi');
              }
            },
            child: Scaffold(
              backgroundColor: isDark ? NfColors.obsidian : NfColors.ivory,
              body: Stack(
                children: [
                  Column(
                    children: [
                      // 1. LIVING BOTANICAL COLORED HERO HEADER (DNA Customer Flutter + Grab!)
                      AnimatedContainer(
                        duration: NfMotion.d(const Duration(milliseconds: 950)),
                        curve: NfMotion.glide,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: isDark
                                ? [
                                    Color.lerp(mood.heroStart, Colors.black, 0.35)!,
                                    Color.lerp(mood.heroEnd, Colors.black, 0.42)!,
                                  ]
                                : [mood.heroStart, mood.heroEnd],
                          ),
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(26),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: mood.heroStart
                                  .withValues(alpha: isDark ? 0.40 : 0.22),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(26),
                          ),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: AnimatedBuilder(
                                  animation: _artCtrl,
                                  builder: (_, __) => CustomPaint(
                                    painter: NfBotanicalLineArtPainter(
                                      phase: _artCtrl.value,
                                      opacity: 0.14,
                                    ),
                                  ),
                                ),
                              ),
                              SafeArea(
                                bottom: false,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    8,
                                    14,
                                    14,
                                  ),
                                  child: Column(
                                    children: [
                                      // Floating Identity Pill (senada kartu "Halo, Sandi Rio" di Customer!)
                                      Container(
                                        padding: const EdgeInsets.fromLTRB(
                                          10,
                                          8,
                                          8,
                                          8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? NfColors.surfaceDark
                                                  .withValues(alpha: 0.92)
                                              : Colors.white
                                                  .withValues(alpha: 0.96),
                                          borderRadius:
                                              BorderRadius.circular(22),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.14),
                                              blurRadius: 16,
                                              offset: const Offset(0, 6),
                                            ),
                                          ],
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 38,
                                              height: 38,
                                              padding: const EdgeInsets.all(5),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                                border: Border.all(
                                                  color: NfColors.hairlineLight,
                                                ),
                                              ),
                                              child: Image.asset(
                                                'assets/images/logo.png',
                                                fit: BoxFit.contain,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          vm.profile?.name ??
                                                              'Staff',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 13.8,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color: isDark
                                                                ? Colors.white
                                                                : NfColors
                                                                    .inkLight,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 7,
                                                          vertical: 2,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: accent
                                                              .withValues(
                                                            alpha: 0.16,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(99),
                                                        ),
                                                        child: Text(
                                                          vm.isOwner
                                                              ? 'OWNER'
                                                              : 'STAFF',
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color: accent,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Builder(
                                                    builder: (_) {
                                                      final pName =
                                                          (vm.profile?.name ??
                                                                  '')
                                                              .trim();
                                                      final pRole = (vm.profile
                                                                  ?.formattedRole ??
                                                              'Karyawan')
                                                          .trim();
                                                      final sameRole = pName
                                                              .isNotEmpty &&
                                                          (pName.toLowerCase() ==
                                                                  pRole
                                                                      .toLowerCase() ||
                                                              pName
                                                                  .toLowerCase()
                                                                  .contains(pRole
                                                                      .toLowerCase()));
                                                      final subLine = sameRole
                                                          ? vm.myBranchName
                                                          : '$pRole • ${vm.myBranchName}';
                                                      return Text(
                                                        subLine,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: isDark
                                                              ? NfColors
                                                                  .mutedDark
                                                              : NfColors
                                                                  .mutedLight,
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                            NfPressScale(
                                              onTap: vm.loadingData
                                                  ? null
                                                  : () {
                                                      vm.loadAllData(
                                                        silent: false,
                                                      );
                                                    },
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: accent.withValues(
                                                    alpha: isDark ? 0.22 : 0.11,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                ),
                                                child: Center(
                                                  child: vm.loadingData
                                                      ? NfFruitMorphLoader(
                                                          size: 18,
                                                          strokeWidth: 1.8,
                                                          color: accent,
                                                        )
                                                      : Icon(
                                                          Icons.refresh_rounded,
                                                          size: 18,
                                                          color: accent,
                                                        ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            NfPressScale(
                                              onTap: widget.onToggleTheme,
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: (isDark
                                                          ? Colors.amber
                                                          : NfColors.forest)
                                                      .withValues(
                                                    alpha: isDark ? 0.20 : 0.10,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                ),
                                                child: Icon(
                                                  isDark
                                                      ? Icons.light_mode_rounded
                                                      : Icons.dark_mode_rounded,
                                                  size: 17,
                                                  color: isDark
                                                      ? Colors.amberAccent
                                                      : NfColors.forest,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      // Live Contextual Status Strip di dalam Hero Berwarna
                                      _buildHeroStatusStrip(currentKey, vm),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (vm.isOfflineReadOnly)
                        Container(
                          width: double.infinity,
                          color: const Color(0xFFFEF3C7),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: const Text(
                            '📡 Mode Offline (Baca-Saja) — Jadwal, Gaji & Dzikir tetap bisa dibuka.',
                            style: TextStyle(
                              color: Color(0xFF92400E),
                              fontSize: 11.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),

                      Expanded(
                        child: AnimatedSwitcher(
                          duration: NfMotion.d(const Duration(milliseconds: 280)),
                          switchInCurve: NfMotion.glide,
                          switchOutCurve: NfMotion.exit,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.025),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(currentKey),
                            child: _buildBody(currentKey, vm, mood),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Gradasi fade halus di belakang floating dock agar konten scroll tidak tampak terpotong di bawah nav
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        height: 108 + MediaQuery.paddingOf(context).bottom,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.42, 0.78, 1.0],
                            colors: [
                              (isDark ? NfColors.obsidian : NfColors.ivory)
                                  .withValues(alpha: 0.0),
                              (isDark ? NfColors.obsidian : NfColors.ivory)
                                  .withValues(alpha: 0.72),
                              (isDark ? NfColors.obsidian : NfColors.ivory)
                                  .withValues(alpha: 0.96),
                              isDark ? NfColors.obsidian : NfColors.ivory,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Floating Frosted Glass Dock (identik Customer Flutter!)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: NfGlassBottomDock(
                      accentColor: mood.accent,
                      currentIndex: safeIdx,
                      onSelect: (idx) {
                        final targetKey = tabs[idx].key;
                        if (_activeKey == targetKey) return;
                        NfMotion.tap();
                        setState(() => _activeKey = targetKey);
                      },
                      items: [
                        for (final t in tabs)
                          NfDockItem(
                            icon: t.icon,
                            activeIcon: t.activeIcon,
                            label: t.label,
                            badgeCount: t.badge,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroStatusStrip(String key, StaffViewModel vm) {
    Widget glassChip({
      required IconData icon,
      required String text,
      Widget? customText,
      Color? dotColor,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ] else ...[
              Icon(icon, size: 13.5, color: Colors.white),
              const SizedBox(width: 5),
            ],
            customText ??
                Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
          ],
        ),
      );
    }

    switch (key) {
      case 'antaran':
        return Row(
          children: [
            glassChip(
              icon: Icons.two_wheeler_rounded,
              text: '${vm.activeDeliveryCount} Antaran Aktif',
              dotColor: vm.activeDeliveryCount > 0
                  ? const Color(0xFF4ADE80)
                  : const Color(0xFFFDE047),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                vm.isLeadOrOwner
                    ? 'Pantauan penuh kurir & COD aktif'
                    : (vm.isCourierStandby || vm.isClockedInToday
                        ? 'Siaga notifikasi antaran menyala'
                        : 'Mode senyap (di luar shift)'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 11.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      case 'ajuan':
        return Row(
          children: [
            glassChip(
              icon: Icons.beach_access_rounded,
              text: 'Cuti ${vm.remainingLeaveDays} Hari',
            ),
            const SizedBox(width: 8),
            glassChip(
              icon: Icons.account_balance_wallet_rounded,
              text: 'Kasbon ${formatStaffRupiah(vm.myRemainingLoanTotal)}',
            ),
          ],
        );
      case 'gaji':
        return Row(
          children: [
            glassChip(
              icon: Icons.verified_rounded,
              text: 'Slip Gaji Resmi NutriFresh',
            ),
            const Spacer(),
            Text(
              'Siap Ekspor PNG',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 11.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
      case 'tim':
        return Row(
          children: [
            glassChip(
              icon: Icons.groups_rounded,
              text: '${vm.teamEmployees.length} Personel Aktif',
            ),
            const SizedBox(width: 8),
            glassChip(
              icon: Icons.pending_actions_rounded,
              text: '${vm.pendingTeamApprovalCount} Menunggu ACC',
              dotColor: vm.pendingTeamApprovalCount > 0
                  ? const Color(0xFFFDE047)
                  : const Color(0xFF4ADE80),
            ),
          ],
        );
      case 'profil':
        return Row(
          children: [
            glassChip(
              icon: Icons.verified_user_rounded,
              text: 'v${StaffConfig.appVersion} Native',
            ),
            const Spacer(),
            Text(
              'Android • iOS • Auto-Update',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.86),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      default:
        final att = vm.todayAttendance;
        final dz = vm.todayDzikir;
        final dzDone =
            (dz?.hasPagi == true ? 1 : 0) + (dz?.hasPetang == true ? 1 : 0);
        final statusLabel = att == null
            ? 'Dzikir $dzDone/2 • Siap Tugas'
            : (att.hasClockedOut
                ? 'Selesai • ${att.durationText}'
                : 'Aktif • ${att.shiftName}');
        final statusDot = att == null
            ? (dzDone == 2
                ? const Color(0xFF4ADE80)
                : const Color(0xFFFDE047))
            : const Color(0xFF4ADE80);
        return Row(
          children: [
            glassChip(
              icon: Icons.schedule_rounded,
              text: '',
              customText: Text(
                '${formatClockWib(_now, withSeconds: true)} WIB',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: glassChip(
                  icon: Icons.verified_rounded,
                  dotColor: statusDot,
                  text: statusLabel,
                ),
              ),
            ),
          ],
        );
    }
  }

  Widget _buildBody(String key, StaffViewModel vm, StaffTabMood mood) {
    switch (key) {
      case 'antaran':
        return AntaranTabView(vm: vm);
      case 'ajuan':
        return AjuanTabView(vm: vm);
      case 'gaji':
        return GajiTabView(vm: vm);
      case 'tim':
        return TimTabView(vm: vm);
      case 'profil':
        return ProfilTabView(
          vm: vm,
          onToggleTheme: widget.onToggleTheme,
          onLogout: widget.onLogout,
        );
      default:
        return AbsensiTabView(
          vm: vm,
          accentColor: mood.accent,
          onJumpToAntaran: () => setState(() => _activeKey = 'antaran'),
        );
    }
  }
}
