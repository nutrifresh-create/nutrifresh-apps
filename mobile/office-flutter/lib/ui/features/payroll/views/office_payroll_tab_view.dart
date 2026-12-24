import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/office_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';
import 'office_payslip_pdf.dart';

/// Pilar 4 — Payroll & Slip Gaji Resmi PDF A4.
/// Alur: HR/Owner atur Gaji Pokok & Tunjangan → Ajukan ke Bendahara → Bendahara/Owner ACC & Transfer
/// (otomatis catat Buku Kas + jurnal ganda pelunasan kasbon + Push Notif Staff + Slip PDF A4).
class OfficePayrollTabView extends StatefulWidget {
  const OfficePayrollTabView({super.key, required this.vm});
  final OfficeViewModel vm;

  @override
  State<OfficePayrollTabView> createState() => _OfficePayrollTabViewState();
}

class _OfficePayrollTabViewState extends State<OfficePayrollTabView> {
  static const Color _accent = Color(0xFF7C3AED);
  String? _busyKey;

  Future<void> _editPayrollRates() async {
    final vm = widget.vm;
    final otCtrl = TextEditingController(text: formatIntThousands(vm.config.overtimeRate));
    final lateCtrl = TextEditingController(text: formatIntThousands(vm.config.lateDeductionRate));
    bool saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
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
                const Row(
                  children: [
                    OfficeSquircleIcon(icon: Icons.tune_rounded, color: _accent, size: 42),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Atur Tarif Lembur & Potongan Telat', style: TextStyle(fontSize: 15.8, fontWeight: FontWeight.w900)),
                          Text('Berlaku otomatis untuk seluruh perhitungan payroll', style: TextStyle(fontSize: 11.4, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: otCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [NfThousandsInputFormatter()],
                  decoration: const InputDecoration(labelText: 'Tarif Bonus Lembur / Jam (Rp)', prefixText: 'Rp '),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: lateCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [NfThousandsInputFormatter()],
                  decoration: const InputDecoration(labelText: 'Potongan Keterlambatan / Kali (Rp)', prefixText: 'Rp '),
                ),
                const SizedBox(height: 18),
                OfficeGradientButton(
                  label: 'Simpan Tarif Payroll',
                  icon: Icons.check_rounded,
                  colors: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                  loading: saving,
                  onTap: () async {
                    setModal(() => saving = true);
                    try {
                      await vm.savePayrollRates(
                        overtimeRate: parseFormattedInt(otCtrl.text),
                        lateDeductionRate: parseFormattedInt(lateCtrl.text),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) OfficeToast.show(context, 'Tarif lembur & potongan telat berhasil diperbarui!', isSuccess: true);
                    } catch (e) {
                      if (ctx.mounted) OfficeToast.show(ctx, '$e', isError: true);
                    } finally {
                      if (ctx.mounted) setModal(() => saving = false);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    otCtrl.dispose();
    lateCtrl.dispose();
  }

  Future<void> _editSalaryComponents(OfficePayrollCalc row) async {
    final vm = widget.vm;
    final baseCtrl = TextEditingController(text: formatIntThousands(row.baseSalary));
    final allowCtrl = TextEditingController(text: formatIntThousands(row.allowance));
    bool saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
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
                    const OfficeSquircleIcon(icon: Icons.edit_rounded, color: _accent, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Komponen Gaji • ${row.employee.name}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                          Text('Periode ${formatYearMonthId(row.ym)}', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.of(ctx).pop(), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: baseCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [NfThousandsInputFormatter()],
                  decoration: const InputDecoration(labelText: 'Gaji Pokok (Rp)', prefixText: 'Rp '),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: allowCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [NfThousandsInputFormatter()],
                  decoration: const InputDecoration(labelText: 'Tunjangan / Bonus Tambahan (Rp)', prefixText: 'Rp '),
                ),
                const SizedBox(height: 18),
                OfficeGradientButton(
                  label: 'Simpan Komponen Gaji',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                  loading: saving,
                  onTap: () async {
                    setModal(() => saving = true);
                    try {
                      await vm.updateStaffSalaryConfig(
                        row: row,
                        baseSalary: parseFormattedInt(baseCtrl.text),
                        allowance: parseFormattedInt(allowCtrl.text),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) OfficeToast.show(context, 'Komponen gaji ${row.employee.name} diperbarui!', isSuccess: true);
                    } catch (e) {
                      if (ctx.mounted) OfficeToast.show(ctx, '$e', isError: true);
                    } finally {
                      if (ctx.mounted) setModal(() => saving = false);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    baseCtrl.dispose();
    allowCtrl.dispose();
  }

  Future<void> _submitToFinance(OfficePayrollCalc row) async {
    final ok = await showOfficeConfirmSheet(
      context,
      title: 'Ajukan Gaji ke Bendahara?',
      message: 'Ajukan transfer gaji ${row.employee.name} (${formatYearMonthId(row.ym)}) sebesar ${formatRupiah(row.netPay)} ke Antrean ACC Bendahara?',
      confirmLabel: 'Ajukan Sekarang',
      icon: Icons.send_rounded,
      color: const Color(0xFF0284C7),
    );
    if (!ok) return;
    setState(() => _busyKey = row.key);
    try {
      await widget.vm.submitPayrollToFinance(row);
      if (mounted) {
        OfficeToast.show(context, 'Gaji ${row.employee.name} masuk ke Antrean Bendahara!', isSuccess: true);
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  Future<void> _paySalary(OfficePayrollCalc row) async {
    final ref = await showOfficeInputSheet(
      context,
      title: 'ACC & Transfer Gaji',
      subtitle: '${row.employee.name} (${formatYearMonthId(row.ym)}) • ${formatRupiah(row.netPay)}'
          '${row.kasbonRp > 0 ? "\nTermasuk kompensasi potong kasbon ${formatRupiah(row.kasbonRp)} (jurnal ganda otomatis)" : ""}',
      labelText: 'No. Referensi Transfer / Keterangan',
      hintText: 'Mis. TF BCA / Tunai',
      initialValue: 'Transfer Bank',
      confirmLabel: 'ACC & Transfer Sekarang',
      icon: Icons.account_balance_rounded,
      color: const Color(0xFF15803D),
    );
    if (ref == null) return;
    setState(() => _busyKey = row.key);
    try {
      await widget.vm.paySalaryRow(row, transferRef: ref);
      if (mounted) {
        OfficeToast.show(
          context,
          'Gaji ${row.employee.name} (${formatRupiah(row.netPay)}) berhasil ditransfer & tercatat di Buku Kas!',
          isSuccess: true,
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    if (!vm.canAccessPayroll) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: OfficeEmptyCard(
            icon: Icons.lock_rounded,
            title: 'Akses Payroll & Gaji Terbatas',
            subtitle: 'Peran Anda saat ini tidak memiliki izin untuk membuka menu Gaji & Slip Gaji.',
          ),
        ),
      );
    }
    final rows = vm.payrollRowsForActiveMonth;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    final totalPayroll = rows.fold<int>(0, (s, r) => s + r.netPay);
    final paidCount = rows.where((r) => r.isPaid).length;
    final pendingCount = rows.where((r) => !r.isPaid && r.paymentStatus == 'Diajukan').length;

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 14, isWide ? 24 : 16, 112),
        children: [
          // HERO RINGKASAN PAYROLL
          NfStaggeredEntrance(
            index: 0,
            child: OfficeCard(
              tintColor: _accent.withValues(alpha: isDark ? 0.18 : 0.08),
              borderColor: _accent.withValues(alpha: 0.28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const OfficeSquircleIcon(icon: Icons.payments_rounded, color: _accent, size: 44, iconSize: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total Estimasi Gaji • ${formatYearMonthId(vm.activeMonth)}',
                              style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted),
                            ),
                            NfRollingPrice(
                              amount: totalPayroll,
                              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: _accent),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OfficeStatusBadge(label: '${rows.length} Staf Tetap', color: _accent, compact: true),
                      OfficeStatusBadge(label: '$paidCount Dibayar', color: const Color(0xFF15803D), compact: true),
                      if (pendingCount > 0)
                        OfficeStatusBadge(label: '$pendingCount Menunggu Bendahara', color: const Color(0xFF0284C7), compact: true),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Lembur: ${formatRupiah(vm.config.overtimeRate)}/jam • Telat: -${formatRupiah(vm.config.lateDeductionRate)}/kali',
                          style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700, color: muted),
                        ),
                      ),
                      if (vm.canManageHr || vm.isStrictOwner)
                        OutlinedButton.icon(
                          onPressed: _editPayrollRates,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.tune_rounded, size: 14),
                          label: const Text('Tarif', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          OfficeSectionHeader(
            title: 'Daftar Gaji Karyawan Aktif',
            badge: '${rows.length} orang',
            subtitle: 'Otomatis mengecualikan akun perangkat kasir & peserta magang/PKL',
            color: _accent,
          ),
          const SizedBox(height: 12),

          if (rows.isEmpty)
            OfficeCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Belum ada karyawan tetap aktif pada filter cabang ini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ),
            )
          else
            for (var i = 0; i < rows.length; i++) ...[
              NfStaggeredEntrance(
                index: i + 1,
                child: _buildEmployeePayrollCard(context, rows[i]),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _buildEmployeePayrollCard(BuildContext context, OfficePayrollCalc r) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final isBusy = _busyKey == r.key;
    final lemburLbl = r.lemburJam == r.lemburJam.roundToDouble()
        ? '${r.lemburJam.toInt()}j'
        : '${r.lemburJam.toStringAsFixed(1)}j';

    final statusColor = r.isPaid
        ? const Color(0xFF15803D)
        : (r.paymentStatus == 'Diajukan' ? const Color(0xFF0284C7) : const Color(0xFF64748B));

    return OfficeCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OfficeSquircleIcon(
                icon: r.isPaid ? Icons.verified_rounded : Icons.person_rounded,
                color: statusColor,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.employee.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                    Text('${r.employee.role} • ${r.employee.branch}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.2, color: muted)),
                  ],
                ),
              ),
              OfficeStatusBadge(label: r.isPaid ? 'Dibayar' : r.paymentStatus, color: statusColor, compact: true),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OfficeStatusBadge(label: 'Hadir ${r.hadir} hr', color: const Color(0xFF0F766E), compact: true),
              if (r.scheduledWork > 0 || r.scheduledOff > 0)
                OfficeStatusBadge(
                  label: 'Jadwal ${r.scheduledWork} • Libur ${r.scheduledOff}',
                  color: const Color(0xFF475569),
                  compact: true,
                ),
              OfficeStatusBadge(label: 'Telat ${r.telat}x', color: r.telat > 0 ? NfColors.danger : const Color(0xFF64748B), compact: true),
              OfficeStatusBadge(label: 'Lembur $lemburLbl', color: _accent, compact: true),
              if (r.mangkir > 0)
                OfficeStatusBadge(label: 'Mangkir ${r.mangkir}x', color: const Color(0xFFB45309), compact: true),
              if (r.kasbonRp > 0)
                OfficeStatusBadge(label: 'Kasbon -${formatShortRupiah(r.kasbonRp)}', color: NfColors.danger, compact: true),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Gaji Pokok', style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w700)),
                          Text(formatRupiah(r.baseSalary), style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tunjangan', style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w700)),
                          Text(formatRupiah(r.allowance), style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ),
                    if (vm.canManageHr && !r.isPaid)
                      IconButton(
                        onPressed: () => _editSalaryComponents(r),
                        tooltip: 'Ubah Gaji Pokok & Tunjangan',
                        icon: const Icon(Icons.edit_rounded, size: 18, color: _accent),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const Divider(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Gaji Bersih Diterima', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted)),
                    NfRollingPrice(
                      amount: r.netPay,
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: _accent),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (r.isPaid && r.paidBy.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Dibayar oleh ${r.paidBy}${r.transferRef.isNotEmpty ? " • Ref: ${r.transferRef}" : ""}',
              style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => showPayslipPreviewSheet(context, calc: r, settings: vm.settings),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _accent,
                  side: BorderSide(color: _accent.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text('Slip PDF', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.8)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: r.isPaid
                    ? const Align(
                        alignment: Alignment.centerRight,
                        child: OfficeStatusBadge(
                          label: 'Lunas & Masuk Buku Kas',
                          icon: Icons.check_circle_rounded,
                          color: Color(0xFF15803D),
                        ),
                      )
                    : r.paymentStatus == 'Diajukan'
                        ? (vm.canManageFinance
                            ? OfficeGradientButton(
                                label: 'ACC & Transfer',
                                icon: Icons.account_balance_rounded,
                                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                                height: 40,
                                loading: isBusy,
                                onTap: () => _paySalary(r),
                              )
                            : const Align(
                                alignment: Alignment.centerRight,
                                child: OfficeStatusBadge(
                                  label: 'Menunggu ACC Bendahara',
                                  icon: Icons.hourglass_top_rounded,
                                  color: Color(0xFF0284C7),
                                ),
                              ))
                        : (!vm.canManageHr && !vm.isStrictOwner)
                            ? const Align(
                                alignment: Alignment.centerRight,
                                child: OfficeStatusBadge(
                                  label: 'Menunggu HR Ajukan',
                                  icon: Icons.schedule_rounded,
                                  color: Color(0xFF64748B),
                                ),
                              )
                            : Row(
                                children: [
                                  if (vm.canManageHr)
                                    Expanded(
                                      child: OfficeGradientButton(
                                        label: 'Ajukan',
                                        icon: Icons.send_rounded,
                                        colors: const [Color(0xFF0284C7), Color(0xFF0369A1)],
                                        height: 40,
                                        loading: isBusy,
                                        onTap: () => _submitToFinance(r),
                                      ),
                                    ),
                                  if (vm.isStrictOwner) ...[
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: OfficeGradientButton(
                                        label: 'ACC & TF',
                                        icon: Icons.check_rounded,
                                        colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                                        height: 40,
                                        loading: isBusy,
                                        onTap: () => _paySalary(r),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
