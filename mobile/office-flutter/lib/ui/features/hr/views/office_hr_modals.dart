import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/office_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';

/// 1. Lightbox Foto Bukti Absensi (Zoomable InteractiveViewer + smooth crossfade).
Future<void> showAttendancePhotoLightbox(
  BuildContext context, {
  required String imageUrl,
  required String title,
  String subtitle = '',
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF0B1410),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
            child: Row(
              children: [
                const OfficeSquircleIcon(
                  icon: Icons.photo_camera_rounded,
                  color: Color(0xFF38BDF8),
                  size: 38,
                  iconSize: 19,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w900),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.4),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ],
            ),
          ),
          SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.62,
            width: double.infinity,
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Center(
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  frameBuilder: (c, child, frame, wasSync) {
                    if (wasSync) return child;
                    return AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: NfMotion.d(const Duration(milliseconds: 280)),
                      curve: NfMotion.glide,
                      child: child,
                    );
                  },
                  loadingBuilder: (c, child, progress) {
                    if (progress == null) return child;
                    return const Center(child: NfFruitMorphLoader(size: 40));
                  },
                  errorBuilder: (_, __, ___) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.broken_image_rounded, size: 48, color: Colors.white.withValues(alpha: 0.45)),
                      const SizedBox(height: 8),
                      Text(
                        'Foto bukti absensi gagal dimuat.',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
            child: Text(
              'Cubit layar (pinch) untuk memperbesar foto bukti kehadiran GPS.',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.56), fontSize: 11),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 2. Sheet Atur Jadwal Shift Khusus / Catatan (Shift 1/2, Magang Pagi/Siang, Full Day, Libur, Cuti/Izin/Sakit).
Future<void> showCustomScheduleSheet(
  BuildContext context, {
  required OfficeViewModel vm,
  OfficeEmployee? initialEmployee,
  String? initialDate,
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _CustomScheduleSheet(
      vm: vm,
      initialEmployee: initialEmployee,
      initialDate: initialDate,
    ),
  );
}

class _CustomScheduleSheet extends StatefulWidget {
  const _CustomScheduleSheet({
    required this.vm,
    this.initialEmployee,
    this.initialDate,
  });

  final OfficeViewModel vm;
  final OfficeEmployee? initialEmployee;
  final String? initialDate;

  @override
  State<_CustomScheduleSheet> createState() => _CustomScheduleSheetState();
}

class _CustomScheduleSheetState extends State<_CustomScheduleSheet> {
  static const List<String> _shiftOptions = [
    'Shift 1',
    'Shift 2',
    'Full Day',
    'Magang Pagi',
    'Magang Siang',
    'Libur',
    'Cuti',
    'Izin',
    'Sakit',
  ];

  late List<OfficeEmployee> _emps;
  OfficeEmployee? _selectedEmp;
  late String _dateStr;
  String _shiftName = 'Shift 1';
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  bool _hasExisting = false;

  @override
  void initState() {
    super.initState();
    _emps = widget.vm.activeScheduleEmployees;
    _selectedEmp = widget.initialEmployee ?? (_emps.isNotEmpty ? _emps.first : null);
    _dateStr = widget.initialDate ?? todayStrWib();
    _loadExistingForSelection();
  }

  void _loadExistingForSelection() {
    final emp = _selectedEmp;
    if (emp == null) {
      _hasExisting = false;
      return;
    }
    final key = widget.vm.scheduleCellKey(emp.id, emp.name, _dateStr);
    final draft = widget.vm.schedDrafts[key];
    final ex = widget.vm.findScheduleFor(
      employeeId: emp.id,
      employeeName: emp.name,
      dateStr: _dateStr,
    );
    _hasExisting = ex != null || (draft?.entry != null);
    final src = draft != null ? draft.entry : ex;
    if (src != null) {
      if (_shiftOptions.contains(src.shiftName)) _shiftName = src.shiftName;
      _noteCtrl.text = src.note;
    } else {
      _noteCtrl.text = '';
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final init = DateTime.tryParse(_dateStr) ?? nowWib();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateStr =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
        _loadExistingForSelection();
      });
    }
  }

  Future<void> _submit() async {
    final emp = _selectedEmp;
    if (emp == null) {
      OfficeToast.show(context, 'Pilih karyawan terlebih dahulu.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.saveSingleSchedule(
        employee: emp,
        dateStr: _dateStr,
        shiftName: _shiftName,
        note: _noteCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(context, 'Jadwal ${emp.name} (${formatDateStrId(_dateStr)}) disimpan!', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteSchedule() async {
    final emp = _selectedEmp;
    if (emp == null) return;
    setState(() => _saving = true);
    try {
      await widget.vm.deleteSingleSchedule(employee: emp, dateStr: _dateStr);
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(context, 'Jadwal ${emp.name} (${formatDateStrId(_dateStr)}) dihapus.', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.event_note_rounded, color: Color(0xFFD97706), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Atur Shift Khusus & Catatan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Termasuk jadwal Magang Pagi/Siang, Cuti, Izin & Sakit', style: TextStyle(fontSize: 11.5, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          if (_emps.isEmpty)
            Text('Belum ada karyawan aktif.', style: TextStyle(color: muted))
          else
            DropdownButtonFormField<String>(
              value: _selectedEmp?.id,
              decoration: const InputDecoration(labelText: 'Karyawan', prefixIcon: Icon(Icons.person_rounded)),
              items: _emps
                  .map((e) => DropdownMenuItem<String>(
                        value: e.id,
                        child: Text('${e.name} (${e.branch})', overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                final hit = _emps.where((e) => e.id == v).toList();
                if (hit.isNotEmpty) {
                  setState(() {
                    _selectedEmp = hit.first;
                    _loadExistingForSelection();
                  });
                }
              },
            ),
          const SizedBox(height: 12),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(14),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Tanggal Shift',
                prefixIcon: Icon(Icons.calendar_today_rounded),
                suffixIcon: Icon(Icons.edit_calendar_rounded, size: 18),
              ),
              child: Text(formatDateStrId(_dateStr), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(height: 14),
          Text('Pilih Shift / Status', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: _shiftOptions
                .map((sn) => OfficePillChip(
                      label: sn,
                      selected: _shiftName == sn,
                      color: const Color(0xFFD97706),
                      compact: true,
                      onTap: () => setState(() => _shiftName = sn),
                    ))
                .toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Catatan (Opsional)',
              hintText: 'Mis. Gantikan kasir sore / PKL SMKN 1',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
          ),
          const SizedBox(height: 18),
          OfficeGradientButton(
            label: 'Simpan Jadwal & Notif Staff',
            icon: Icons.check_circle_rounded,
            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _emps.isEmpty ? null : _submit,
          ),
          if (_hasExisting) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _saving ? null : _deleteSchedule,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(42),
                foregroundColor: NfColors.danger,
                side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Hapus Jadwal Tanggal Ini', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }
}

/// 3. Sheet Tambah Pinjaman Karyawan (masuk Antrean ACC & Pencairan Bendahara).
Future<void> showAddLoanSheet(BuildContext context, {required OfficeViewModel vm}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _AddLoanSheet(vm: vm),
  );
}

class _AddLoanSheet extends StatefulWidget {
  const _AddLoanSheet({required this.vm});
  final OfficeViewModel vm;

  @override
  State<_AddLoanSheet> createState() => _AddLoanSheetState();
}

class _AddLoanSheetState extends State<_AddLoanSheet> {
  late List<OfficeEmployee> _emps;
  OfficeEmployee? _selectedEmp;
  final _totalCtrl = TextEditingController();
  final _instCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _emps = widget.vm.employees.where((e) => !e.isDeviceAccount && e.isActive).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (_emps.isNotEmpty) _selectedEmp = _emps.first;
  }

  @override
  void dispose() {
    _totalCtrl.dispose();
    _instCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final emp = _selectedEmp;
    if (emp == null) return;
    final total = parseFormattedInt(_totalCtrl.text);
    final inst = parseFormattedInt(_instCtrl.text);
    if (total < 10000) {
      OfficeToast.show(context, 'Nominal pinjaman minimal Rp 10.000.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.addLoanRecord(
        employee: emp,
        totalAmount: total,
        monthlyInstallment: inst,
        note: _noteCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(
        context,
        'Pinjaman ${emp.name} (${formatRupiah(total)}) dicatat & masuk Antrean Bendahara!',
        isSuccess: true,
      );
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.account_balance_wallet_rounded, color: Color(0xFFD97706), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Catat Pinjaman Karyawan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Otomatis masuk Antrean ACC & Pencairan Bendahara', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          if (_emps.isNotEmpty)
            DropdownButtonFormField<String>(
              value: _selectedEmp?.id,
              decoration: const InputDecoration(labelText: 'Karyawan', prefixIcon: Icon(Icons.person_rounded)),
              items: _emps
                  .map((e) => DropdownMenuItem<String>(value: e.id, child: Text(e.name, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) {
                final hit = _emps.where((e) => e.id == v).toList();
                if (hit.isNotEmpty) setState(() => _selectedEmp = hit.first);
              },
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _totalCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [NfThousandsInputFormatter()],
            decoration: const InputDecoration(labelText: 'Total Pinjaman (Rp)', prefixText: 'Rp '),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _instCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [NfThousandsInputFormatter()],
            decoration: const InputDecoration(labelText: 'Rencana Cicilan / Bulan (Rp)', prefixText: 'Rp '),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Keperluan / Catatan', hintText: 'Mis. Biaya pendidikan / darurat'),
          ),
          const SizedBox(height: 18),
          OfficeGradientButton(
            label: 'Simpan & Ajukan Pencairan',
            icon: Icons.send_rounded,
            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _emps.isEmpty ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// 4. Sheet Catat Cicilan Pinjaman (+ opsi catat otomatis ke Buku Kas Pelunasan Piutang).
Future<void> showPayLoanInstallmentSheet(
  BuildContext context, {
  required OfficeViewModel vm,
  required OfficeLoan loan,
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _PayLoanInstallmentSheet(vm: vm, loan: loan),
  );
}

class _PayLoanInstallmentSheet extends StatefulWidget {
  const _PayLoanInstallmentSheet({required this.vm, required this.loan});
  final OfficeViewModel vm;
  final OfficeLoan loan;

  @override
  State<_PayLoanInstallmentSheet> createState() => _PayLoanInstallmentSheetState();
}

class _PayLoanInstallmentSheetState extends State<_PayLoanInstallmentSheet> {
  late final TextEditingController _amtCtrl;
  bool _recordCash = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final def = widget.loan.monthlyInstallment > 0
        ? widget.loan.monthlyInstallment.clamp(0, widget.loan.remaining)
        : widget.loan.remaining;
    _amtCtrl = TextEditingController(text: formatIntThousands(def));
    _recordCash = widget.vm.canManageFinance;
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = parseFormattedInt(_amtCtrl.text);
    if (amt <= 0) {
      OfficeToast.show(context, 'Nominal cicilan harus lebih dari Rp 0.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.payLoanInstallment(
        widget.loan,
        amount: amt,
        recordInCashbook: _recordCash && widget.vm.canManageFinance,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(context, 'Cicilan ${formatRupiah(amt)} untuk ${widget.loan.employeeName} tercatat!', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.payments_rounded, color: Color(0xFF15803D), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Catat Cicilan • ${widget.loan.employeeName}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                    Text('Sisa pinjaman saat ini: ${formatRupiah(widget.loan.remaining)}', style: TextStyle(fontSize: 11.6, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amtCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [NfThousandsInputFormatter()],
            decoration: const InputDecoration(labelText: 'Nominal Cicilan Dibayar (Rp)', prefixText: 'Rp '),
          ),
          if (widget.vm.canManageFinance) ...[
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _recordCash,
              onChanged: (v) => setState(() => _recordCash = v),
              title: const Text('Catat Kas Masuk di Buku Kas', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
              subtitle: Text('Otomatis masuk sebagai Pelunasan Piutang Karyawan', style: TextStyle(fontSize: 11.2, color: muted)),
            ),
          ],
          const SizedBox(height: 14),
          OfficeGradientButton(
            label: 'Simpan Cicilan',
            icon: Icons.check_circle_rounded,
            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

/// 5. Sheet Atur Jatah Cuti Tahunan.
Future<void> showSetLeaveQuotaSheet(
  BuildContext context, {
  required OfficeViewModel vm,
  OfficeEmployee? initialEmployee,
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _SetLeaveQuotaSheet(vm: vm, initialEmployee: initialEmployee),
  );
}

class _SetLeaveQuotaSheet extends StatefulWidget {
  const _SetLeaveQuotaSheet({required this.vm, this.initialEmployee});
  final OfficeViewModel vm;
  final OfficeEmployee? initialEmployee;

  @override
  State<_SetLeaveQuotaSheet> createState() => _SetLeaveQuotaSheetState();
}

class _SetLeaveQuotaSheetState extends State<_SetLeaveQuotaSheet> {
  late List<OfficeEmployee> _emps;
  OfficeEmployee? _selectedEmp;
  final _daysCtrl = TextEditingController(text: '12');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _emps = widget.vm.employees.where((e) => !e.isDeviceAccount && e.isActive).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _selectedEmp = widget.initialEmployee ?? (_emps.isNotEmpty ? _emps.first : null);
    _syncExistingQuota();
  }

  void _syncExistingQuota() {
    final emp = _selectedEmp;
    if (emp == null) return;
    final y = nowWib().year;
    final hit = widget.vm.leaveQuotas.where((q) => q.year == y && (q.employeeId == emp.id || q.employeeName == emp.name)).toList();
    _daysCtrl.text = '${hit.isNotEmpty ? hit.first.annualQuota : 12}';
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final emp = _selectedEmp;
    if (emp == null) return;
    final rawDays = int.tryParse(_daysCtrl.text.trim()) ?? 12;
    final days = rawDays.clamp(0, 60);
    setState(() => _saving = true);
    try {
      await widget.vm.saveLeaveQuota(employee: emp, annualQuota: days);
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(
        context,
        rawDays > 60
            ? 'Jatah cuti ${emp.name} (${nowWib().year}) dibatasi maksimal $days hari.'
            : 'Jatah cuti ${emp.name} (${nowWib().year}) diatur ke $days hari.',
        isSuccess: true,
      );
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.beach_access_rounded, color: Color(0xFF0284C7), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Atur Jatah Cuti Tahun ${nowWib().year}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Tersinkron ke halaman Cuti di aplikasi Staff', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          if (_emps.isNotEmpty)
            DropdownButtonFormField<String>(
              value: _selectedEmp?.id,
              decoration: const InputDecoration(labelText: 'Karyawan', prefixIcon: Icon(Icons.person_rounded)),
              items: _emps
                  .map((e) => DropdownMenuItem<String>(value: e.id, child: Text(e.name, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) {
                final hit = _emps.where((e) => e.id == v).toList();
                if (hit.isNotEmpty) {
                  setState(() => _selectedEmp = hit.first);
                  _syncExistingQuota();
                }
              },
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _daysCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Kuota Cuti Tahunan', suffixText: 'Hari'),
          ),
          const SizedBox(height: 18),
          OfficeGradientButton(
            label: 'Simpan Kuota Cuti',
            icon: Icons.check_rounded,
            colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
            loading: _saving,
            onTap: _emps.isEmpty ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// 6. Sheet Buat Pengumuman Tim (+ Broadcast Push Notif ke seluruh NutriFresh Staff).
Future<void> showAddAnnouncementSheet(BuildContext context, {required OfficeViewModel vm}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _AddAnnouncementSheet(vm: vm),
  );
}

class _AddAnnouncementSheet extends StatefulWidget {
  const _AddAnnouncementSheet({required this.vm});
  final OfficeViewModel vm;

  @override
  State<_AddAnnouncementSheet> createState() => _AddAnnouncementSheetState();
}

class _AddAnnouncementSheetState extends State<_AddAnnouncementSheet> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _priority = 'info';
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_titleCtrl.text.trim().isEmpty || _bodyCtrl.text.trim().isEmpty) {
      OfficeToast.show(context, 'Judul dan isi pengumuman wajib diisi.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.addAnnouncement(
        title: _titleCtrl.text,
        body: _bodyCtrl.text,
        priority: _priority,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(context, 'Pengumuman dipublikasikan & notifikasi dikirim ke seluruh Staff!', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.campaign_rounded, color: Color(0xFFD97706), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Buat Pengumuman Tim', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Langsung broadcast Push Notification ke aplikasi Staff', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              OfficePillChip(
                label: 'Info Biasa',
                icon: Icons.info_outline_rounded,
                selected: _priority == 'info',
                color: const Color(0xFF0284C7),
                onTap: () => setState(() => _priority = 'info'),
              ),
              const SizedBox(width: 8),
              OfficePillChip(
                label: 'PENTING (Urgent)',
                icon: Icons.priority_high_rounded,
                selected: _priority == 'urgent',
                color: const Color(0xFFDC2626),
                onTap: () => setState(() => _priority = 'urgent'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Judul Pengumuman', hintText: 'Mis. Briefing Stok Lebaran'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyCtrl,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Isi Pengumuman', hintText: 'Tulis informasi lengkap untuk seluruh staf...'),
          ),
          const SizedBox(height: 18),
          OfficeGradientButton(
            label: 'Publikasikan & Kirim Push',
            icon: Icons.notifications_active_rounded,
            colors: _priority == 'urgent'
                ? const [Color(0xFFDC2626), Color(0xFFB91C1C)]
                : const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

/// 7. Sheet Tambah / Edit Data Master Karyawan (Multi-Jabatan, Tetap/Magang, Cabang, PIN Server Terenkripsi).
Future<void> showMasterEmployeeSheet(
  BuildContext context, {
  required OfficeViewModel vm,
  OfficeEmployee? editing,
}) {
  return NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (_) => _MasterEmployeeSheet(vm: vm, editing: editing),
  );
}

class _MasterEmployeeSheet extends StatefulWidget {
  const _MasterEmployeeSheet({required this.vm, this.editing});
  final OfficeViewModel vm;
  final OfficeEmployee? editing;

  @override
  State<_MasterEmployeeSheet> createState() => _MasterEmployeeSheetState();
}

class _MasterEmployeeSheetState extends State<_MasterEmployeeSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  final _pinCtrl = TextEditingController();
  late final TextEditingController _addrCtrl;
  late final TextEditingController _emgCtrl;
  late String _branch;
  late String _joinDate;
  late String _status;
  late String _empType;
  late Set<String> _pickedRoles;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _emailCtrl = TextEditingController(text: e?.email ?? '');
    _phoneCtrl = TextEditingController(text: (e != null && e.phone != '-') ? e.phone : '');
    _addrCtrl = TextEditingController(text: (e != null && e.address != '-') ? e.address : '');
    _emgCtrl = TextEditingController(text: (e != null && e.emergencyContact != '-') ? e.emergencyContact : '');
    _branch = e?.branch.isNotEmpty == true
        ? e!.branch
        : (widget.vm.allBranches.isNotEmpty ? widget.vm.allBranches.first.name : 'Cabang 1 - Cilacap Tengah');
    _joinDate = e?.joinDate.isNotEmpty == true ? e!.joinDate : todayStrWib();
    _status = e?.status == 'Non-Aktif' ? 'Non-Aktif' : 'Aktif';
    _empType = e?.isIntern == true ? 'magang' : 'tetap';
    _pickedRoles = e != null && e.roles.isNotEmpty ? Set<String>.from(e.roles) : {'Kasir & Operasional'};
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _addrCtrl.dispose();
    _emgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.vm.saveMasterEmployee(
        editId: widget.editing?.id,
        name: _nameCtrl.text,
        email: _emailCtrl.text,
        phone: _phoneCtrl.text,
        roles: _pickedRoles.toList(),
        employmentType: _empType,
        branch: _branch,
        joinDate: _joinDate,
        status: _status,
        address: _addrCtrl.text,
        emergencyContact: _emgCtrl.text,
        pin: _pinCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      OfficeToast.show(context, 'Data karyawan "${_nameCtrl.text.trim()}" berhasil disimpan!', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final allRoleNames = <String>[
      ...widget.vm.effectiveCustomRoles.map((r) => r.name),
      ..._pickedRoles.where((p) => !widget.vm.effectiveCustomRoles.any((r) => r.name.toLowerCase() == p.toLowerCase())),
    ];
    final branchNames = <String>{
      ...widget.vm.allBranches.map((b) => b.name),
      _branch,
    }.toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const OfficeSquircleIcon(icon: Icons.badge_rounded, color: Color(0xFFD97706), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.editing == null ? 'Tambah Karyawan Baru' : 'Edit Data Karyawan',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    Text('Mendukung multi-jabatan & PIN terenkripsi server', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nama Lengkap *', prefixIcon: Icon(Icons.person_outline_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email / Gmail Login Staff & Office *', prefixIcon: Icon(Icons.mail_outline_rounded)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'No. WhatsApp', prefixIcon: Icon(Icons.phone_outlined)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _pinCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  obscureText: true,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: widget.editing == null ? 'PIN Toko (4-6) *' : 'Reset PIN (Opsional)',
                    counterText: '',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Jabatan / Multi-Role *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted)),
              OfficeStatusBadge(label: '${_pickedRoles.length} dipilih', color: const Color(0xFFD97706), compact: true),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: allRoleNames.map((rn) {
              final picked = _pickedRoles.any((x) => x.toLowerCase() == rn.toLowerCase());
              return OfficePillChip(
                label: rn,
                selected: picked,
                compact: true,
                color: const Color(0xFF0F766E),
                onTap: () {
                  setState(() {
                    if (picked) {
                      _pickedRoles.removeWhere((x) => x.toLowerCase() == rn.toLowerCase());
                    } else {
                      _pickedRoles.add(rn);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _branch,
            decoration: const InputDecoration(labelText: 'Cabang Penempatan', prefixIcon: Icon(Icons.storefront_rounded)),
            items: branchNames
                .map((b) => DropdownMenuItem<String>(value: b, child: Text(b, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _branch = v);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tipe Karyawan', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        OfficePillChip(
                          label: 'Tetap',
                          selected: _empType == 'tetap',
                          compact: true,
                          color: const Color(0xFF0F766E),
                          onTap: () => setState(() => _empType = 'tetap'),
                        ),
                        OfficePillChip(
                          label: 'Magang / PKL',
                          selected: _empType == 'magang',
                          compact: true,
                          color: const Color(0xFF0284C7),
                          onTap: () => setState(() => _empType = 'magang'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Status Akun', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        OfficePillChip(
                          label: 'Aktif',
                          selected: _status == 'Aktif',
                          compact: true,
                          color: const Color(0xFF15803D),
                          onTap: () => setState(() => _status = 'Aktif'),
                        ),
                        OfficePillChip(
                          label: 'Non-Aktif',
                          selected: _status == 'Non-Aktif',
                          compact: true,
                          color: const Color(0xFF64748B),
                          onTap: () => setState(() => _status = 'Non-Aktif'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _addrCtrl,
            decoration: const InputDecoration(labelText: 'Alamat Rumah (Opsional)', prefixIcon: Icon(Icons.home_outlined)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emgCtrl,
            decoration: const InputDecoration(labelText: 'Kontak Darurat (Opsional)', prefixIcon: Icon(Icons.contact_phone_outlined)),
          ),
          const SizedBox(height: 18),
          OfficeGradientButton(
            label: widget.editing == null ? 'Daftarkan Karyawan' : 'Simpan Perubahan',
            icon: Icons.check_circle_rounded,
            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}
