import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';

class _AjuanTypeMeta {
  const _AjuanTypeMeta(this.name, this.icon, this.color);
  final String name;
  final IconData icon;
  final Color color;
}

/// Tab 3: Pengajuan HR Grab-Style (KPI Odometer, Grid 3x2 Ikon Berwarna, Form Dinamis Halus & Riwayat).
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

  static const _typeMetas = <_AjuanTypeMeta>[
    _AjuanTypeMeta('Cuti', Icons.beach_access_rounded, Color(0xFF0D9488)),
    _AjuanTypeMeta('Izin', Icons.event_busy_rounded, Color(0xFFEA580C)),
    _AjuanTypeMeta('Sakit', Icons.medical_services_rounded, Color(0xFFE11D48)),
    _AjuanTypeMeta('Tukar Shift', Icons.swap_horiz_rounded, Color(0xFF0284C7)),
    _AjuanTypeMeta('Lembur', Icons.more_time_rounded, Color(0xFF7C3AED)),
    _AjuanTypeMeta('Kasbon', Icons.payments_rounded, Color(0xFF16A34A)),
  ];

  _AjuanTypeMeta get _activeMeta => _typeMetas.firstWhere(
        (m) => m.name == _type,
        orElse: () => _typeMetas[1],
      );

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
      NfToast.show(
        context,
        'Mode offline baca-saja. Sambungkan internet untuk mengirim pengajuan.',
        isError: true,
      );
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
    var durationLabel = '';
    var swapId = '';
    var swapName = '';

    if (_type == 'Cuti' || _type == 'Izin' || _type == 'Sakit') {
      days = int.tryParse(_daysCtrl.text.trim()) ?? 1;
      if (days <= 0) days = 1;
      durationLabel = '$days Hari';
      if (_type == 'Cuti' && days > vm.remainingLeaveDays) {
        NfToast.show(
          context,
          'Sisa cuti tahunan Anda hanya ${vm.remainingLeaveDays} hari.',
          isError: true,
        );
        return;
      }
    } else if (_type == 'Lembur') {
      hours = double.tryParse(_hoursCtrl.text.trim().replaceAll(',', '.')) ?? 2.0;
      if (hours <= 0) {
        NfToast.show(context, 'Durasi jam lembur harus lebih dari 0.', isError: true);
        return;
      }
      durationLabel = '$hours Jam';
    } else if (_type == 'Kasbon') {
      cash = int.tryParse(_cashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      if (cash < 10000) {
        NfToast.show(context, 'Nominal kasbon minimal Rp 10.000.', isError: true);
        return;
      }
      durationLabel = formatStaffRupiah(cash);
    } else if (_type == 'Tukar Shift') {
      final coworkers = vm.activeBranchCoworkers;
      if (_swapEmpId == null || _swapEmpId!.isEmpty) {
        NfToast.show(context, 'Pilih rekan kerja untuk tukar shift.', isError: true);
        return;
      }
      final found = coworkers.where((e) => e.id == _swapEmpId).toList();
      if (found.isEmpty) {
        NfToast.show(context, 'Rekan kerja tidak ditemukan.', isError: true);
        return;
      }
      swapId = found.first.id;
      swapName = found.first.name;
      durationLabel = 'Tukar dgn $swapName';
    }

    setState(() => _submitting = true);
    try {
      await vm.submitHrRequest(
        type: _type,
        date: _date,
        days: days,
        hours: hours,
        cashAmount: cash,
        durationLabel: durationLabel,
        note: note,
        swapWithEmpId: swapId,
        swapWithEmpName: swapName,
      );
      _noteCtrl.clear();
      if (mounted) {
        NfMotion.success();
        NfToast.show(
          context,
          'Pengajuan $_type terkirim! Menunggu ACC Kepala Toko / Owner.',
          isSuccess: true,
        );
      }
    } catch (e) {
      if (mounted) NfToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final coworkers = vm.activeBranchCoworkers;
    final myReqs = vm.myHrRequests;
    final meta = _activeMeta;

    return NfFruitPullRefresh(
      color: StaffTabMood.ajuan.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics:
            const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 118),
        children: [
          // 1. 2 KPI Cards Berwarna Grab + Angka Odometer
          NfStaggeredEntrance(
            index: 0,
            child: Row(
              children: [
                Expanded(
                  child: StaffKpiTile(
                    label: 'Sisa Cuti Tahun Ini',
                    value: '${vm.remainingLeaveDays} Hari',
                    icon: Icons.beach_access_rounded,
                    color: const Color(0xFF0D9488),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StaffKpiTile(
                    label: vm.myMonthlyLoanInstallment > 0
                        ? 'Pinjaman (Cicilan ${formatStaffRupiah(vm.myMonthlyLoanInstallment)})'
                        : 'Sisa Pinjaman / Kasbon',
                    value: formatStaffRupiah(vm.myRemainingLoanTotal),
                    priceAmount: vm.myRemainingLoanTotal,
                    icon: Icons.account_balance_wallet_rounded,
                    color: const Color(0xFFEA580C),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Form Pengajuan Baru — Grid 3x2 Ikon Warna-Warni Grab-Style!
          NfStaggeredEntrance(
            index: 1,
            child: StaffCard(
              padding: const EdgeInsets.all(16),
              borderColor: meta.color.withValues(alpha: isDark ? 0.30 : 0.18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StaffSectionHeader(
                    title: 'Buat Pengajuan HR Baru',
                    badge: meta.name,
                    color: meta.color,
                  ),
                  const SizedBox(height: 12),
                  // Grid 3x2 Simetris Penuh Warna (Pengganti 6 ChoiceChip border hitam!)
                  for (var row = 0; row < 2; row++) ...[
                    if (row > 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var col = 0; col < 3; col++) ...[
                          if (col > 0) const SizedBox(width: 8),
                          Expanded(
                            child: Builder(builder: (_) {
                              final tm = _typeMetas[row * 3 + col];
                              final sel = _type == tm.name;
                              return NfPressScale(
                                onTap: () => setState(() => _type = tm.name),
                                child: AnimatedContainer(
                                  duration: NfMotion.d(NfMotion.fast),
                                  curve: NfMotion.glide,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: sel
                                        ? LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              Color.lerp(
                                                tm.color,
                                                Colors.white,
                                                0.12,
                                              )!,
                                              tm.color,
                                            ],
                                          )
                                        : null,
                                    color: sel
                                        ? null
                                        : tm.color.withValues(
                                            alpha: isDark ? 0.14 : 0.07,
                                          ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: sel
                                          ? Colors.transparent
                                          : tm.color.withValues(alpha: 0.18),
                                    ),
                                    boxShadow: sel
                                        ? [
                                            BoxShadow(
                                              color: tm.color
                                                  .withValues(alpha: 0.28),
                                              blurRadius: 12,
                                              offset: const Offset(0, 5),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: sel
                                              ? Colors.white
                                                  .withValues(alpha: 0.22)
                                              : tm.color
                                                  .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          tm.icon,
                                          size: 17,
                                          color: sel ? Colors.white : tm.color,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        tm.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w800,
                                          color: sel
                                              ? Colors.white
                                              : (isDark
                                                  ? NfColors.inkDark
                                                  : NfColors.inkLight),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: NfPressScale(
                          onTap: _pickDate,
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? NfColors.elevatedDark
                                  : NfColors.ivory,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: meta.color.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 16,
                                  color: meta.color,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    formatYmdLongId(_date),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_type == 'Cuti' ||
                          _type == 'Izin' ||
                          _type == 'Sakit' ||
                          _type == 'Lembur') ...[
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 104,
                          child: TextField(
                            controller:
                                _type == 'Lembur' ? _hoursCtrl : _daysCtrl,
                            keyboardType: _type == 'Lembur'
                                ? const TextInputType.numberWithOptions(
                                    decimal: true,
                                  )
                                : TextInputType.number,
                            decoration: InputDecoration(
                              labelText: _type == 'Lembur' ? 'Jam' : 'Hari',
                              isDense: true,
                              filled: true,
                              fillColor: isDark
                                  ? NfColors.elevatedDark
                                  : NfColors.ivory,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  AnimatedSize(
                    duration: NfMotion.d(NfMotion.fast),
                    curve: NfMotion.glide,
                    child: Column(
                      children: [
                        if (_type == 'Kasbon') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _cashCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Nominal Kasbon (Rp)',
                              prefixText: 'Rp ',
                              isDense: true,
                              filled: true,
                              fillColor: isDark
                                  ? NfColors.elevatedDark
                                  : NfColors.ivory,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ],
                        if (_type == 'Tukar Shift') ...[
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue:
                                coworkers.any((c) => c.id == _swapEmpId)
                                    ? _swapEmpId
                                    : null,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Tukar Shift Dengan Rekan *',
                              isDense: true,
                              filled: true,
                              fillColor: isDark
                                  ? NfColors.elevatedDark
                                  : NfColors.ivory,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            items: [
                              for (final c in coworkers)
                                DropdownMenuItem(
                                  value: c.id,
                                  child: Text('${c.name} (${c.role})'),
                                ),
                            ],
                            onChanged: (v) => setState(() => _swapEmpId = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _noteCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Keterangan / Alasan *',
                      hintText: 'Jelaskan keperluan pengajuan secara singkat...',
                      filled: true,
                      fillColor: isDark ? NfColors.elevatedDark : NfColors.ivory,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  StaffGradientButton(
                    label: 'Kirim Pengajuan $_type',
                    icon: Icons.send_rounded,
                    colors: [
                      Color.lerp(meta.color, Colors.white, 0.10)!,
                      meta.color,
                    ],
                    loading: _submitting,
                    onTap: _submit,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),
          NfStaggeredEntrance(
            index: 2,
            child: Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 10),
              child: StaffSectionHeader(
                title: 'Riwayat Pengajuan Saya',
                badge: '${myReqs.length}',
                color: StaffTabMood.ajuan.accent,
              ),
            ),
          ),
          if (myReqs.isEmpty)
            NfStaggeredEntrance(
              index: 3,
              child: const StaffEmptyCard(
                icon: Icons.edit_calendar_rounded,
                title: 'Belum ada riwayat pengajuan',
                subtitle:
                    'Pengajuan cuti, izin, lembur, atau kasbon Anda akan muncul beserta status ACC di sini.',
                color: Color(0xFFEA580C),
              ),
            )
          else
            for (var i = 0; i < myReqs.take(30).length; i++)
              NfStaggeredEntrance(
                index: 3 + i,
                child: Builder(builder: (_) {
                  final r = myReqs[i];
                  final tm = _typeMetas.firstWhere(
                    (m) => m.name.toLowerCase() == r.type.toLowerCase(),
                    orElse: () => _typeMetas[1],
                  );
                  final statusColor = r.isApproved
                      ? const Color(0xFF15803D)
                      : (r.isRejected
                          ? NfColors.danger
                          : const Color(0xFFD97706));
                  return Container(
                    margin: const EdgeInsets.only(bottom: 9),
                    child: StaffCard(
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StaffSquircleIcon(
                            icon: tm.icon,
                            color: tm.color,
                            size: 36,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${r.type}${r.durationLabel.isNotEmpty ? ' • ${r.durationLabel}' : ''}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8.5,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            statusColor.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        r.status,
                                        style: TextStyle(
                                          fontSize: 10.2,
                                          fontWeight: FontWeight.w900,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  formatYmdLongId(r.date),
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    color: muted,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (r.note.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      r.note,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                if (r.approvedBy.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${r.status} oleh ${r.approvedBy}${r.approvedByRole.isNotEmpty ? ' (${r.approvedByRole})' : ''}',
                                      style: TextStyle(
                                        fontSize: 10.8,
                                        color: muted,
                                        fontStyle: FontStyle.italic,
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
                }),
              ),
        ],
      ),
    );
  }
}
