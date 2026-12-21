import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Tab 3: Pengajuan HR (KPI Cuti & Kasbon, Form Cuti/Izin/Sakit/Tukar Shift/Lembur/Kasbon, & Riwayat).
class AjuanTabView extends StatefulWidget {
  const AjuanTabView({super.key, required this.vm});
  final StaffViewModel vm;

  @override
  State<AjuanTabView> createState() => _AjuanTabViewState();
}

class _AjuanTabViewState extends State<AjuanTabView> {
  String _type = 'Izin';
  String _date = todayWibYmd();
  String? _swapEmpId;
  bool _submitting = false;

  final _daysCtrl = TextEditingController(text: '1');
  final _hoursCtrl = TextEditingController(text: '2');
  final _cashCtrl = TextEditingController(text: '100000');
  final _noteCtrl = TextEditingController();

  static const _types = ['Cuti', 'Izin', 'Sakit', 'Tukar Shift', 'Lembur', 'Kasbon'];

  @override
  void dispose() {
    _daysCtrl.dispose();
    _hoursCtrl.dispose();
    _cashCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final init = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null && mounted) {
      setState(() => _date = formatYmd(picked));
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    NfMotion.tap();
    final vm = widget.vm;
    if (vm.isOfflineReadOnly) {
      NfToast.show(context, 'Mode offline baca-saja. Sambungkan internet untuk mengirim pengajuan.', isError: true);
      return;
    }
    final note = _noteCtrl.text.trim();
    if (note.isEmpty) {
      NfToast.show(context, 'Keterangan / alasan wajib diisi.', isError: true);
      return;
    }

    var days = 0;
    var hours = 0.0;
    var cash = 0;
    var label = '';
    var swapId = '';
    var swapName = '';

    if (_type == 'Cuti' || _type == 'Izin' || _type == 'Sakit') {
      days = (int.tryParse(_daysCtrl.text.trim()) ?? 1).clamp(1, 30);
      label = '$days Hari';
    } else if (_type == 'Lembur') {
      hours = (double.tryParse(_hoursCtrl.text.trim().replaceAll(',', '.')) ?? 2.0)
          .clamp(0.5, 16.0);
      label = '${hours == hours.roundToDouble() ? hours.round() : hours} Jam';
    } else if (_type == 'Kasbon') {
      cash = (int.tryParse(_cashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0);
      if (cash < 10000) {
        NfToast.show(context, 'Minimal pengajuan kasbon Rp 10.000.', isError: true);
        return;
      }
      label = formatStaffRupiah(cash);
    } else if (_type == 'Tukar Shift') {
      final coworkers = vm.activeBranchCoworkers;
      final match = coworkers.where((c) => c.id == _swapEmpId).toList();
      if (match.isEmpty) {
        NfToast.show(context, 'Pilih rekan kerja yang diajak tukar shift.', isError: true);
        return;
      }
      swapId = match.first.id;
      swapName = match.first.name;
      label = 'Tukar dgn $swapName';
    }

    setState(() => _submitting = true);
    try {
      await vm.submitHrRequest(
        type: _type,
        date: _date,
        note: note,
        days: days,
        hours: hours,
        cashAmount: cash,
        durationLabel: label,
        swapWithEmpId: swapId,
        swapWithEmpName: swapName,
      );
      if (mounted) {
        _noteCtrl.clear();
        NfToast.show(context, 'Pengajuan $_type berhasil dikirim ke Manajemen!');
      }
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal mengirim pengajuan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final cardBg = isDark ? NfColors.cardDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final coworkers = vm.activeBranchCoworkers;
    final myReqs = vm.myHrRequests;

    return NfFruitPullRefresh(
      color: StaffTabMood.ajuan.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 118),
        children: [
          // 1. 2 KPI Cards: Sisa Cuti & Sisa Pinjaman
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sisa Cuti Tahun Ini', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        '${vm.remainingLeaveDays} Hari',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sisa Pinjaman / Kasbon', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        formatStaffRupiah(vm.myRemainingLoanTotal),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFEA580C)),
                      ),
                      if (vm.myMonthlyLoanInstallment > 0)
                        Text(
                          'Cicilan ${formatStaffRupiah(vm.myMonthlyLoanInstallment)}/bln',
                          style: TextStyle(fontSize: 10, color: muted),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Form Pengajuan Baru
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Buat Pengajuan HR Baru', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in _types)
                      ChoiceChip(
                        label: Text(
                          t,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: _type == t ? Colors.white : null,
                          ),
                        ),
                        selected: _type == t,
                        selectedColor: StaffTabMood.ajuan.accent,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.calendar_today_rounded, size: 16),
                        label: Text(
                          formatYmdLongId(_date),
                          style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (_type == 'Cuti' || _type == 'Izin' || _type == 'Sakit')
                      SizedBox(
                        width: 112,
                        child: TextField(
                          controller: _daysCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Hari',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      )
                    else if (_type == 'Lembur')
                      SizedBox(
                        width: 112,
                        child: TextField(
                          controller: _hoursCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Jam',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                  ],
                ),
                if (_type == 'Kasbon') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _cashCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Nominal Kasbon (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ],
                if (_type == 'Tukar Shift') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: coworkers.any((c) => c.id == _swapEmpId) ? _swapEmpId : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Tukar Shift Dengan Rekan *',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    items: [
                      for (final c in coworkers)
                        DropdownMenuItem(value: c.id, child: Text('${c.name} (${c.role})')),
                    ],
                    onChanged: (v) => setState(() => _swapEmpId = v),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Keterangan / Alasan *',
                    hintText: 'Jelaskan keperluan pengajuan secara singkat...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: StaffTabMood.ajuan.accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                    _submitting ? 'Mengirim...' : 'Kirim Pengajuan $_type',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Riwayat Pengajuan Saya (${myReqs.length})',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
          ),
          if (myReqs.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: hairline),
              ),
              child: Center(child: Text('Belum ada riwayat pengajuan.', style: TextStyle(color: muted))),
            )
          else
            for (final r in myReqs.take(30))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r.type}${r.durationLabel.isNotEmpty ? ' • ${r.durationLabel}' : ''}',
                            style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: (r.isApproved
                                    ? const Color(0xFF15803D)
                                    : (r.isRejected
                                        ? NfColors.danger
                                        : const Color(0xFFD97706)))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            r.status,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color: r.isApproved
                                  ? const Color(0xFF15803D)
                                  : (r.isRejected ? NfColors.danger : const Color(0xFFB45309)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      formatYmdLongId(r.date),
                      style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                    ),
                    if (r.note.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(r.note, style: const TextStyle(fontSize: 12)),
                      ),
                    if (r.approvedBy.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${r.status} oleh ${r.approvedBy}${r.approvedByRole.isNotEmpty ? ' (${r.approvedByRole})' : ''}',
                          style: TextStyle(fontSize: 10.8, color: muted, fontStyle: FontStyle.italic),
                        ),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
