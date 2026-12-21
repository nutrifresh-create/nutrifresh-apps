import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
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

/// Shell utama NutriFresh Staff & Kurir (Header Botanical + Dynamic Tab Mood + Floating Glass Elastic Dock).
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
    with WidgetsBindingObserver {
  String _activeKey = 'absensi';
  Timer? _updateTimer;
  bool _updateChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
              CourierOrderDetailPage.open(context, orderId: found.id, vm: widget.vm);
            }
          } else {
            setState(() => _activeKey = 'absensi');
          }
        },
      );
    });
    _updateTimer = Timer(const Duration(seconds: 3), _checkAutoUpdate);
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
    _updateTimer?.cancel();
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
        final mood = StaffTabMood.forKey(currentKey);
        final accent = isDark ? mood.accentDark : mood.accent;

        return PopScope(
          canPop: currentKey == 'absensi',
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && currentKey != 'absensi') {
              setState(() => _activeKey = 'absensi');
            }
          },
          child: Scaffold(
            body: AnimatedContainer(
              duration: NfMotion.d(const Duration(milliseconds: 520)),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.32, 1.0],
                  colors: isDark
                      ? [mood.darkTop, NfColors.surfaceDark, NfColors.surfaceDark]
                      : [mood.softBg, NfColors.surfaceLight, NfColors.surfaceLight],
                ),
              ),
              child: Stack(
                children: [
                  Column(
                    children: [
                      // Header Global Staff
                      SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 8, 12, 6),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: NfColors.hairlineLight),
                                ),
                                child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            vm.profile?.name ?? 'Staff',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: accent.withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(99),
                                          ),
                                          child: Text(
                                            vm.isOwner ? 'OWNER' : 'STAFF',
                                            style: TextStyle(
                                              fontSize: 9.2,
                                              fontWeight: FontWeight.w900,
                                              color: accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      '${vm.profile?.formattedRole ?? 'Karyawan'} • ${vm.myBranchName}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: vm.loadingData
                                    ? null
                                    : () {
                                        NfMotion.tap();
                                        vm.loadAllData(silent: false);
                                      },
                                icon: vm.loadingData
                                    ? NfFruitMorphLoader(
                                        size: 19,
                                        strokeWidth: 1.9,
                                        color: accent,
                                      )
                                    : const Icon(Icons.refresh_rounded, size: 21),
                                tooltip: 'Segarkan Data',
                              ),
                              IconButton(
                                onPressed: widget.onToggleTheme,
                                icon: Icon(
                                  isDark
                                      ? Icons.light_mode_rounded
                                      : Icons.dark_mode_rounded,
                                  size: 20,
                                ),
                                tooltip: 'Ganti Tema',
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (vm.isOfflineReadOnly)
                        Container(
                          width: double.infinity,
                          color: const Color(0xFFFEF3C7),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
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
                          duration: NfMotion.d(const Duration(milliseconds: 240)),
                          switchInCurve: NfMotion.glide,
                          switchOutCurve: NfMotion.exit,
                          child: KeyedSubtree(
                            key: ValueKey(currentKey),
                            child: _buildBody(currentKey, vm),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Floating Glass Bottom Dock dengan Sliding Capsule Elastis (DNA Customer Flutter!)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: MediaQuery.paddingOf(context).bottom + 10,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          height: 62,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: (isDark ? NfColors.cardDark : Colors.white)
                                .withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : NfColors.hairlineLight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: LayoutBuilder(
                            builder: (ctx, c) {
                              final itemW = c.maxWidth / tabs.length;
                              return Stack(
                                children: [
                                  AnimatedPositioned(
                                    duration: NfMotion.d(const Duration(milliseconds: 300)),
                                    curve: NfMotion.spring,
                                    left: safeIdx * itemW,
                                    top: 0,
                                    bottom: 0,
                                    width: itemW,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      for (final tab in tabs)
                                        Expanded(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () {
                                              if (_activeKey == tab.key) return;
                                              NfMotion.tap();
                                              setState(() => _activeKey = tab.key);
                                            },
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Icon(
                                                      tab.key == currentKey
                                                          ? tab.activeIcon
                                                          : tab.icon,
                                                      size: 21,
                                                      color: tab.key == currentKey
                                                          ? accent
                                                          : (isDark
                                                              ? NfColors.mutedDark
                                                              : NfColors.mutedLight),
                                                    ),
                                                    if (tab.badge > 0)
                                                      Positioned(
                                                        right: -8,
                                                        top: -4,
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 4.5,
                                                            vertical: 1,
                                                          ),
                                                          decoration: BoxDecoration(
                                                            color: NfColors.danger,
                                                            borderRadius: BorderRadius.circular(99),
                                                          ),
                                                          child: Text(
                                                            '${tab.badge}',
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
                                                const SizedBox(height: 2),
                                                Text(
                                                  tab.label,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 9.8,
                                                    fontWeight: tab.key == currentKey
                                                        ? FontWeight.w900
                                                        : FontWeight.w600,
                                                    color: tab.key == currentKey
                                                        ? accent
                                                        : (isDark
                                                            ? NfColors.mutedDark
                                                            : NfColors.mutedLight),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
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

  Widget _buildBody(String key, StaffViewModel vm) {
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
          onJumpToAntaran: () => setState(() => _activeKey = 'antaran'),
        );
    }
  }
}
