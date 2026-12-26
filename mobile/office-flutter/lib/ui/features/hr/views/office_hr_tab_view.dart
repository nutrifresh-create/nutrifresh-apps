import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';
import 'office_hr_modals.dart';

/// Pilar 3 — Karyawan & HR (6 Sub-Tab Lengkap):
/// 1. Persetujuan HR (Cuti/Izin/Sakit/Lembur GPS + koreksi jam/Kasbon/Tukar Shift)
/// 2. Absensi & Foto (Smart Alert Belum Absen & Mangkir, Dzikir Pagi/Petang, Zoomable Lightbox)
/// 3. Papan Jadwal Shift 7 Hari (1-ketuk siklus, Salin Minggu Lalu, Salin WA, Batch Save + Push)
/// 4. Pinjaman & Cuti (Buku Pinjaman + Cicilan + Jatah Cuti Tahunan)
/// 5. Pengumuman Tim (Broadcast Push ke Staff, Aktif/Arsip, Hapus)
/// 6. Data Master Karyawan (Multi-Jabatan, Magang/Tetap, PIN Terenkripsi Server)
class OfficeHrTabView extends StatefulWidget {
  const OfficeHrTabView({super.key, required this.vm});
  final OfficeViewModel vm;

  @override
  State<OfficeHrTabView> createState() => _OfficeHrTabViewState();
}

class _OfficeHrTabViewState extends State<OfficeHrTabView> {
  static const Color _accent = Color(0xFFD97706);

  int _subTab = 0; // 0..5
  String _reqFilter = 'ALL';
  String _attSearch = '';
  String _empSearch = '';
  String _empBranchFilter = 'Semua';
  int _loanQuotaMode = 0; // 0 = Pinjaman, 1 = Jatah Cuti
  late final TextEditingController _attSearchCtrl;
  late final TextEditingController _empSearchCtrl;

  // Koreksi jam lembur sementara per ID pengajuan
  final Map<String, double> _otHoursDraft = {};

  // State Papan Jadwal Shift 7 Hari (draft disimpan di ViewModel agar aman saat pindah tab utama!)
  late String _weekStart;
  Map<String, ({OfficeSchedule? entry, String existingId, String branchLabel})> get _schedDrafts =>
      widget.vm.schedDrafts;
  bool _savingSchedule = false;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _weekStart = mondayOfIso(todayStrWib());
    _attSearchCtrl = TextEditingController();
    _empSearchCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _attSearchCtrl.dispose();
    _empSearchCtrl.dispose();
    super.dispose();
  }

  List<({int idx, String key, String label, IconData icon, int badge})> _visibleSubTabs() {
    final vm = widget.vm;
    final all = <({int idx, String key, String label, IconData icon, int badge})>[
      (idx: 0, key: 'hrd', label: 'Persetujuan', icon: Icons.approval_rounded, badge: vm.pendingHrCount),
      (idx: 1, key: 'absensi_foto', label: 'Absensi', icon: Icons.fingerprint_rounded, badge: vm.unclockedTodayAlerts.length),
      (idx: 2, key: 'jadwal_shift', label: 'Jadwal Shift', icon: Icons.calendar_view_week_rounded, badge: _schedDrafts.length),
      (idx: 3, key: 'cuti_pinjaman', label: 'Pinjaman & Cuti', icon: Icons.credit_score_rounded, badge: vm.loans.where((l) => l.isPendingDisbursement).length),
      (idx: 4, key: 'pengumuman', label: 'Pengumuman', icon: Icons.campaign_rounded, badge: 0),
      (idx: 5, key: 'karyawan', label: 'Karyawan', icon: Icons.groups_rounded, badge: 0),
    ];
    final filtered = all.where((t) => vm.canAccessMenu(t.key)).toList();
    return filtered;
  }

  Future<void> _handleHrAction(OfficeHrRequest req, String status) async {
    setState(() => _busyId = req.id);
    try {
      final msg = await widget.vm.setHrRequestStatus(
        req,
        status,
        correctedHours: req.reqType == 'Lembur' ? (_otHoursDraft[req.id] ?? (req.hours > 0 ? req.hours : 1.0)) : null,
      );
      _otHoursDraft.remove(req.id);
      if (mounted) OfficeToast.show(context, msg, isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _effectiveShift(OfficeEmployee emp, String dateStr) {
    final key = widget.vm.scheduleCellKey(emp.id, emp.name, dateStr);
    if (_schedDrafts.containsKey(key)) return _schedDrafts[key]?.entry?.shiftName ?? '';
    return widget.vm.findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: dateStr)?.shiftName ?? '';
  }

  String _effectiveNote(OfficeEmployee emp, String dateStr) {
    final key = widget.vm.scheduleCellKey(emp.id, emp.name, dateStr);
    if (_schedDrafts.containsKey(key)) return _schedDrafts[key]?.entry?.note ?? '';
    return widget.vm.findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: dateStr)?.note ?? '';
  }

  void _cycleScheduleCell(OfficeEmployee emp, String dateStr) {
    if (!widget.vm.canManageHr) {
      OfficeToast.show(context, 'Pengaturan jadwal khusus untuk Owner atau HR.', isWarning: true);
      return;
    }
    const cycle = ['', 'Shift 1', 'Shift 2', 'Full Day', 'Libur'];
    final cur = _effectiveShift(emp, dateStr);
    final idx = cycle.indexOf(cur);
    final nextShift = cycle[(idx + 1) % cycle.length];
    final key = widget.vm.scheduleCellKey(emp.id, emp.name, dateStr);
    final saved = widget.vm.findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: dateStr);
    final savedShift = saved?.shiftName ?? '';

    setState(() {
      if (nextShift == savedShift) {
        _schedDrafts.remove(key);
      } else {
        final rowId = saved?.id ?? key;
        _schedDrafts[key] = (
          entry: nextShift.isEmpty
              ? null
              : OfficeSchedule(
                  id: rowId,
                  branchId: emp.branchId,
                  schedDate: dateStr,
                  employeeId: emp.id,
                  employeeName: emp.name,
                  shiftName: nextShift,
                  note: saved?.note ?? '',
                ),
          existingId: rowId,
          branchLabel: emp.branch,
        );
      }
    });
    NfMotion.tap();
  }

  void _copyLastWeek() {
    if (!widget.vm.canManageHr) {
      OfficeToast.show(context, 'Hanya Owner / HR yang dapat menyalin jadwal.', isWarning: true);
      return;
    }
    final emps = widget.vm.activeScheduleEmployees;
    var copied = 0;
    setState(() {
      for (final emp in emps) {
        for (var i = 0; i < 7; i++) {
          final prevDt = addDaysIso(_weekStart, i - 7);
          final curDt = addDaysIso(_weekStart, i);
          final prevSch = widget.vm.findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: prevDt);
          if (prevSch == null || prevSch.shiftName.isEmpty) continue;
          if (const {'Cuti', 'Izin', 'Sakit'}.contains(prevSch.shiftName)) continue;
          final curSaved = widget.vm.findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: curDt);
          if (curSaved != null && curSaved.shiftName == prevSch.shiftName) continue;
          final key = widget.vm.scheduleCellKey(emp.id, emp.name, curDt);
          final rowId = curSaved?.id ?? key;
          _schedDrafts[key] = (
            entry: OfficeSchedule(
              id: rowId,
              branchId: emp.branchId,
              schedDate: curDt,
              employeeId: emp.id,
              employeeName: emp.name,
              shiftName: prevSch.shiftName,
              note: '',
            ),
            existingId: rowId,
            branchLabel: emp.branch,
          );
          copied++;
        }
      }
    });
    if (copied == 0) {
      OfficeToast.show(context, 'Tidak ada jadwal minggu lalu yang berbeda untuk disalin.', isWarning: true);
    } else {
      OfficeToast.show(context, '$copied jadwal dari minggu lalu disalin ke draf. Ketuk Simpan Jadwal!', isSuccess: true);
    }
  }

  Future<void> _saveScheduleDrafts() async {
    if (_schedDrafts.isEmpty) return;
    setState(() => _savingSchedule = true);
    try {
      final count = await widget.vm.saveScheduleBatchChanges(_schedDrafts);
      if (!mounted) return;
      setState(() => _schedDrafts.clear());
      OfficeToast.show(context, '$count perubahan jadwal shift tersimpan & dikirim ke HP karyawan!', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal menyimpan jadwal: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingSchedule = false);
    }
  }

  Future<void> _copyScheduleWa() async {
    final text = widget.vm.buildWeekScheduleWaText(_weekStart, _schedDrafts);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      OfficeToast.show(context, 'Rekap jadwal mingguan disalin! Tinggal tempel ke grup WA tim.', isSuccess: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final tabs = _visibleSubTabs();
    if (tabs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: OfficeEmptyCard(
            icon: Icons.lock_rounded,
            title: 'Akses HR & Tim Terbatas',
            subtitle: 'Peran Anda saat ini tidak memiliki izin untuk membuka menu HR, Absensi, maupun Master Karyawan.',
          ),
        ),
      );
    }
    final activeIdx = tabs.any((t) => t.idx == _subTab) ? _subTab : tabs.first.idx;
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 14, isWide ? 24 : 16, 112),
        children: [
          // BILAH 6 SUB-TAB HR
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (final t in tabs) ...[
                  OfficePillChip(
                    label: t.badge > 0 ? '${t.label} (${t.badge})' : t.label,
                    icon: t.icon,
                    selected: activeIdx == t.idx,
                    color: _accent,
                    onTap: () => setState(() => _subTab = t.idx),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (activeIdx == 0) _buildApprovalsPane(context),
          if (activeIdx == 1) _buildAttendancePane(context),
          if (activeIdx == 2) _buildScheduleGridPane(context),
          if (activeIdx == 3) _buildLoansAndQuotasPane(context),
          if (activeIdx == 4) _buildAnnouncementsPane(context),
          if (activeIdx == 5) _buildMasterEmployeesPane(context),
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB 1: PERSETUJUAN HR
  // =========================================================================
  Widget _buildApprovalsPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final filtered = vm.hrRequests.where((r) => _reqFilter == 'ALL' || r.status == _reqFilter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Persetujuan Pengajuan HR',
          badge: '${vm.pendingHrCount} Menunggu',
          subtitle: 'Cuti, Izin, Sakit, Lembur (cek GPS + koreksi jam), Kasbon & Tukar Shift',
          color: _accent,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final f in const ['ALL', 'Menunggu', 'Disetujui', 'Ditolak'])
              OfficePillChip(
                label: f == 'ALL' ? 'Semua (${vm.hrRequests.length})' : f,
                selected: _reqFilter == f,
                compact: true,
                color: f == 'Disetujui'
                    ? const Color(0xFF15803D)
                    : (f == 'Ditolak' ? NfColors.danger : _accent),
                onTap: () => setState(() => _reqFilter = f),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          OfficeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  const OfficeSquircleIcon(icon: Icons.task_alt_rounded, color: Color(0xFF15803D), size: 48, iconSize: 24),
                  const SizedBox(height: 10),
                  Text(
                    _reqFilter == 'ALL'
                        ? 'Belum ada pengajuan dari NutriFresh Staff.'
                        : 'Tidak ada pengajuan berstatus $_reqFilter.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.6, color: muted, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          )
        else
          for (var i = 0; i < filtered.length; i++) ...[
            NfStaggeredEntrance(
              index: i,
              child: _buildHrRequestCard(context, filtered[i]),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildHrRequestCard(BuildContext context, OfficeHrRequest r) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final statusCol = r.isApproved
        ? const Color(0xFF15803D)
        : (r.isRejected ? NfColors.danger : _accent);
    final isBusy = _busyId == r.id;

    // Cross-check absensi GPS untuk Lembur
    OfficeAttendance? attRef;
    if (r.reqType == 'Lembur' && r.reqDate.length >= 10) {
      attRef = vm.findAttendanceFor(
        employeeId: r.employeeId,
        employeeName: r.empName,
        dateStr: r.reqDate.substring(0, 10),
      );
    }
    final otVal = _otHoursDraft[r.id] ?? (r.hours > 0 ? r.hours : 1.0);

    return OfficeCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OfficeSquircleIcon(
                icon: r.reqType == 'Lembur'
                    ? Icons.more_time_rounded
                    : (r.reqType == 'Kasbon'
                        ? Icons.payments_rounded
                        : (r.reqType == 'Tukar Shift' ? Icons.swap_horiz_rounded : Icons.event_busy_rounded)),
                color: statusCol,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.empName, style: const TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                    Text(
                      '${r.reqType} • ${formatDateStrId(r.reqDate)} • ${r.durationLabel}',
                      style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              OfficeStatusBadge(label: r.status, color: statusCol, compact: true),
            ],
          ),
          if (r.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(r.note, style: TextStyle(fontSize: 12.2, color: muted, height: 1.35)),
          ],
          if (r.reqType == 'Tukar Shift' && r.swapWithEmpName.isNotEmpty) ...[
            const SizedBox(height: 8),
            OfficeStatusBadge(
              label: 'Tukar dgn: ${r.swapWithEmpName}',
              icon: Icons.swap_horiz_rounded,
              color: const Color(0xFF4F46E5),
              compact: true,
            ),
          ],
          if (r.reqType == 'Lembur') ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: (attRef != null ? const Color(0xFF15803D) : const Color(0xFFD97706)).withValues(alpha: isDark ? 0.18 : 0.09),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    attRef != null ? Icons.location_on_rounded : Icons.warning_amber_rounded,
                    size: 15,
                    color: attRef != null ? const Color(0xFF15803D) : const Color(0xFFD97706),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      attRef != null
                          ? 'GPS: ${formatIsoClockWib(attRef.clockInTime)} – ${formatIsoClockWib(attRef.clockOutTime, fallback: "Belum pulang")}${attRef.durationText.isNotEmpty && attRef.durationText != "-" ? " (${attRef.durationText})" : ""}'
                          : 'Tidak ditemukan log absensi GPS di tanggal ini',
                      style: TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w800,
                        color: attRef != null ? const Color(0xFF15803D) : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (r.requestedHours > 0 && r.requestedHours != r.hours) ...[
              const SizedBox(height: 4),
              Text(
                'Diajukan: ${r.requestedHours}j → Disetujui: ${r.hours}j',
                style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
              ),
            ],
          ],
          if (r.branch.isNotEmpty) ...[
            const SizedBox(height: 6),
            OfficeStatusBadge(
              label: r.branch,
              icon: Icons.storefront_rounded,
              color: const Color(0xFF475569),
              compact: true,
            ),
          ],
          if (r.reqType == 'Kasbon' && r.isApproved) ...[
            const SizedBox(height: 8),
            OfficeStatusBadge(
              label: r.disbursementStatus == 'Sudah Ditransfer'
                  ? 'Sudah Ditransfer Bendahara${r.disbursedBy.isNotEmpty ? " (${r.disbursedBy})" : ""}${r.transferRef.isNotEmpty ? " • ${r.transferRef}" : ""}'
                  : 'Menunggu Transfer Bendahara',
              icon: r.disbursementStatus == 'Sudah Ditransfer' ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
              color: r.disbursementStatus == 'Sudah Ditransfer' ? const Color(0xFF15803D) : const Color(0xFF7C3AED),
              compact: true,
            ),
          ],
          if (r.approvedBy.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${r.isRejected ? "Ditolak" : "ACC"}: ${r.approvedBy} (${r.approvedByRole.isNotEmpty ? r.approvedByRole : "HR"})',
              style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w600),
            ),
          ],
          if (vm.canManageHr && r.isPending) ...[
            const SizedBox(height: 12),
            if (r.reqType == 'Lembur') ...[
              Row(
                children: [
                  Text('Koreksi Jam Lembur:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: muted)),
                  const Spacer(),
                  IconButton(
                    onPressed: otVal <= 0.5 ? null : () => setState(() => _otHoursDraft[r.id] = (otVal - 0.5).clamp(0.5, 24)),
                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      final typed = await showOfficeInputSheet(
                        context,
                        title: 'Ketik Jam Lembur',
                        subtitle: '${r.empName} • ${formatDateStrId(r.reqDate)} (contoh: 1.5 atau 2)',
                        labelText: 'Durasi Lembur (Jam)',
                        initialValue: otVal == otVal.roundToDouble() ? '${otVal.toInt()}' : otVal.toStringAsFixed(1),
                        confirmLabel: 'Terapkan',
                        color: _accent,
                      );
                      if (typed == null || !mounted) return;
                      final parsed = double.tryParse(typed.trim().replaceAll(',', '.'));
                      if (parsed == null || parsed <= 0) {
                        OfficeToast.show(context, 'Masukkan angka jam lembur lebih dari 0.', isWarning: true);
                        return;
                      }
                      setState(() => _otHoursDraft[r.id] = parsed.clamp(0.5, 24.0));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${otVal == otVal.roundToDouble() ? otVal.toInt() : otVal.toStringAsFixed(1)} jam ✎',
                        style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: _accent),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _otHoursDraft[r.id] = (otVal + 0.5).clamp(0.5, 24)),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isBusy ? null : () => _handleHrAction(r, 'Ditolak'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NfColors.danger,
                      side: BorderSide(color: NfColors.danger.withValues(alpha: 0.4)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Tolak', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: OfficeGradientButton(
                    label: 'Setujui',
                    icon: Icons.check_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 42,
                    loading: isBusy,
                    onTap: () => _handleHrAction(r, 'Disetujui'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB 2: ABSENSI GPS + DZIKIR + FOTO LIGHTBOX + ALERT MANGKIR
  // =========================================================================
  Widget _buildAttendancePane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final unclocked = vm.unclockedTodayAlerts;
    final mangkir = vm.mangkirMonthAlerts;

    final q = _attSearch.trim().toLowerCase();
    final list = vm.attendance.where((a) {
      if (a.ym != vm.activeMonth) return false;
      if (q.isEmpty) return true;
      return a.employeeName.toLowerCase().contains(q) || a.dateStr.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Absensi GPS, Dzikir & Foto Bukti',
          badge: '${list.length} log',
          subtitle: 'Periode ${formatYearMonthId(vm.activeMonth)} • Ketuk tombol Masuk/Pulang untuk perbesar foto',
          color: _accent,
        ),
        const SizedBox(height: 12),

        // SMART ALERT BELUM ABSEN HARI INI & MANGKIR
        if (unclocked.isNotEmpty || mangkir.isNotEmpty) ...[
          OfficeCard(
            tintColor: const Color(0xFFDC2626).withValues(alpha: isDark ? 0.16 : 0.06),
            borderColor: const Color(0xFFDC2626).withValues(alpha: 0.28),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (unclocked.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.notifications_active_rounded, size: 16, color: Color(0xFFDC2626)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Dijadwalkan Hari Ini Tapi Belum Absen (${unclocked.length} orang)',
                          style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: Color(0xFFDC2626)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: unclocked
                        .map((u) => OfficeStatusBadge(label: '${u.name} • ${u.shift}', color: const Color(0xFFDC2626), compact: true))
                        .toList(),
                  ),
                ],
                if (unclocked.isNotEmpty && mangkir.isNotEmpty) const Divider(height: 18),
                if (mangkir.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB45309)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Rekap Mangkir / Tanpa Kabar (${formatYearMonthId(vm.activeMonth)})',
                          style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: Color(0xFFB45309)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: mangkir
                        .map((m) => OfficeStatusBadge(label: '${m.name}: ${m.count}x', color: const Color(0xFFB45309), compact: true))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        Builder(
          builder: (_) {
            final monthLogs = vm.attendance.where((a) => a.ym == vm.activeMonth).toList();
            final lateCnt = monthLogs.where((a) => a.isLate).length;
            final onTimeCnt = (monthLogs.length - lateCnt).clamp(0, monthLogs.length);
            final dzMonth = vm.dzikir.where((d) => wibYearMonthOf(d.dateStr) == vm.activeMonth).toList();
            final dzPagi = dzMonth.where((d) => d.pagiAt.isNotEmpty).length;
            final dzPetang = dzMonth.where((d) => d.petangAt.isNotEmpty).length;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OfficeStatusBadge(label: 'Tepat Waktu: $onTimeCnt', color: const Color(0xFF15803D), compact: true),
                  OfficeStatusBadge(label: 'Terlambat: $lateCnt', color: lateCnt > 0 ? NfColors.danger : const Color(0xFF64748B), compact: true),
                  OfficeStatusBadge(label: 'Dzikir Pagi: $dzPagi', color: const Color(0xFFD97706), compact: true),
                  OfficeStatusBadge(label: 'Dzikir Petang: $dzPetang', color: const Color(0xFF4F46E5), compact: true),
                ],
              ),
            );
          },
        ),
        TextField(
          controller: _attSearchCtrl,
          onChanged: (v) => setState(() => _attSearch = v),
          decoration: InputDecoration(
            hintText: 'Cari nama karyawan atau tanggal (YYYY-MM-DD)...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _attSearch.isNotEmpty
                ? IconButton(
                    tooltip: 'Hapus pencarian',
                    onPressed: () {
                      _attSearchCtrl.clear();
                      setState(() => _attSearch = '');
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),

        if (list.isEmpty)
          OfficeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Belum ada catatan absensi pada ${formatYearMonthId(vm.activeMonth)}.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            ),
          )
        else
          for (var i = 0; i < list.length; i++) ...[
            NfStaggeredEntrance(
              index: i,
              child: _buildAttendanceCard(context, list[i]),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildAttendanceCard(BuildContext context, OfficeAttendance a) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final sch = vm.findScheduleFor(employeeId: a.employeeId, employeeName: a.employeeName, dateStr: a.dateStr);
    final schShift = sch?.shiftName ?? '';
    final isMismatch = (schShift.isNotEmpty && schShift != 'Full Day' && schShift != a.shiftName) ||
        a.note.contains('[Beda Jadwal');
    final dz = vm.findDzikirFor(employeeId: a.employeeId, employeeName: a.employeeName, dateStr: a.dateStr);

    return OfficeCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OfficeSquircleIcon(
                icon: a.isLate ? Icons.schedule_rounded : Icons.verified_user_rounded,
                color: a.isLate ? NfColors.danger : const Color(0xFF15803D),
                size: 38,
                iconSize: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.employeeName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                    Text(
                      '${formatDateStrId(a.dateStr)} • ${a.shiftName.isNotEmpty ? a.shiftName : "Shift"} • ${a.distanceLabel}',
                      style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              OfficeStatusBadge(
                label: a.status.isNotEmpty ? a.status : 'Hadir',
                color: a.isLate ? NfColors.danger : const Color(0xFF15803D),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OfficeStatusBadge(
                label: '${formatIsoClockWib(a.clockInTime)} – ${formatIsoClockWib(a.clockOutTime, fallback: "Bertugas")}',
                icon: Icons.access_time_rounded,
                color: const Color(0xFF0F766E),
                compact: true,
              ),
              if (a.durationText.isNotEmpty && a.durationText != '-')
                OfficeStatusBadge(label: a.durationText, color: const Color(0xFF475569), compact: true),
              if (isMismatch)
                OfficeStatusBadge(
                  label: 'Beda Jadwal${schShift.isNotEmpty ? " ($schShift)" : ""}',
                  icon: Icons.shuffle_rounded,
                  color: const Color(0xFFD97706),
                  compact: true,
                ),
              OfficeStatusBadge(
                label: dz != null && dz.pagiAt.isNotEmpty ? 'Pagi ${formatIsoClockWib(dz.pagiAt)}' : 'Pagi —',
                icon: Icons.wb_sunny_rounded,
                color: dz != null && dz.pagiAt.isNotEmpty ? const Color(0xFFD97706) : const Color(0xFF94A3B8),
                compact: true,
              ),
              OfficeStatusBadge(
                label: dz != null && dz.petangAt.isNotEmpty ? 'Petang ${formatIsoClockWib(dz.petangAt)}' : 'Petang —',
                icon: Icons.nightlight_round,
                color: dz != null && dz.petangAt.isNotEmpty ? const Color(0xFF4F46E5) : const Color(0xFF94A3B8),
                compact: true,
              ),
            ],
          ),
          if (a.note.isNotEmpty && a.note != '-') ...[
            const SizedBox(height: 6),
            Text(a.note, style: TextStyle(fontSize: 11.2, color: muted)),
          ],
          if (a.photoInUrl.startsWith('http') || a.photoOutUrl.startsWith('http')) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (a.photoInUrl.startsWith('http'))
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showAttendancePhotoLightbox(
                        context,
                        imageUrl: a.photoInUrl,
                        title: 'Foto Masuk • ${a.employeeName}',
                        subtitle: '${formatDateStrId(a.dateStr)} • ${formatIsoClockWib(a.clockInTime)} WIB (${a.distanceLabel})',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0284C7),
                        side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.4)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.photo_camera_rounded, size: 15),
                      label: const Text('Foto Masuk', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                    ),
                  ),
                if (a.photoInUrl.startsWith('http') && a.photoOutUrl.startsWith('http')) const SizedBox(width: 8),
                if (a.photoOutUrl.startsWith('http'))
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showAttendancePhotoLightbox(
                        context,
                        imageUrl: a.photoOutUrl,
                        title: 'Foto Pulang • ${a.employeeName}',
                        subtitle: '${formatDateStrId(a.dateStr)} • ${formatIsoClockWib(a.clockOutTime)} WIB',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _accent,
                        side: BorderSide(color: _accent.withValues(alpha: 0.4)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.photo_camera_rounded, size: 15),
                      label: const Text('Foto Pulang', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                    ),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 8),
            Text(
              'Tanpa foto bukti absensi',
              style: TextStyle(fontSize: 10.6, fontStyle: FontStyle.italic, color: muted),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB 3: PAPAN JADWAL SHIFT MINGGUAN (7 HARI INTERAKTIF)
  // =========================================================================
  Widget _buildScheduleGridPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final today = todayStrWib();
    final dates = List.generate(7, (i) => addDaysIso(_weekStart, i));
    final emps = vm.activeScheduleEmployees;
    final startLbl = shortDayMonthId(dates.first).dm;
    final endLbl = shortDayMonthId(dates.last).dm;

    // Hitung total S1/S2 per hari
    final s1Count = List<int>.filled(7, 0);
    final s2Count = List<int>.filled(7, 0);
    final filledCount = List<int>.filled(7, 0);
    for (final emp in emps) {
      for (var d = 0; d < 7; d++) {
        final sn = _effectiveShift(emp, dates[d]);
        if (sn == 'Shift 1' || sn == 'Magang Pagi') {
          s1Count[d]++;
          filledCount[d]++;
        } else if (sn == 'Shift 2' || sn == 'Magang Siang') {
          s2Count[d]++;
          filledCount[d]++;
        } else if (sn == 'Full Day') {
          s1Count[d]++;
          s2Count[d]++;
          filledCount[d]++;
        } else if (sn.isNotEmpty) {
          filledCount[d]++;
        }
      }
    }

    ({Color bg, Color fg, String short, String sub}) styleForShift(String sn) {
      switch (sn) {
        case 'Shift 1':
          return (bg: const Color(0xFF0F766E), fg: Colors.white, short: 'S1', sub: 'Pagi');
        case 'Shift 2':
          return (bg: const Color(0xFF1D4ED8), fg: Colors.white, short: 'S2', sub: 'Sore');
        case 'Magang Pagi':
          return (bg: const Color(0xFF0D9488), fg: Colors.white, short: 'MP', sub: '07-12');
        case 'Magang Siang':
          return (bg: const Color(0xFF0284C7), fg: Colors.white, short: 'MS', sub: '13-18');
        case 'Full Day':
          return (bg: const Color(0xFF7C3AED), fg: Colors.white, short: 'Full', sub: 'Penuh');
        case 'Libur':
          return (bg: const Color(0xFF64748B), fg: Colors.white, short: 'Libur', sub: '');
        case 'Cuti':
        case 'Izin':
        case 'Sakit':
          return (bg: const Color(0xFFD97706), fg: Colors.white, short: sn, sub: 'ACC');
        default:
          return (
            bg: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
            fg: muted,
            short: '—',
            sub: '',
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Papan Jadwal Shift 7 Hari',
          badge: '$startLbl – $endLbl',
          subtitle: 'Ketuk sel untuk siklus cepat: — → S1 → S2 → Full → Libur (tahan untuk catatan/Magang)',
          color: _accent,
        ),
        const SizedBox(height: 12),

        // NAVIGASI MINGGU + AKSI CEPAT
        OfficeCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => setState(() => _weekStart = addDaysIso(_weekStart, -7)),
                    icon: const Icon(Icons.chevron_left_rounded),
                    tooltip: 'Minggu Lalu',
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _weekStart = mondayOfIso(today)),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            Text('$startLbl – $endLbl', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                            Text('Ketuk untuk kembali ke Minggu Ini', style: TextStyle(fontSize: 10.2, color: muted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _weekStart = addDaysIso(_weekStart, 7)),
                    icon: const Icon(Icons.chevron_right_rounded),
                    tooltip: 'Minggu Depan',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  if (vm.canManageHr)
                    OfficePillChip(
                      label: 'Salin Minggu Lalu',
                      icon: Icons.content_copy_rounded,
                      selected: false,
                      compact: true,
                      color: _accent,
                      onTap: _copyLastWeek,
                    ),
                  OfficePillChip(
                    label: 'Salin WA',
                    icon: Icons.share_rounded,
                    selected: false,
                    compact: true,
                    color: const Color(0xFF15803D),
                    onTap: _copyScheduleWa,
                  ),
                  if (vm.canManageHr)
                    OfficePillChip(
                      label: '+ Khusus / Magang',
                      icon: Icons.add_rounded,
                      selected: false,
                      compact: true,
                      color: const Color(0xFF0284C7),
                      onTap: () => showCustomScheduleSheet(context, vm: vm),
                    ),
                  if (_schedDrafts.isNotEmpty)
                    OfficePillChip(
                      label: 'Batal (${_schedDrafts.length})',
                      icon: Icons.undo_rounded,
                      selected: false,
                      compact: true,
                      color: NfColors.danger,
                      onTap: () => setState(() => _schedDrafts.clear()),
                    ),
                ],
              ),
              if (_schedDrafts.isNotEmpty) ...[
                const SizedBox(height: 10),
                OfficeGradientButton(
                  label: 'Simpan Jadwal (${_schedDrafts.length} Perubahan) & Push Staff',
                  icon: Icons.cloud_upload_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 44,
                  loading: _savingSchedule,
                  onTap: _saveScheduleDrafts,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (emps.isEmpty)
          OfficeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Belum ada karyawan aktif pada cabang yang dipilih.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: const [
                OfficeStatusBadge(label: 'S1 Pagi', color: Color(0xFF0F766E), compact: true),
                OfficeStatusBadge(label: 'S2 Sore', color: Color(0xFF1D4ED8), compact: true),
                OfficeStatusBadge(label: 'FD Full Day', color: Color(0xFF7C3AED), compact: true),
                OfficeStatusBadge(label: 'MP/MS Magang', color: Color(0xFF0284C7), compact: true),
                OfficeStatusBadge(label: 'LBR Libur', color: Color(0xFF64748B), compact: true),
                OfficeStatusBadge(label: 'Cuti / Izin / Sakit', color: Color(0xFFD97706), compact: true),
              ],
            ),
          ),
          OfficeCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 122,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(
                        height: 46,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Karyawan', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const Divider(height: 10),
                      for (final emp in emps)
                        SizedBox(
                          height: 52,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                emp.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                              ),
                              Text(
                                vm.branchFilter != 'ALL'
                                    ? (emp.isIntern ? 'MAGANG • ${emp.role}' : emp.role)
                                    : (emp.isIntern ? 'MAGANG • ${emp.branch}' : emp.branch),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 9.6, color: muted),
                              ),
                            ],
                          ),
                        ),
                      const Divider(height: 12),
                      SizedBox(
                        height: 44,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Total / Shift', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted)),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 46 + 10 + (emps.length * 52.0) + 12 + 44,
                  color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 46,
                          child: Row(
                            children: [
                              for (var d = 0; d < 7; d++)
                                Container(
                                  width: 64,
                                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  decoration: BoxDecoration(
                                    color: dates[d] == today
                                        ? _accent.withValues(alpha: isDark ? 0.24 : 0.14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        shortDayMonthId(dates[d]).day,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                          color: dates[d] == today ? _accent : null,
                                        ),
                                      ),
                                      Text(
                                        shortDayMonthId(dates[d]).dm,
                                        style: TextStyle(fontSize: 9.6, color: muted, fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                ),
                              Container(
                                width: 88,
                                margin: const EdgeInsets.only(left: 4),
                                alignment: Alignment.center,
                                child: Text('Ringkasan', style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: muted)),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 10),
                        for (final emp in emps)
                          Builder(
                            builder: (_) {
                              var workDays = 0;
                              var offDays = 0;
                              for (var d = 0; d < 7; d++) {
                                final sn0 = _effectiveShift(emp, dates[d]);
                                if (const {'Shift 1', 'Shift 2', 'Full Day', 'Magang Pagi', 'Magang Siang'}.contains(sn0)) {
                                  workDays++;
                                } else if (const {'Libur', 'Cuti', 'Izin', 'Sakit'}.contains(sn0)) {
                                  offDays++;
                                }
                              }
                              return SizedBox(
                                height: 52,
                                child: Row(
                                  children: [
                                    for (var d = 0; d < 7; d++)
                                      Builder(
                                        builder: (_) {
                                          final dt = dates[d];
                                          final key = vm.scheduleCellKey(emp.id, emp.name, dt);
                                          final isDirty = _schedDrafts.containsKey(key);
                                          final sn = _effectiveShift(emp, dt);
                                          final note = _effectiveNote(emp, dt);
                                          final st = styleForShift(sn);
                                          final isTodayCol = dt == today;
                                          return Container(
                                            width: 69,
                                            height: 52,
                                            alignment: Alignment.center,
                                            color: isTodayCol
                                                ? _accent.withValues(alpha: isDark ? 0.12 : 0.06)
                                                : Colors.transparent,
                                            child: GestureDetector(
                                              onTap: () => _cycleScheduleCell(emp, dt),
                                              onLongPress: vm.canManageHr
                                                  ? () => showCustomScheduleSheet(context, vm: vm, initialEmployee: emp, initialDate: dt)
                                                  : null,
                                              child: AnimatedContainer(
                                                duration: NfMotion.d(const Duration(milliseconds: 160)),
                                                width: 64,
                                                height: 44,
                                                decoration: BoxDecoration(
                                                  color: st.bg,
                                                  borderRadius: BorderRadius.circular(11),
                                                  border: isDirty
                                                      ? Border.all(color: const Color(0xFFF59E0B), width: 2.2)
                                                      : null,
                                                ),
                                                child: Stack(
                                                  children: [
                                                    Center(
                                                      child: Column(
                                                        mainAxisAlignment: MainAxisAlignment.center,
                                                        children: [
                                                          Text(
                                                            st.short,
                                                            style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: st.fg),
                                                          ),
                                                          if (st.sub.isNotEmpty)
                                                            Text(
                                                              st.sub,
                                                              style: TextStyle(fontSize: 8.6, fontWeight: FontWeight.w700, color: st.fg.withValues(alpha: 0.86)),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (note.isNotEmpty)
                                                      Positioned(
                                                        top: 4,
                                                        right: 4,
                                                        child: Container(
                                                          width: 6,
                                                          height: 6,
                                                          decoration: const BoxDecoration(
                                                            color: Color(0xFFFDE047),
                                                            shape: BoxShape.circle,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    Container(
                                      width: 88,
                                      margin: const EdgeInsets.only(left: 4),
                                      alignment: Alignment.center,
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            '$workDays Kerja',
                                            style: const TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                                          ),
                                          Text(
                                            '$offDays Libur',
                                            style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w700, color: muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        const Divider(height: 12),
                        SizedBox(
                          height: 44,
                          child: Row(
                            children: [
                              for (var d = 0; d < 7; d++)
                                Container(
                                  width: 69,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: dates[d] == today
                                        ? _accent.withValues(alpha: isDark ? 0.16 : 0.09)
                                        : Colors.transparent,
                                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        'S1: ${s1Count[d]}${filledCount[d] > 0 && s1Count[d] == 0 ? "!" : ""}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: filledCount[d] > 0 && s1Count[d] == 0 ? NfColors.danger : const Color(0xFF0F766E),
                                        ),
                                      ),
                                      Text(
                                        'S2: ${s2Count[d]}${filledCount[d] > 0 && s2Count[d] == 0 ? "!" : ""}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: filledCount[d] > 0 && s2Count[d] == 0 ? NfColors.danger : const Color(0xFF1D4ED8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              SizedBox(
                                width: 92,
                                child: Center(
                                  child: Text(
                                    '${emps.length} Tim',
                                    style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w800, color: muted),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // =========================================================================
  // SUB-TAB 4: PINJAMAN & JATAH CUTI TAHUNAN
  // =========================================================================
  Widget _buildLoansAndQuotasPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Pinjaman Karyawan & Jatah Cuti',
          subtitle: 'Kelola pencairan pinjaman, cicilan piutang karyawan, dan kuota cuti tahunan',
          color: _accent,
          trailing: vm.canManageHr
              ? OfficePillChip(
                  label: _loanQuotaMode == 0 ? '+ Pinjaman' : '+ Atur Cuti',
                  icon: Icons.add_rounded,
                  selected: true,
                  compact: true,
                  color: _accent,
                  onTap: () => _loanQuotaMode == 0
                      ? showAddLoanSheet(context, vm: vm)
                      : showSetLeaveQuotaSheet(context, vm: vm),
                )
              : null,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            OfficePillChip(
              label: 'Buku Pinjaman (${vm.loans.length})',
              selected: _loanQuotaMode == 0,
              compact: true,
              color: _accent,
              onTap: () => setState(() => _loanQuotaMode = 0),
            ),
            const SizedBox(width: 8),
            OfficePillChip(
              label: 'Jatah Cuti ${nowWib().year}',
              selected: _loanQuotaMode == 1,
              compact: true,
              color: const Color(0xFF0284C7),
              onTap: () => setState(() => _loanQuotaMode = 1),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_loanQuotaMode == 0) ...[
          if (vm.loans.isEmpty)
            OfficeCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Belum ada catatan pinjaman karyawan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ),
            )
          else
            for (final l in vm.loans) ...[
              OfficeCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        OfficeSquircleIcon(
                          icon: Icons.account_balance_wallet_rounded,
                          color: l.isPendingDisbursement
                              ? const Color(0xFF7C3AED)
                              : (l.remaining <= 0 ? const Color(0xFF15803D) : _accent),
                          size: 38,
                          iconSize: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l.employeeName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                              Text('${formatDateStrId(l.loanDate)} • ${l.note}', style: TextStyle(fontSize: 11.2, color: muted)),
                            ],
                          ),
                        ),
                        OfficeStatusBadge(
                          label: l.remaining <= 0 && !l.isPendingDisbursement ? 'LUNAS' : l.status,
                          color: l.isPendingDisbursement
                              ? const Color(0xFF7C3AED)
                              : (l.remaining <= 0 ? const Color(0xFF15803D) : _accent),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: _miniStat('Total', formatRupiah(l.totalAmount), muted)),
                        Expanded(child: _miniStat('Terbayar', formatRupiah(l.paidAmount), const Color(0xFF15803D))),
                        Expanded(child: _miniStat('Sisa', formatRupiah(l.remaining), l.remaining > 0 ? NfColors.danger : const Color(0xFF15803D))),
                      ],
                    ),
                    if (l.monthlyInstallment > 0 || l.transferRef.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (l.monthlyInstallment > 0)
                            OfficeStatusBadge(
                              label: 'Cicilan: ${formatRupiah(l.monthlyInstallment)}/bln',
                              color: const Color(0xFF0284C7),
                              compact: true,
                            ),
                          if (l.transferRef.isNotEmpty)
                            OfficeStatusBadge(
                              label: 'Ref: ${l.transferRef}',
                              color: const Color(0xFF15803D),
                              compact: true,
                            ),
                        ],
                      ),
                    ],
                    if (l.isPendingDisbursement && !vm.canManageFinance) ...[
                      const SizedBox(height: 8),
                      const OfficeStatusBadge(
                        label: 'Menunggu ACC & Pencairan Bendahara',
                        icon: Icons.hourglass_top_rounded,
                        color: Color(0xFF7C3AED),
                        compact: true,
                      ),
                    ],
                    if (l.isPendingDisbursement && vm.canManageFinance) ...[
                      const SizedBox(height: 10),
                      OfficeGradientButton(
                        label: 'ACC & Cairkan Sekarang',
                        icon: Icons.send_rounded,
                        colors: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                        height: 40,
                        onTap: () async {
                          final ref = await showOfficeInputSheet(
                            context,
                            title: 'ACC & Cairkan Pinjaman',
                            subtitle: '${l.employeeName} • ${formatRupiah(l.totalAmount)}',
                            labelText: 'No. Referensi Transfer / Keterangan',
                            initialValue: 'Transfer Bank',
                            confirmLabel: 'Cairkan & Catat Kas',
                            color: const Color(0xFF7C3AED),
                          );
                          if (ref == null || !context.mounted) return;
                          try {
                            await vm.approveAndDisburseQueueItem(
                              OfficeApprovalQueueItem(
                                kind: 'loan',
                                refId: l.id,
                                title: l.employeeName,
                                subtitle: l.note,
                                amount: l.totalAmount,
                                empName: l.employeeName,
                              ),
                              transferRef: ref,
                            );
                            if (context.mounted) {
                              OfficeToast.show(context, 'Pinjaman ${l.employeeName} berhasil dicairkan!', isSuccess: true);
                            }
                          } catch (e) {
                            if (context.mounted) OfficeToast.show(context, '$e', isError: true);
                          }
                        },
                      ),
                    ] else if (!l.isPendingDisbursement && l.remaining > 0) ...[
                      const SizedBox(height: 10),
                      OfficeGradientButton(
                        label: '+ Catat Cicilan',
                        icon: Icons.payments_rounded,
                        colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                        height: 40,
                        onTap: () => showPayLoanInstallmentSheet(context, vm: vm, loan: l),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ] else ...[
          // JATAH CUTI TAHUNAN (Terpakai dihitung dinamis dari pengajuan Cuti Disetujui tahun berjalan!)
          for (final emp in vm.activeScheduleEmployees) ...[
            Builder(
              builder: (_) {
                final y = nowWib().year;
                final hit = vm.leaveQuotas
                    .where((q) => q.year == y && (q.employeeId == emp.id || q.employeeName == emp.name))
                    .toList();
                final quota = hit.isNotEmpty ? hit.first.annualQuota : 12;
                final storedUsed = hit.isNotEmpty ? hit.first.usedDays : 0;
                final used = vm.computeUsedLeaveDays(emp, y, storedUsedDays: storedUsed);
                final rem = (quota - used).clamp(0, quota);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OfficeCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const OfficeSquircleIcon(icon: Icons.beach_access_rounded, color: Color(0xFF0284C7), size: 38, iconSize: 19),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(emp.name, style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                              Text('Kuota: $quota hr • Terpakai: $used hr • Sisa: $rem hr', style: TextStyle(fontSize: 11.4, color: muted)),
                            ],
                          ),
                        ),
                        if (vm.canManageHr)
                          OutlinedButton(
                            onPressed: () => showSetLeaveQuotaSheet(context, vm: vm, initialEmployee: emp),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: const Text('Atur', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.8)),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ],
    );
  }

  Widget _miniStat(String label, String val, Color col) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
          Text(val, style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: col)),
        ],
      );

  // =========================================================================
  // SUB-TAB 5: PENGUMUMAN TIM (+ BROADCAST PUSH)
  // =========================================================================
  Widget _buildAnnouncementsPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Pengumuman Tim',
          badge: '${vm.announcements.where((a) => a.active).length} Aktif',
          subtitle: 'Langsung tampil di beranda NutriFresh Staff + Push Notification otomatis',
          color: _accent,
          trailing: vm.canManageHr
              ? OfficePillChip(
                  label: '+ Buat',
                  icon: Icons.add_rounded,
                  selected: true,
                  compact: true,
                  color: _accent,
                  onTap: () => showAddAnnouncementSheet(context, vm: vm),
                )
              : null,
        ),
        const SizedBox(height: 12),
        if (vm.announcements.isEmpty)
          OfficeCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Belum ada pengumuman tim. Tekan "+ Buat" untuk mengirim pengumuman broadcast.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.4, color: muted),
              ),
            ),
          )
        else
          for (final a in vm.announcements) ...[
            Opacity(
              opacity: a.active ? 1.0 : 0.62,
              child: OfficeCard(
                padding: const EdgeInsets.all(14),
                borderColor: a.priority == 'urgent' ? NfColors.danger.withValues(alpha: 0.35) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        OfficeStatusBadge(
                          label: a.priority == 'urgent' ? 'PENTING' : 'INFO',
                          color: a.priority == 'urgent' ? NfColors.danger : const Color(0xFF0284C7),
                          compact: true,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(a.title, style: const TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(a.body, style: TextStyle(fontSize: 12.4, color: muted, height: 1.4)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          '${a.createdBy.isNotEmpty ? a.createdBy : "Office"} • ${formatDateStrId(a.createdAt)}',
                          style: TextStyle(fontSize: 10.6, color: muted),
                        ),
                        const Spacer(),
                        if (vm.canManageHr) ...[
                          OfficePillChip(
                            label: a.active ? 'Aktif' : 'Arsip',
                            selected: a.active,
                            compact: true,
                            color: const Color(0xFF15803D),
                            onTap: () async {
                              try {
                                await vm.toggleAnnouncement(a);
                                if (context.mounted) {
                                  OfficeToast.show(context, a.active ? 'Pengumuman diarsipkan.' : 'Pengumuman diaktifkan kembali.', isSuccess: true);
                                }
                              } catch (e) {
                                if (context.mounted) OfficeToast.show(context, '$e', isError: true);
                              }
                            },
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: () async {
                              final ok = await showOfficeConfirmSheet(
                                context,
                                title: 'Hapus Pengumuman?',
                                message: 'Pengumuman "${a.title}" akan dihapus dari aplikasi Staff.',
                                confirmLabel: 'Hapus',
                                icon: Icons.delete_outline_rounded,
                                color: NfColors.danger,
                              );
                              if (!ok) return;
                              try {
                                await vm.deleteAnnouncement(a.id);
                                if (context.mounted) OfficeToast.show(context, 'Pengumuman dihapus.', isSuccess: true);
                              } catch (e) {
                                if (context.mounted) OfficeToast.show(context, '$e', isError: true);
                              }
                            },
                            icon: const Icon(Icons.delete_outline_rounded, size: 19, color: NfColors.danger),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  // =========================================================================
  // SUB-TAB 6: DATA MASTER KARYAWAN
  // =========================================================================
  Widget _buildMasterEmployeesPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final branches = <String>{'Semua', ...vm.employees.map((e) => e.branch).where((b) => b.isNotEmpty)}.toList();
    final q = _empSearch.trim().toLowerCase();

    final list = vm.employees.where((e) {
      if (_empBranchFilter != 'Semua' && e.branch != _empBranchFilter) return false;
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.email.toLowerCase().contains(q) ||
          e.phone.toLowerCase().contains(q) ||
          e.role.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeSectionHeader(
          title: 'Data Master Karyawan',
          badge: '${list.length} akun',
          subtitle: 'Multi-jabatan, status Tetap/Magang & PIN terenkripsi server',
          color: _accent,
          trailing: vm.canManageHr
              ? OfficePillChip(
                  label: '+ Tambah',
                  icon: Icons.person_add_rounded,
                  selected: true,
                  compact: true,
                  color: _accent,
                  onTap: () => showMasterEmployeeSheet(context, vm: vm),
                )
              : null,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _empSearchCtrl,
          onChanged: (v) => setState(() => _empSearch = v),
          decoration: InputDecoration(
            hintText: 'Cari nama, Gmail, WA, atau jabatan...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _empSearch.isNotEmpty
                ? IconButton(
                    tooltip: 'Hapus pencarian',
                    onPressed: () {
                      _empSearchCtrl.clear();
                      setState(() => _empSearch = '');
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final b in branches) ...[
                OfficePillChip(
                  label: b,
                  selected: _empBranchFilter == b,
                  compact: true,
                  color: _accent,
                  onTap: () => setState(() => _empBranchFilter = b),
                ),
                const SizedBox(width: 7),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < list.length; i++) ...[
          NfStaggeredEntrance(
            index: i,
            child: Opacity(
              opacity: list[i].isActive ? 1.0 : 0.62,
              child: OfficeCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        OfficeSquircleIcon(
                          icon: list[i].isIntern ? Icons.school_rounded : Icons.person_rounded,
                          color: list[i].isActive ? const Color(0xFF0F766E) : const Color(0xFF64748B),
                          size: 40,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      list[i].name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  if (list[i].isIntern) ...[
                                    const SizedBox(width: 6),
                                    const OfficeStatusBadge(label: 'MAGANG', color: Color(0xFF0284C7), compact: true),
                                  ],
                                ],
                              ),
                              Text(list[i].email, style: const TextStyle(fontSize: 11.4, color: Color(0xFF0284C7), fontWeight: FontWeight.w700)),
                              Text(
                                'WA: ${list[i].phone} • ${list[i].branch}${list[i].joinDate.isNotEmpty ? " • Mulai ${formatDateStrId(list[i].joinDate)}" : ""}',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                              if (list[i].address.isNotEmpty)
                                Text(
                                  list[i].address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10.6, color: muted),
                                ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: vm.canManageHr
                              ? () async {
                                  try {
                                    await vm.toggleEmployeeStatus(list[i]);
                                    if (context.mounted) {
                                      OfficeToast.show(
                                        context,
                                        'Status ${list[i].name} diubah ke ${list[i].isActive ? "Non-Aktif" : "Aktif"}.',
                                        isSuccess: true,
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) OfficeToast.show(context, '$e', isError: true);
                                  }
                                }
                              : null,
                          child: OfficeStatusBadge(
                            label: list[i].isActive ? 'Aktif' : 'Non-Aktif',
                            color: list[i].isActive ? const Color(0xFF15803D) : const Color(0xFF64748B),
                            compact: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final rn in list[i].roles)
                          OfficeStatusBadge(label: rn, color: const Color(0xFF0F766E), compact: true),
                        const OfficeStatusBadge(
                          label: 'PIN Terenkripsi',
                          icon: Icons.shield_rounded,
                          color: Color(0xFF15803D),
                          compact: true,
                        ),
                      ],
                    ),
                    if (vm.canManageHr) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => showMasterEmployeeSheet(context, vm: vm, editing: list[i]),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.edit_rounded, size: 15),
                              label: const Text('Edit & PIN', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                          if (vm.isStrictOwner) ...[
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () async {
                                final ok = await showOfficeConfirmSheet(
                                  context,
                                  title: 'Hapus Karyawan?',
                                  message: 'Hapus permanen "${list[i].name}" (${list[i].email}) dari database karyawan?',
                                  confirmLabel: 'Hapus Permanen',
                                  icon: Icons.delete_forever_rounded,
                                  color: NfColors.danger,
                                );
                                if (ok) {
                                  try {
                                    await vm.deleteMasterEmployee(list[i]);
                                    if (context.mounted) {
                                      OfficeToast.show(context, '${list[i].name} dihapus dari database.', isSuccess: true);
                                    }
                                  } catch (e) {
                                    if (context.mounted) OfficeToast.show(context, '$e', isError: true);
                                  }
                                }
                              },
                              icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
