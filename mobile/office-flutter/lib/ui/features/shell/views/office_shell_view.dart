import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/office_permission_helper.dart';
import '../../../../core/services/office_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../beranda/views/office_beranda_tab_view.dart';
import '../../beranda/views/office_report_exporter.dart';
import '../../hr/views/office_hr_tab_view.dart';
import '../../keuangan/views/office_finance_modals.dart';
import '../../keuangan/views/office_keuangan_tab_view.dart';
import '../../payroll/views/office_payroll_tab_view.dart';
import '../../pengaturan/views/office_pengaturan_tab_view.dart';
import '../view_models/office_view_model.dart';
import 'office_update_dialog.dart';

class _OfficeMood {
  const _OfficeMood({
    required this.name,
    required this.accent,
    required this.heroStart,
    required this.heroEnd,
    required this.softLight,
    required this.softDark,
  });

  final String name;
  final Color accent;
  final Color heroStart;
  final Color heroEnd;
  final Color softLight;
  final Color softDark;
}

/// Shell Adaptif 5 Pilar NutriFresh Office:
/// - HP Portrait: Living Hero Header + Global Filter Bar + Floating Glass Bottom Dock
/// - Tablet / PC / MacBook (`>= 900px`): Navigation Rail Sidebar + Layout 2 Kolom
class OfficeShellView extends StatefulWidget {
  const OfficeShellView({
    super.key,
    required this.vm,
    required this.darkMode,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final OfficeViewModel vm;
  final bool darkMode;
  final VoidCallback onToggleTheme;
  final Future<void> Function() onLogout;

  @override
  State<OfficeShellView> createState() => _OfficeShellViewState();
}

class _OfficeShellViewState extends State<OfficeShellView> {
  static const List<_OfficeMood> _moods = [
    _OfficeMood(
      name: 'Beranda',
      accent: Color(0xFF0F766E),
      heroStart: Color(0xFF0F172A),
      heroEnd: Color(0xFF0F766E),
      softLight: Color(0xFFF3FAF7),
      softDark: Color(0xFF0B1412),
    ),
    _OfficeMood(
      name: 'Keuangan',
      accent: Color(0xFF1D4ED8),
      heroStart: Color(0xFF1E3A8A),
      heroEnd: Color(0xFF0284C7),
      softLight: Color(0xFFF2F7FD),
      softDark: Color(0xFF0B111C),
    ),
    _OfficeMood(
      name: 'HR & Tim',
      accent: Color(0xFFD97706),
      heroStart: Color(0xFF9A3412),
      heroEnd: Color(0xFFD97706),
      softLight: Color(0xFFFDF8F1),
      softDark: Color(0xFF16110B),
    ),
    _OfficeMood(
      name: 'Gaji',
      accent: Color(0xFF7C3AED),
      heroStart: Color(0xFF4C1D95),
      heroEnd: Color(0xFF7C3AED),
      softLight: Color(0xFFF7F4FE),
      softDark: Color(0xFF120D1B),
    ),
    _OfficeMood(
      name: 'Atur',
      accent: Color(0xFF0369A1),
      heroStart: Color(0xFF0F172A),
      heroEnd: Color(0xFF0369A1),
      softLight: Color(0xFFF3F6FA),
      softDark: Color(0xFF0C1118),
    ),
  ];

  int _tabIndex = 0;
  String _keuanganSubTab = 'cashbook';
  bool _exportingExcel = false;
  bool _backingUpGlobal = false;
  DateTime? _lastBackPress;
  final ValueNotifier<String?> _pengaturanMobilePane = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _pengaturanMobilePane.dispose();
    super.dispose();
  }

  Future<void> _handleGlobalBackupNow() async {
    if (_backingUpGlobal) return;
    setState(() => _backingUpGlobal = true);
    try {
      final res = await widget.vm.downloadFullBackupJson();
      if (mounted) {
        NfMotion.success();
        await showOfficeDownloadSuccessSheet(
          context,
          file: res.file,
          bytes: res.bytes,
          shareText: 'Backup Penuh Database NutriFresh (${todayStrWib()} • ${res.tableCount} tabel, ${res.totalRows} baris)',
          title: 'Backup JSON (${res.tableCount} tabel • ${res.totalRows} baris) Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _backingUpGlobal = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.vm.defaultPillarIndex;
    // Pre-permission notifikasi ramah (tunda 2,4 dtk) & cek update OTA (4 dtk)
    Timer(const Duration(milliseconds: 2400), () {
      if (mounted) OfficePermissionHelper.maybePromptNotification(context);
    });
    Timer(const Duration(seconds: 4), _checkOtaQuiet);
  }

  Future<void> _checkOtaQuiet() async {
    if (!mounted || !OfficeUpdateService.supportsInAppUpdate) return;
    final info = await OfficeUpdateService.instance.checkForUpdate(respectSnooze: true);
    if (mounted && info != null && info.hasUpdate) {
      await OfficeUpdateDialog.show(context, info: info);
    }
  }

  Future<void> _exportOfficeExcel() async {
    final vm = widget.vm;
    if (_exportingExcel) return;
    if (!vm.canExportExcel) {
      OfficeToast.show(context, 'Peran Anda tidak memiliki izin ekspor Excel.', isWarning: true);
      return;
    }
    setState(() => _exportingExcel = true);
    try {
      final fin = vm.monthlyFinancials;
      final includeFin = vm.canExportFinanceExcel;
      final includeHr = vm.canExportHrExcel;
      final includePay = vm.canExportExcel && vm.canAccessPayroll;
      final bytes = OfficeReportExporter.buildOfficeCompleteWorkbookBytes(
        ym: vm.activeMonth,
        branchLabel: vm.branchNameOf(vm.branchFilter),
        roleLabel: vm.effectiveRole,
        fin: fin,
        cashbook: vm.cashbookForActiveMonthExport,
        debts: vm.filteredDebts,
        assets: vm.filteredAssets,
        hrRequests: vm.hrRequests,
        payrollCalcs: vm.payrollRowsForActiveMonth,
        payroll: vm.payroll,
        employees: vm.employees,
        includeFinance: includeFin,
        includeHr: includeHr,
        includePayroll: includePay,
      );
      final fname = 'NutriFresh_Office_${vm.effectiveRole.toUpperCase()}_${vm.activeMonth}.xlsx';
      final saved = await OfficeReportExporter.downloadExcelBytes(bytes: bytes, fileName: fname);
      if (mounted) {
        NfMotion.success();
        await showOfficeDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: 'Laporan NutriFresh Office (${formatYearMonthId(vm.activeMonth)} • ${vm.branchNameOf(vm.branchFilter)})',
          title: 'Excel Office Multi-Sheet Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal ekspor Excel: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingExcel = false);
    }
  }

  void _openQuickFinance() {
    if (!widget.vm.canManageFinance) {
      OfficeToast.show(context, 'Khusus Owner & Bendahara.', isWarning: true);
      return;
    }
    OfficeQuickFinanceSheet.show(
      context,
      vm: widget.vm,
      initialMode: 'out',
      onJumpToDebt: () {
        setState(() {
          _tabIndex = 1;
          _keuanganSubTab = 'debts';
        });
        OfficeAddDebtSheet.show(context, vm: widget.vm);
      },
      onJumpToAsset: () {
        setState(() {
          _tabIndex = 1;
          _keuanganSubTab = 'assets';
        });
        OfficeAddAssetSheet.show(context, vm: widget.vm);
      },
    );
  }

  Future<void> _pickBranchSheet() async {
    final vm = widget.vm;
    final branches = vm.allBranches;
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const OfficeSectionHeader(
              title: 'Pilih Filter Cabang',
              subtitle: 'Menyaring Laba Rugi, Kas, Stok, Aset & Jadwal',
              color: Color(0xFF0F766E),
            ),
            const SizedBox(height: 12),
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              selected: vm.branchFilter == 'ALL',
              leading: const Icon(Icons.hub_rounded, color: Color(0xFF0F766E)),
              title: const Text('Semua Cabang (Gabungan)', style: TextStyle(fontWeight: FontWeight.w900)),
              trailing: vm.branchFilter == 'ALL' ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D)) : null,
              onTap: () {
                Navigator.of(ctx).pop();
                vm.setBranchFilter('ALL');
              },
            ),
            for (final b in branches)
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                selected: vm.branchFilter == b.id,
                leading: const Icon(Icons.storefront_rounded, color: Color(0xFF0284C7)),
                title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(b.id, style: const TextStyle(fontSize: 11)),
                trailing: vm.branchFilter == b.id ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D)) : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  vm.setBranchFilter(b.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickRolePreviewSheet() async {
    final vm = widget.vm;
    if (vm.profile?.isOwner != true) return;
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const OfficeSectionHeader(
              title: 'Simulasi Preview Peran (Owner)',
              subtitle: 'Lihat tampilan & izin menu persis seperti Bendahara atau HR',
              color: Color(0xFF7C3AED),
            ),
            const SizedBox(height: 12),
            for (final opt in const [
              (id: 'owner', label: 'Owner Penuh (Asli)', icon: Icons.verified_user_rounded),
              (id: 'bendahara', label: 'Preview: Bendahara', icon: Icons.account_balance_wallet_rounded),
              (id: 'hr', label: 'Preview: HR / SDM', icon: Icons.groups_rounded),
            ])
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: Icon(opt.icon, color: const Color(0xFF7C3AED)),
                title: Text(opt.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                trailing: vm.effectiveRole == opt.id ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D)) : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  vm.setOwnerRolePreview(opt.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickMonthYearSheet() async {
    final vm = widget.vm;
    final parts = vm.activeMonth.split('-');
    var selectedYear = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? nowWib().year) : nowWib().year;
    final currentMonth = parts.length >= 2 ? (int.tryParse(parts[1]) ?? nowWib().month) : nowWib().month;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'Pilih Periode Bulan & Tahun',
                subtitle: 'Lompat langsung ke periode laporan mana saja',
                color: Color(0xFF0F766E),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => setS(() => selectedYear--),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    '$selectedYear',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                  IconButton(
                    onPressed: () => setS(() => selectedYear++),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      vm.setActiveMonth(currentYmWib());
                    },
                    child: const Text('Bulan Ini', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.1,
                ),
                itemCount: 12,
                itemBuilder: (_, idx) {
                  final m = idx + 1;
                  final ymVal = '$selectedYear-${m.toString().padLeft(2, '0')}';
                  final isSel = ymVal == vm.activeMonth || (selectedYear == int.tryParse(parts[0]) && m == currentMonth && ymVal == vm.activeMonth);
                  return OfficePillChip(
                    label: months[idx],
                    selected: isSel,
                    color: const Color(0xFF0F766E),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      vm.setActiveMonth(ymVal);
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showOfficeConfirmSheet(
      context,
      title: 'Keluar dari NutriFresh Office?',
      message: 'Anda perlu masuk kembali menggunakan akun Google resmi tim inti untuk mengakses data keuangan & HR.',
      confirmLabel: 'Ya, Keluar',
      icon: Icons.logout_rounded,
      color: NfColors.danger,
    );
    if (ok && mounted) {
      await widget.onLogout();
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
        if (_tabIndex == 4 && _pengaturanMobilePane.value != null) {
          _pengaturanMobilePane.value = null;
          return;
        }
        final defIdx = vm.defaultPillarIndex;
        if (_tabIndex != defIdx) {
          setState(() => _tabIndex = defIdx);
          return;
        }
        final now = DateTime.now();
        if (_lastBackPress == null || now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
          _lastBackPress = now;
          OfficeToast.show(context, 'Tekan kembali sekali lagi untuk keluar.');
        } else {
          SystemNavigator.pop();
        }
      },
      child: AnimatedBuilder(
        animation: vm,
        builder: (context, _) {
          final allowedPillars = vm.allowedPillarIndices;
          final effectiveTab = allowedPillars.contains(_tabIndex) ? _tabIndex : vm.defaultPillarIndex;
          if (effectiveTab != _tabIndex) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _tabIndex != effectiveTab) {
                setState(() => _tabIndex = effectiveTab);
              }
            });
          }

          final mood = _moods[effectiveTab.clamp(0, _moods.length - 1)];
          final bgCanvas = isDark ? mood.softDark : mood.softLight;
          final allDockMeta = <({int pillarIdx, NfDockItem item})>[
            (
              pillarIdx: 0,
              item: NfDockItem(
                icon: Icons.space_dashboard_outlined,
                activeIcon: Icons.space_dashboard_rounded,
                label: 'Beranda',
                badgeCount: (vm.canManageFinance ? vm.bendaharaQueue.length : 0) + (vm.isStrictOwner ? vm.pendingOwnerPurchasesCount : 0),
              ),
            ),
            (
              pillarIdx: 1,
              item: NfDockItem(
                icon: Icons.account_balance_wallet_outlined,
                activeIcon: Icons.account_balance_wallet_rounded,
                label: 'Keuangan',
                badgeCount: vm.isStrictOwner ? vm.pendingOwnerPurchasesCount : 0,
              ),
            ),
            (
              pillarIdx: 2,
              item: NfDockItem(
                icon: Icons.groups_outlined,
                activeIcon: Icons.groups_rounded,
                label: 'HR & Tim',
                badgeCount: vm.canManageHr ? vm.pendingHrCount : 0,
              ),
            ),
            (
              pillarIdx: 3,
              item: NfDockItem(
                icon: Icons.payments_outlined,
                activeIcon: Icons.payments_rounded,
                label: 'Gaji',
                badgeCount: vm.canAccessPayroll ? vm.pendingPayrollCount : 0,
              ),
            ),
            (
              pillarIdx: 4,
              item: const NfDockItem(
                icon: Icons.tune_outlined,
                activeIcon: Icons.tune_rounded,
                label: 'Atur',
              ),
            ),
          ];
          final visibleDock = allDockMeta.where((e) => allowedPillars.contains(e.pillarIdx)).toList();
          final dockItems = visibleDock.map((e) => e.item).toList();
          final activeDockPos = visibleDock.indexWhere((e) => e.pillarIdx == effectiveTab).clamp(0, dockItems.length - 1);

          return LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 900;
              return Scaffold(
                backgroundColor: bgCanvas,
                body: AnimatedContainer(
                  duration: NfMotion.d(const Duration(milliseconds: 500)),
                  curve: Curves.easeInOutCubic,
                  color: bgCanvas,
                  child: Column(
                    children: [
                      _buildLivingHeader(context, vm, mood),
                      if (vm.isOffline && vm.lastSyncError != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          color: const Color(0xFFD97706),
                          child: Row(
                            children: [
                              const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 15),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  vm.lastSyncError!,
                                  style: const TextStyle(color: Colors.white, fontSize: 11.2, fontWeight: FontWeight.w800),
                                ),
                              ),
                              InkWell(
                                onTap: vm.refreshAllData,
                                child: const Text(
                                  'Coba Lagi',
                                  style: TextStyle(color: Colors.white, fontSize: 11.2, fontWeight: FontWeight.w900, decoration: TextDecoration.underline),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (vm.shouldShowBackupReminder)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.24 : 0.12),
                            border: Border(
                              bottom: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.32)),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.backup_rounded, color: Color(0xFFD97706), size: 17),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  vm.lastBackupAt == null
                                      ? 'Pengingat Backup: Belum pernah mengunduh cadangan JSON database.'
                                      : 'Backup terakhir ${DateTime.now().difference(vm.lastBackupAt!).inDays} hari lalu (${formatDateStrId(todayStrWib(vm.lastBackupAt))}).',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OfficePillChip(
                                label: _backingUpGlobal ? 'Proses...' : 'Backup',
                                selected: true,
                                compact: true,
                                color: const Color(0xFFD97706),
                                onTap: _handleGlobalBackupNow,
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(99),
                                onTap: vm.dismissBackupBanner,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.close_rounded, size: 16, color: isDark ? Colors.white70 : const Color(0xFF92400E)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: Row(
                          children: [
                            if (isWide) _buildDesktopRail(visibleDock, effectiveTab, mood, isDark),
                            Expanded(
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 1480),
                                  child: Stack(
                                    children: [
                                      AnimatedSwitcher(
                                        duration: NfMotion.d(const Duration(milliseconds: 240)),
                                        switchInCurve: NfMotion.glide,
                                        child: KeyedSubtree(
                                          key: ValueKey('office_tab_$effectiveTab'),
                                          child: ColoredBox(
                                            color: bgCanvas,
                                            child: _buildActiveBody(vm, mood, effectiveTab),
                                          ),
                                        ),
                                      ),
                                      if (!isWide)
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: NfGlassBottomDock(
                                            items: dockItems,
                                            currentIndex: activeDockPos,
                                            accentColor: mood.accent,
                                            onSelect: (pos) {
                                              final nextPillar = visibleDock[pos].pillarIdx;
                                              if (nextPillar != _tabIndex) {
                                                NfMotion.tap();
                                                setState(() => _tabIndex = nextPillar);
                                              }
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

  Widget _buildLivingHeader(BuildContext context, OfficeViewModel vm, _OfficeMood mood) {
    final topPad = MediaQuery.paddingOf(context).top;
    final p = vm.profile;
    return AnimatedContainer(
      duration: NfMotion.d(const Duration(milliseconds: 500)),
      padding: EdgeInsets.fromLTRB(14, topPad + 8, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [mood.heroStart, mood.heroEnd],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Icon(Icons.business_center_rounded, color: mood.accent, size: 22),
                ),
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
                            p?.name ?? 'NutriFresh Office',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w900),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: p?.isOwner == true ? _pickRolePreviewSheet : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: vm.ownerRolePreview != null
                                  ? const Color(0xFFF59E0B)
                                  : Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  vm.ownerRolePreview != null
                                      ? 'PREVIEW: ${vm.effectiveRole.toUpperCase()}'
                                      : vm.effectiveRole.toUpperCase(),
                                  style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900),
                                ),
                                if (p?.isOwner == true)
                                  const Icon(Icons.arrow_drop_down_rounded, color: Colors.white, size: 14),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${p?.email ?? 'NutriFresh Office'} • ${mood.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.80), fontSize: 10.6, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (vm.canManageFinance)
                _headerActionBtn(Icons.add_circle_rounded, 'Catat Keuangan', _openQuickFinance),
              if (vm.canExportExcel)
                _headerActionBtn(
                  _exportingExcel ? Icons.hourglass_top_rounded : Icons.table_view_rounded,
                  'Ekspor Excel (.xlsx)',
                  _exportOfficeExcel,
                ),
              _headerActionBtn(
                widget.darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                widget.darkMode ? 'Tema Terang' : 'Tema Gelap',
                widget.onToggleTheme,
              ),
              _headerActionBtn(
                Icons.refresh_rounded,
                vm.loadingData ? 'Menyinkronkan...' : 'Sinkronkan Data',
                vm.loadingData
                    ? () {}
                    : () async {
                        await vm.refreshAllData();
                        if (context.mounted && !vm.isOffline) {
                          OfficeToast.show(context, 'Data Office tersinkronisasi!', isSuccess: true);
                        }
                      },
                loading: vm.loadingData,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Filter Konteks Global (Bulan + Cabang)
          Row(
            children: [
              // Pemilih Bulan WIB (tap teks untuk lompat bulan/tahun!)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => vm.setActiveMonth(shiftYm(vm.activeMonth, -1)),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.chevron_left_rounded, color: Colors.white, size: 18),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: _pickMonthYearSheet,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formatYearMonthId(vm.activeMonth, short: true),
                              style: const TextStyle(color: Colors.white, fontSize: 11.8, fontWeight: FontWeight.w900),
                            ),
                            const Icon(Icons.arrow_drop_down_rounded, color: Colors.white70, size: 15),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => vm.setActiveMonth(shiftYm(vm.activeMonth, 1)),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Pemilih Cabang
              Expanded(
                child: GestureDetector(
                  onTap: _pickBranchSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.storefront_rounded, color: Colors.white, size: 15),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            vm.branchNameOf(vm.branchFilter),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 11.6, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white70, size: 17),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerActionBtn(IconData icon, String tooltip, VoidCallback onTap, {bool loading = false}) {
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: loading ? null : onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: loading
                ? const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    ),
                  )
                : Icon(icon, color: Colors.white, size: 19),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopRail(
    List<({int pillarIdx, NfDockItem item})> visibleDock,
    int effectiveTab,
    _OfficeMood mood,
    bool isDark,
  ) {
    return Container(
      width: 214,
      margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? NfColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.vm.canManageFinance) ...[
            OfficeGradientButton(
              label: '+ Catat Keuangan',
              icon: Icons.add_rounded,
              colors: [mood.accent, Color.lerp(mood.accent, Colors.black, 0.15)!],
              height: 44,
              onTap: _openQuickFinance,
            ),
            const SizedBox(height: 12),
          ],
          for (final entry in visibleDock) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                selected: effectiveTab == entry.pillarIdx,
                selectedTileColor: mood.accent.withValues(alpha: isDark ? 0.24 : 0.12),
                leading: Icon(
                  effectiveTab == entry.pillarIdx ? entry.item.activeIcon : entry.item.icon,
                  color: effectiveTab == entry.pillarIdx ? mood.accent : null,
                ),
                title: Text(
                  entry.item.label,
                  style: TextStyle(
                    fontWeight: effectiveTab == entry.pillarIdx ? FontWeight.w900 : FontWeight.w700,
                    color: effectiveTab == entry.pillarIdx ? mood.accent : null,
                  ),
                ),
                trailing: entry.item.badgeCount > 0
                    ? OfficeStatusBadge(label: '${entry.item.badgeCount}', color: NfColors.danger, compact: true)
                    : null,
                onTap: () => setState(() => _tabIndex = entry.pillarIdx),
              ),
            ),
          ],
          const Spacer(),
          const Divider(height: 16),
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: Icon(widget.darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 19, color: const Color(0xFFD97706)),
            title: Text(widget.darkMode ? 'Tema Natural' : 'Mode Gelap', style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800)),
            onTap: widget.onToggleTheme,
          ),
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.point_of_sale_rounded, size: 19, color: Color(0xFF0F766E)),
            title: const Text('Buka POS Kasir', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800)),
            onTap: () => nfOpenExternalUrl(context, OfficeConfig.posWebUrl),
          ),
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.logout_rounded, size: 19, color: NfColors.danger),
            title: const Text('Keluar Akun', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800, color: NfColors.danger)),
            onTap: _confirmLogout,
          ),
          const SizedBox(height: 6),
          Text(
            'Office v${OfficeConfig.appVersion}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.6, color: isDark ? NfColors.mutedDark : NfColors.mutedLight),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBody(OfficeViewModel vm, _OfficeMood mood, int effectiveTab) {
    switch (effectiveTab) {
      case 1:
        return OfficeKeuanganTabView(
          vm: vm,
          accentColor: mood.accent,
          initialSubTab: _keuanganSubTab,
        );
      case 2:
        return OfficeHrTabView(vm: vm);
      case 3:
        return OfficePayrollTabView(vm: vm);
      case 4:
        return OfficePengaturanTabView(
          vm: vm,
          darkMode: widget.darkMode,
          onToggleTheme: widget.onToggleTheme,
          onLogout: _confirmLogout,
          mobilePaneNotifier: _pengaturanMobilePane,
        );
      default:
        return OfficeBerandaTabView(
          vm: vm,
          accentColor: mood.accent,
          onOpenQuickFinance: _openQuickFinance,
          onExportOfficeExcel: _exportOfficeExcel,
        );
    }
  }
}
