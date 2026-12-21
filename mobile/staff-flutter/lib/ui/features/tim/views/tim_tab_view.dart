import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Tab 5 (Khusus Owner & Kepala Toko):
/// 4 Sub-Tab lengkap: `Jadwal` (Grid Mingguan Sen–Min), `ACC Tim`, `Lembur` (Retroaktif), & `Pantau` (Kehadiran Hari Ini).
class TimTabView extends StatefulWidget {
  const TimTabView({super.key, required this.vm});
  final StaffViewModel vm;

  @override
  State<TimTabView> createState() => _TimTabViewState();
}

class _TimTabViewState extends State<TimTabView> {
  int _sub = 0; // 0=Jadwal, 1=ACC Tim, 2=Lembur, 3=Pantau
  int _weekOffset = 0;
  final Map<String, String> _draftShifts = {}; // key: "empId|YYYY-MM-DD"
  bool _savingSchedule = false;

  // ACC Tim editable overtime hours per request ID
  final Map<String, TextEditingController> _otReviewCtrls = {};
  String? _reviewingId;

  // Retroactive overtime form
  String? _retroEmpId;
  String _retroDate = todayWibYmd();
  final _retroHoursCtrl = TextEditingController(text: '2');
  final _retroNoteCtrl = TextEditingController();
  bool _savingRetro = false;

  static const _cycleShifts = ['', 'Shift 1', 'Shift 2', 'Full Day', 'Libur'];

  @override
  void dispose() {
    for (final c in _otReviewCtrls.values) {
      c.dispose();
    }
    _retroHoursCtrl.dispose();
    _retroNoteCtrl.dispose();
    super.dispose();
  }

  DateTime get _mondayOfSelectedWeek {
    final w = nowWib();
    final today = DateTime(w.year, w.month, w.day);
    final mon = today.subtract(Duration(days: today.weekday - 1));
    return mon.add(Duration(days: _weekOffset * 7));
  }

  List<DateTime> get _weekDays =>
      List.generate(7, (i) => _mondayOfSelectedWeek.add(Duration(days: i)));

  String _savedShiftFor(StaffEmployee emp, String ymd) {
    for (final s in widget.vm.schedules) {
      if (s.date == ymd &&
          (s.employeeId == emp.id ||
              s.employeeName.toLowerCase() == emp.name.toLowerCase())) {
        return s.shiftName;
      }
    }
    return '';
  }

  String _effectiveShiftFor(StaffEmployee emp, String ymd) {
    final k = '${emp.id}|$ymd';
    return _draftShifts.containsKey(k) ? _draftShifts[k]! : _savedShiftFor(emp, ymd);
  }

  void _cycleCell(StaffEmployee emp, String ymd) {
    NfMotion.tap();
    final cur = _effectiveShiftFor(emp, ymd);
    final idx = _cycleShifts.indexOf(cur);
    final next = _cycleShifts[(idx + 1) % _cycleShifts.length];
    final k = '${emp.id}|$ymd';
    final saved = _savedShiftFor(emp, ymd);
    setState(() {
      if (next == saved) {
        _draftShifts.remove(k);
      } else {
        _draftShifts[k] = next;
      }
    });
  }

  void _copyPreviousWeek(List<StaffEmployee> emps) {
    NfMotion.tap();
    final days = _weekDays;
    var copied = 0;
    setState(() {
      for (final emp in emps) {
        for (final d in days) {
          final prevYmd = formatYmd(d.subtract(const Duration(days: 7)));
          final prevShift = _savedShiftFor(emp, prevYmd);
          if (prevShift.isEmpty) continue;
          final low = prevShift.toLowerCase();
          if (low == 'cuti' || low == 'izin' || low == 'sakit') continue;
          final curYmd = formatYmd(d);
          final saved = _savedShiftFor(emp, curYmd);
          final k = '${emp.id}|$curYmd';
          if (prevShift != saved) {
            _draftShifts[k] = prevShift;
            copied++;
          }
        }
      }
    });
    NfToast.show(
      context,
      copied > 0
          ? '$copied jadwal disalin dari minggu lalu. Tekan Simpan untuk menerapkan.'
          : 'Tidak ada perubahan baru dari minggu lalu.',
    );
  }

  Future<void> _copyScheduleToWa(List<StaffEmployee> emps) async {
    NfMotion.tap();
    final days = _weekDays;
    final buf = StringBuffer()
      ..writeln('*JADWAL SHIFT NUTRIFRESH*')
      ..writeln('${formatYmdLongId(formatYmd(days.first))} – ${formatYmdLongId(formatYmd(days.last))}')
      ..writeln();
    for (final d in days) {
      final ymd = formatYmd(d);
      buf.writeln('*${formatYmdLongId(ymd)}*');
      for (final emp in emps) {
        final sh = _effectiveShiftFor(emp, ymd);
        if (sh.isNotEmpty) buf.writeln('• ${emp.name}: $sh');
      }
      buf.writeln();
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (mounted) NfToast.show(context, 'Teks jadwal WA berhasil disalin ke clipboard!');
  }

  Future<void> _saveDraftSchedule(List<StaffEmployee> emps) async {
    if (_draftShifts.isEmpty || _savingSchedule) return;
    NfMotion.tap();
    setState(() => _savingSchedule = true);
    try {
      final empById = {for (final e in emps) e.id: e};
      final changes = <Map<String, dynamic>>[];
      for (final entry in _draftShifts.entries) {
        final parts = entry.key.split('|');
        if (parts.length != 2) continue;
        final emp = empById[parts[0]];
        if (emp == null) continue;
        final ymd = parts[1];
        final alnum = emp.id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
        final id = 'SCH-$ymd-${alnum.isEmpty ? 'EMP' : alnum}';
        if (entry.value.isEmpty) {
          changes.add({'op': 'delete', 'id': id, 'date': ymd, 'employeeId': emp.id});
        } else {
          changes.add({
            'op': 'upsert',
            'id': id,
            'date': ymd,
            'employeeId': emp.id,
            'employeeName': emp.name,
            'branch': emp.branch,
            'shiftName': entry.value,
            'note': '',
          });
        }
      }
      await widget.vm.leadSaveScheduleBatch(changes);
      if (mounted) {
        setState(() => _draftShifts.clear());
        NfToast.show(context, '${changes.length} perubahan jadwal shift berhasil disimpan!');
      }
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal simpan jadwal: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingSchedule = false);
    }
  }

  AttendanceRecord? _findAttendanceFor(String empId, String empName, String date) {
    for (final a in widget.vm.attendance) {
      if (a.dateStr == date &&
          (a.employeeId == empId ||
              a.employeeName.toLowerCase() == empName.toLowerCase())) {
        return a;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final cardBg = isDark ? NfColors.cardDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final emps = vm.teamEmployees;

    return NfFruitPullRefresh(
      color: StaffTabMood.tim.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 118),
        children: [
          // Header Cabang (Owner bisa pilih cabang)
          NfStaggeredEntrance(
            index: 0,
            child: Row(
              children: [
                Expanded(
                  child: StaffSectionHeader(
                    title: vm.effectiveTeamBranch == 'ALL'
                        ? 'Tim Semua Cabang'
                        : 'Tim ${vm.effectiveTeamBranch}',
                    subtitle:
                        '${emps.length} personel aktif • ${vm.pendingTeamApprovalCount} ajuan menunggu ACC',
                    color: StaffTabMood.tim.accent,
                  ),
                ),
                if (vm.isOwner)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: StaffTabMood.tim.accent.withValues(alpha: 0.22),
                      ),
                    ),
                    child: DropdownButton<String>(
                      value: vm.teamBranchFilter,
                      underline: const SizedBox.shrink(),
                      items: [
                        const DropdownMenuItem(
                          value: 'ALL',
                          child: Text(
                            'Semua Cabang',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                        for (final b in vm.availableBranches)
                          DropdownMenuItem(
                            value: b,
                            child: Text(b, style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) vm.setTeamBranchFilter(v);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // GPU Spring Sliding Segment 4 Sub-Tab (Pengganti 4 ChoiceChip border hitam!)
          NfStaggeredEntrance(
            index: 1,
            child: NfSlidingSegment(
              options: const ['0', '1', '2', '3'],
              labels: [
                'Jadwal',
                vm.pendingTeamApprovalCount > 0
                    ? 'ACC (${vm.pendingTeamApprovalCount})'
                    : 'ACC Tim',
                'Lembur',
                'Pantau',
              ],
              selected: '$_sub',
              accentColor: StaffTabMood.tim.accent,
              height: 44,
              fontSize: 11.8,
              onSelect: (v) => setState(() => _sub = int.tryParse(v) ?? 0),
            ),
          ),
          const SizedBox(height: 14),

          AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 260)),
            switchInCurve: NfMotion.glide,
            switchOutCurve: NfMotion.exit,
            child: Column(
              key: ValueKey('tim_sub_$_sub'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _sub == 0
                  ? _buildWeeklySchedule(emps, isDark, cardBg, hairline, muted)
                  : (_sub == 1
                      ? _buildApprovals(isDark, cardBg, hairline, muted)
                      : (_sub == 2
                          ? _buildRetroOvertime(emps, cardBg, hairline, muted)
                          : _buildTodayMonitor(emps, cardBg, hairline, muted))),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildWeeklySchedule(
    List<StaffEmployee> emps,
    bool isDark,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final days = _weekDays;
    final today = todayWibYmd();
    final rangeLabel =
        '${days.first.day} ${shortMonthId(days.first.month)} – ${days.last.day} ${shortMonthId(days.last.month)}';

    return [
      StaffCard(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        borderColor: StaffTabMood.tim.accent.withValues(alpha: isDark ? 0.28 : 0.16),
        child: Column(
          children: [
            Row(
              children: [
                NfPressScale(
                  onTap: () => setState(() => _weekOffset--),
                  child: StaffSquircleIcon(
                    icon: Icons.chevron_left_rounded,
                    color: StaffTabMood.tim.accent,
                    size: 34,
                    iconSize: 20,
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      NfMotion.tap();
                      setState(() => _weekOffset = 0);
                    },
                    child: Center(
                      child: NfRollingText(
                        text: rangeLabel,
                        style: const TextStyle(
                          fontSize: 13.8,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
                NfPressScale(
                  onTap: () => setState(() => _weekOffset++),
                  child: StaffSquircleIcon(
                    icon: Icons.chevron_right_rounded,
                    color: StaffTabMood.tim.accent,
                    size: 34,
                    iconSize: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                StaffPillChip(
                  label: 'Salin Lalu',
                  icon: Icons.copy_rounded,
                  selected: false,
                  color: const Color(0xFF0284C7),
                  compact: true,
                  onTap: () => _copyPreviousWeek(emps),
                ),
                StaffPillChip(
                  label: 'Salin WA',
                  icon: Icons.chat_rounded,
                  selected: false,
                  color: const Color(0xFF16A34A),
                  compact: true,
                  onTap: () => _copyScheduleToWa(emps),
                ),
                if (_draftShifts.isNotEmpty) ...[
                  StaffPillChip(
                    label: 'Batal',
                    icon: Icons.close_rounded,
                    selected: false,
                    color: NfColors.danger,
                    compact: true,
                    onTap: () => setState(() => _draftShifts.clear()),
                  ),
                  StaffPillChip(
                    label: _savingSchedule
                        ? 'Menyimpan...'
                        : 'Simpan (${_draftShifts.length})',
                    icon: Icons.save_rounded,
                    selected: true,
                    color: StaffTabMood.tim.accent,
                    compact: true,
                    onTap: _savingSchedule
                        ? () {}
                        : () => _saveDraftSchedule(emps),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: hairline),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 8,
            horizontalMargin: 12,
            headingRowHeight: 46,
            dataRowMinHeight: 46,
            dataRowMaxHeight: 50,
            columns: [
              const DataColumn(
                label: Text('Karyawan', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
              ),
              for (final d in days)
                DataColumn(
                  label: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: formatYmd(d) == today
                          ? StaffTabMood.tim.accent.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(shortDayId(d.weekday), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                        Text('${d.day}', style: TextStyle(fontSize: 10, color: muted)),
                      ],
                    ),
                  ),
                ),
            ],
            rows: [
              for (final emp in emps)
                DataRow(
                  cells: [
                    DataCell(
                      SizedBox(
                        width: 104,
                        child: Text(
                          emp.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    for (final d in days)
                      DataCell(
                        Builder(builder: (_) {
                          final ymd = formatYmd(d);
                          final sh = _effectiveShiftFor(emp, ymd);
                          final dirty = _draftShifts.containsKey('${emp.id}|$ymd');
                          return GestureDetector(
                            onTap: () => _cycleCell(emp, ymd),
                            child: Container(
                              width: 54,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _shiftCellColor(sh).withValues(alpha: sh.isEmpty ? 0.06 : 0.16),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: dirty
                                      ? const Color(0xFFF59E0B)
                                      : _shiftCellColor(sh).withValues(alpha: 0.35),
                                  width: dirty ? 1.8 : 1,
                                ),
                              ),
                              child: Text(
                                _shortShiftCode(sh),
                                style: TextStyle(
                                  fontSize: 10.2,
                                  fontWeight: FontWeight.w900,
                                  color: sh.isEmpty ? muted : _shiftCellColor(sh),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Ketuk kotak hari untuk ganti: Kosong → S1 → S2 → Full → Libur. Kotak kuning = belum disimpan.',
        style: TextStyle(fontSize: 10.8, color: muted),
      ),
    ];
  }

  List<Widget> _buildApprovals(
    bool isDark,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final vm = widget.vm;
    final reqs = vm.teamReviewRequests;
    if (reqs.isEmpty) {
      return [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hairline),
          ),
          child: Center(child: Text('Belum ada pengajuan tim.', style: TextStyle(color: muted))),
        ),
      ];
    }

    return [
      for (final r in reqs)
        Builder(builder: (_) {
          final isSelf = vm.isMyRecord(empId: r.employeeId, empName: r.empName);
          final canReview = r.isPending && (vm.isOwner || !isSelf);
          final att = r.type.toLowerCase() == 'lembur'
              ? _findAttendanceFor(r.employeeId, r.empName, r.date)
              : null;
          final otCtrl = r.type.toLowerCase() == 'lembur'
              ? _otReviewCtrls.putIfAbsent(
                  r.id,
                  () => TextEditingController(text: r.hours.toStringAsFixed(1)),
                )
              : null;

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: r.isPending
                    ? StaffTabMood.tim.accent.withValues(alpha: 0.45)
                    : hairline,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${r.empName} • ${r.type}',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                    Text(
                      r.status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: r.isApproved
                            ? const Color(0xFF15803D)
                            : (r.isRejected ? NfColors.danger : const Color(0xFFD97706)),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${formatYmdLongId(r.date)}${r.durationLabel.isNotEmpty ? ' • ${r.durationLabel}' : ''}',
                  style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                ),
                if (r.swapWithEmpName.isNotEmpty)
                  Text(
                    'Tukar shift dengan: ${r.swapWithEmpName}',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF2563EB)),
                  ),
                if (r.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(r.note, style: const TextStyle(fontSize: 12)),
                  ),
                if (att != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Log GPS: Masuk ${formatIsoTimeWib(att.clockInTime)} – ${att.hasClockedOut ? formatIsoTimeWib(att.clockOutTime) : 'Belum Pulang'}',
                      style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFF0F766E)),
                    ),
                  ),
                if (canReview && otCtrl != null) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: 170,
                    child: TextField(
                      controller: otCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Jam Lembur Disetujui',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
                if (r.isPending && !canReview)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '🔒 Pengajuan milik sendiri hanya dapat disetujui Owner/HRD.',
                      style: TextStyle(fontSize: 11, color: muted, fontStyle: FontStyle.italic),
                    ),
                  ),
                if (canReview) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _reviewingId == r.id
                              ? null
                              : () async {
                                  NfMotion.tap();
                                  setState(() => _reviewingId = r.id);
                                  try {
                                    final hrs = otCtrl != null
                                        ? double.tryParse(otCtrl.text.replaceAll(',', '.'))
                                        : null;
                                    await vm.leadReviewRequest(
                                      requestId: r.id,
                                      status: 'Disetujui',
                                      approvedHours: hrs,
                                    );
                                    if (mounted) NfToast.show(context, 'Pengajuan ${r.empName} disetujui!');
                                  } catch (e) {
                                    if (mounted) NfToast.show(context, '$e', isError: true);
                                  } finally {
                                    if (mounted) setState(() => _reviewingId = null);
                                  }
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('✓ Setujui', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _reviewingId == r.id
                              ? null
                              : () async {
                                  NfMotion.tap();
                                  setState(() => _reviewingId = r.id);
                                  try {
                                    await vm.leadReviewRequest(
                                      requestId: r.id,
                                      status: 'Ditolak',
                                    );
                                    if (mounted) NfToast.show(context, 'Pengajuan ${r.empName} ditolak.');
                                  } catch (e) {
                                    if (mounted) NfToast.show(context, '$e', isError: true);
                                  } finally {
                                    if (mounted) setState(() => _reviewingId = null);
                                  }
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NfColors.danger,
                            side: const BorderSide(color: NfColors.danger),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('✕ Tolak', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        }),
    ];
  }

  List<Widget> _buildRetroOvertime(
    List<StaffEmployee> emps,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final vm = widget.vm;
    final candidates = emps
        .where((e) => vm.isOwner || !vm.isMyRecord(empId: e.id, empName: e.name))
        .toList(growable: false);
    final selected = candidates
        .cast<StaffEmployee?>()
        .firstWhere((e) => e?.id == _retroEmpId, orElse: () => null);
    final attHint = selected != null
        ? _findAttendanceFor(selected.id, selected.name, _retroDate)
        : null;

    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Input Lembur Staf (Langsung Disetujui)', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: selected?.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Pilih Karyawan Cabang *',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              items: [
                for (final e in candidates)
                  DropdownMenuItem(value: e.id, child: Text('${e.name} (${e.role})')),
              ],
              onChanged: (v) => setState(() => _retroEmpId = v),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final p = await showDatePicker(
                        context: context,
                        initialDate: DateTime.tryParse(_retroDate) ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2030),
                      );
                      if (p != null && mounted) setState(() => _retroDate = formatYmd(p));
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.calendar_today_rounded, size: 16),
                    label: Text(formatYmdLongId(_retroDate), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 105,
                  child: TextField(
                    controller: _retroHoursCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Jam *',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ],
            ),
            if (selected != null) ...[
              const SizedBox(height: 8),
              Text(
                attHint != null
                    ? '📍 Log GPS ${selected.name}: Masuk ${formatIsoTimeWib(attHint.clockInTime)} – ${attHint.hasClockedOut ? formatIsoTimeWib(attHint.clockOutTime) : 'Bertugas'}'
                    : 'ℹ️ Belum ada catatan absen GPS untuk ${selected.name} pada $_retroDate.',
                style: TextStyle(fontSize: 11.2, color: attHint != null ? const Color(0xFF0F766E) : muted, fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _retroNoteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Alasan / Pekerjaan Lembur *',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _savingRetro
                  ? null
                  : () async {
                      if (selected == null) {
                        NfToast.show(context, 'Pilih karyawan terlebih dahulu.', isError: true);
                        return;
                      }
                      final hrs = (double.tryParse(_retroHoursCtrl.text.replaceAll(',', '.')) ?? 0)
                          .clamp(0.5, 16.0);
                      final note = _retroNoteCtrl.text.trim();
                      if (note.isEmpty) {
                        NfToast.show(context, 'Isi alasan / pekerjaan lembur.', isError: true);
                        return;
                      }
                      NfMotion.tap();
                      setState(() => _savingRetro = true);
                      try {
                        await vm.leadAddOvertime(
                          employeeId: selected.id,
                          employeeName: selected.name,
                          date: _retroDate,
                          hours: hrs,
                          note: note,
                        );
                        if (mounted) {
                          _retroNoteCtrl.clear();
                          NfToast.show(context, 'Lembur ${selected.name} ($hrs jam) tersimpan & disetujui!');
                        }
                      } catch (e) {
                        if (mounted) NfToast.show(context, '$e', isError: true);
                      } finally {
                        if (mounted) setState(() => _savingRetro = false);
                      }
                    },
              style: FilledButton.styleFrom(
                backgroundColor: StaffTabMood.tim.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
              ),
              icon: const Icon(Icons.check_circle_rounded, size: 18),
              label: Text(
                _savingRetro ? 'Menyimpan...' : 'Simpan & Setujui Lembur Staf',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildTodayMonitor(
    List<StaffEmployee> emps,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final today = todayWibYmd();
    var present = 0;
    var absent = 0;
    var offOrLeave = 0;

    final rows = <({StaffEmployee emp, AttendanceRecord? att, String sched})>[];
    for (final e in emps) {
      final att = _findAttendanceFor(e.id, e.name, today);
      final sched = _savedShiftFor(e, today);
      final low = sched.toLowerCase();
      final isOff = low == 'libur' || low == 'cuti' || low == 'izin' || low == 'sakit';
      if (att != null) {
        present++;
      } else if (isOff) {
        offOrLeave++;
      } else if (sched.isNotEmpty) {
        absent++;
      }
      rows.add((emp: e, att: att, sched: sched));
    }

    return [
      Row(
        children: [
          Expanded(child: _MonKpi('Sudah Masuk', '$present', const Color(0xFF15803D), cardBg, hairline)),
          const SizedBox(width: 8),
          Expanded(child: _MonKpi('Belum Absen', '$absent', NfColors.danger, cardBg, hairline)),
          const SizedBox(width: 8),
          Expanded(child: _MonKpi('Libur / Izin', '$offOrLeave', const Color(0xFF64748B), cardBg, hairline)),
        ],
      ),
      const SizedBox(height: 12),
      for (final row in rows)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.emp.name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                    Text(
                      '${formatStaffRoles(row.emp.role)}${row.sched.isNotEmpty ? ' • Jadwal: ${row.sched}' : ''}',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    if (row.att?.note.isNotEmpty == true && row.att!.note != '-')
                      Text(
                        'Catatan: ${row.att!.note}',
                        style: TextStyle(fontSize: 10.8, color: muted, fontStyle: FontStyle.italic),
                      ),
                  ],
                ),
              ),
              Builder(builder: (_) {
                final att = row.att;
                if (att != null) {
                  final c = att.isLate ? const Color(0xFFD97706) : const Color(0xFF15803D);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${formatIsoTimeWib(att.clockInTime)} – ${att.hasClockedOut ? formatIsoTimeWib(att.clockOutTime) : 'Tugas'}',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: c),
                    ),
                  );
                }
                final low = row.sched.toLowerCase();
                final isOff = low == 'libur' || low == 'cuti' || low == 'izin' || low == 'sakit';
                final c = isOff ? const Color(0xFF64748B) : NfColors.danger;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    isOff ? row.sched : 'Belum Absen',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: c),
                  ),
                );
              }),
            ],
          ),
        ),
    ];
  }

  static Color _shiftCellColor(String sh) {
    final l = sh.toLowerCase();
    if (l.contains('1') || l.contains('pagi')) return const Color(0xFF0F766E);
    if (l.contains('2') || l.contains('siang')) return const Color(0xFF2563EB);
    if (l.contains('full')) return const Color(0xFF7C3AED);
    if (l == 'libur') return const Color(0xFF64748B);
    if (l.isNotEmpty) return const Color(0xFFEA580C);
    return const Color(0xFF94A3B8);
  }

  static String _shortShiftCode(String sh) {
    if (sh.isEmpty) return '—';
    if (sh == 'Shift 1') return 'S1';
    if (sh == 'Shift 2') return 'S2';
    if (sh == 'Full Day') return 'Full';
    if (sh == 'Magang Pagi') return 'MP';
    if (sh == 'Magang Siang') return 'MS';
    return sh.length > 5 ? sh.substring(0, 5) : sh;
  }
}

class _MonKpi extends StatelessWidget {
  const _MonKpi(this.label, this.val, this.color, this.bg, this.border);
  final String label;
  final String val;
  final Color color;
  final Color bg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final icon = label.toLowerCase().contains('hadir')
        ? Icons.verified_rounded
        : (label.toLowerCase().contains('telat')
            ? Icons.schedule_rounded
            : Icons.person_off_rounded);
    return StaffKpiTile(
      label: label,
      value: val,
      icon: icon,
      color: color,
    );
  }
}
