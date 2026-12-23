import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/office_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../beranda/views/office_beranda_tab_view.dart';
import '../../beranda/views/office_report_exporter.dart';
import '../../keuangan/views/office_finance_modals.dart';
import '../../keuangan/views/office_keuangan_tab_view.dart';
import '../../pengaturan/views/office_pengaturan_placeholder_view.dart';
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
  bool _exportingExcel = false;
  DateTime? _lastBackPress;

  @override
  void initState() {
    super.initState();
    // Cek update OTA otomatis 4 detik setelah masuk (Android)
    Timer(const Duration(seconds: 4), _checkOtaQuiet);
  }

  Future<void> _checkOtaQuiet() async {
    if (!mounted || !OfficeUpdateService.supportsNativeApkInstall) return;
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
      final includeFin = vm.canAccessMenu('ringkasan') || vm.canAccessMenu('kewajiban');
      final includeHr = vm.canAccessMenu('hrd') || vm.canAccessMenu('payroll') || vm.canAccessMenu('karyawan');
      final bytes = OfficeReportExporter.buildOfficeCompleteWorkbookBytes(
        ym: vm.activeMonth,
        branchLabel: vm.branchNameOf(vm.branchFilter),
        fin: fin,
        cashbook: vm.filteredCashbook,
        debts: vm.filteredDebts,
        assets: vm.filteredAssets,
        hrRequests: vm.hrRequests,
        payroll: vm.payroll,
        employees: vm.employees,
        includeFinance: includeFin,
        includeHr: includeHr,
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
        setState(() => _tabIndex = 1);
        OfficeAddDebtSheet.show(context, vm: widget.vm);
      },
      onJumpToAsset: () {
        setState(() => _tabIndex = 1);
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
          final mood = _moods[_tabIndex.clamp(0, _moods.length - 1)];
          final bgCanvas = isDark ? mood.softDark : mood.softLight;
          final dockItems = [
            NfDockItem(
              icon: Icons.space_dashboard_outlined,
              activeIcon: Icons.space_dashboard_rounded,
              label: 'Beranda',
              badgeCount: vm.bendaharaQueue.length,
            ),
            const NfDockItem(
              icon: Icons.account_balance_wallet_outlined,
              activeIcon: Icons.account_balance_wallet_rounded,
              label: 'Keuangan',
            ),
            NfDockItem(
              icon: Icons.groups_outlined,
              activeIcon: Icons.groups_rounded,
              label: 'HR & Tim',
              badgeCount: vm.pendingHrCount,
            ),
            NfDockItem(
              icon: Icons.payments_outlined,
              activeIcon: Icons.payments_rounded,
              label: 'Gaji',
              badgeCount: vm.pendingPayrollCount,
            ),
            const NfDockItem(
              icon: Icons.tune_outlined,
              activeIcon: Icons.tune_rounded,
              label: 'Atur',
            ),
          ];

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
                      Expanded(
                        child: Row(
                          children: [
                            if (isWide) _buildDesktopRail(dockItems, mood, isDark),
                            Expanded(
                              child: Stack(
                                children: [
                                  AnimatedSwitcher(
                                    duration: NfMotion.d(const Duration(milliseconds: 240)),
                                    switchInCurve: NfMotion.glide,
                                    child: KeyedSubtree(
                                      key: ValueKey('office_tab_$_tabIndex'),
                                      child: ColoredBox(
                                        color: bgCanvas,
                                        child: _buildActiveBody(vm, mood),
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
                            child: Text(
                              vm.ownerRolePreview != null
                                  ? 'PREVIEW: ${vm.effectiveRole.toUpperCase()}'
                                  : vm.effectiveRole.toUpperCase(),
                              style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'NutriFresh Office • ${mood.name}',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.80), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (vm.canManageFinance)
                _headerActionBtn(Icons.add_circle_rounded, 'Catat', _openQuickFinance),
              if (vm.canExportExcel)
                _headerActionBtn(
                  _exportingExcel ? Icons.hourglass_top_rounded : Icons.table_view_rounded,
                  'Excel',
                  _exportOfficeExcel,
                ),
              _headerActionBtn(Icons.refresh_rounded, 'Sync', vm.refreshAllData),
            ],
          ),
          const SizedBox(height: 10),
          // Filter Konteks Global (Bulan + Cabang)
          Row(
            children: [
              // Pemilih Bulan WIB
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
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        formatYearMonthId(vm.activeMonth, short: true),
                        style: const TextStyle(color: Colors.white, fontSize: 11.8, fontWeight: FontWeight.w900),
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

  Widget _headerActionBtn(IconData icon, String tooltip, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopRail(List<NfDockItem> items, _OfficeMood mood, bool isDark) {
    return Container(
      width: 210,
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
          for (var i = 0; i < items.length; i++) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                selected: _tabIndex == i,
                selectedTileColor: mood.accent.withValues(alpha: isDark ? 0.24 : 0.12),
                leading: Icon(
                  _tabIndex == i ? items[i].activeIcon : items[i].icon,
                  color: _tabIndex == i ? mood.accent : null,
                ),
                title: Text(
                  items[i].label,
                  style: TextStyle(
                    fontWeight: _tabIndex == i ? FontWeight.w900 : FontWeight.w700,
                    color: _tabIndex == i ? mood.accent : null,
                  ),
                ),
                trailing: items[i].badgeCount > 0
                    ? OfficeStatusBadge(label: '${items[i].badgeCount}', color: NfColors.danger, compact: true)
                    : null,
                onTap: () => setState(() => _tabIndex = i),
              ),
            ),
          ],
          const Spacer(),
          Text(
            'Office v${OfficeConfig.appVersion}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.6, color: isDark ? NfColors.mutedDark : NfColors.mutedLight),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBody(OfficeViewModel vm, _OfficeMood mood) {
    switch (_tabIndex) {
      case 1:
        return OfficeKeuanganTabView(vm: vm, accentColor: mood.accent);
      case 2:
        return OfficeWave2PreviewPane(
          icon: Icons.groups_rounded,
          color: mood.accent,
          title: 'Karyawan & HR (6 Sub-Tab)',
          subtitle: 'Persetujuan HR, Absensi GPS + Foto + Dzikir, Papan Jadwal Shift 7 Hari, Cuti & Pinjaman, Pengumuman Broadcast & Master Karyawan.',
          stats: [
            (label: 'Karyawan', value: '${vm.employees.length}'),
            (label: 'HR Menunggu', value: '${vm.pendingHrCount}'),
            (label: 'Log Absen', value: '${vm.attendance.length}'),
            (label: 'Pinjaman', value: '${vm.loans.length}'),
          ],
        );
      case 3:
        return OfficeWave2PreviewPane(
          icon: Icons.payments_rounded,
          color: mood.accent,
          title: 'Gaji / Payroll & Slip PDF A4',
          subtitle: 'Hitung gaji otomatis (Hadir, Telat, Lembur, Kasbon), alur HR Ajukan → Bendahara ACC & Transfer, jurnal ganda kasbon, & cetak Slip Gaji PDF berlogo.',
          stats: [
            (label: 'Menunggu ACC', value: '${vm.pendingPayrollCount}'),
            (label: 'Tarif Lembur', value: '${formatShortRupiah(vm.config.overtimeRate)}/jam'),
            (label: 'Pot. Telat', value: formatShortRupiah(vm.config.lateDeductionRate)),
          ],
        );
      case 4:
        return OfficePengaturanBasicView(
          vm: vm,
          darkMode: widget.darkMode,
          onToggleTheme: widget.onToggleTheme,
          onLogout: widget.onLogout,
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
