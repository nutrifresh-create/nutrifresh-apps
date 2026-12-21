import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Tab 4: Slip Gaji Resmi dengan Logo NutriFresh, Terbilang Otomatis, & Simpan/Bagikan PNG.
class GajiTabView extends StatefulWidget {
  const GajiTabView({super.key, required this.vm});
  final StaffViewModel vm;

  @override
  State<GajiTabView> createState() => _GajiTabViewState();
}

class _GajiTabViewState extends State<GajiTabView> {
  final _slipCaptureKey = GlobalKey();
  late String _ym = currentWibYm();
  bool _exporting = false;

  void _shiftMonth(int delta) {
    NfMotion.tap();
    final parts = _ym.split('-');
    var y = int.tryParse(parts[0]) ?? nowWib().year;
    var m = int.tryParse(parts[1]) ?? nowWib().month;
    m += delta;
    while (m > 12) {
      m -= 12;
      y++;
    }
    while (m < 1) {
      m += 12;
      y--;
    }
    setState(() => _ym = '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}');
  }

  Future<void> _shareSlipPng() async {
    if (_exporting) return;
    NfMotion.tap();
    setState(() => _exporting = true);
    ui.Image? image;
    try {
      final ctx = _slipCaptureKey.currentContext;
      final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      image = await boundary.toImage(pixelRatio: 2.8);
      final bd = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return;
      final nameSlug = (widget.vm.profile?.name ?? 'Staff')
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      await nfSharePngBytes(
        bd.buffer.asUint8List(),
        fileName: 'SlipGaji_NutriFresh_${nameSlug}_$_ym.png',
        text: 'Slip Gaji Resmi NutriFresh • ${formatYmLabelId(_ym)}',
      );
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal menyimpan slip gaji: $e', isError: true);
    } finally {
      image?.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final slip = vm.computePayslip(_ym);
    final statusLabel = slip.isPaid
        ? '✓ DIBAYAR'
        : (slip.paymentStatus == 'Diajukan'
            ? '⏳ PROSES TRANSFER BENDAHARA'
            : 'ESTIMASI / DRAFT');
    final statusColor = slip.isPaid
        ? const Color(0xFF15803D)
        : (slip.paymentStatus == 'Diajukan'
            ? const Color(0xFFD97706)
            : const Color(0xFF64748B));

    return NfFruitPullRefresh(
      color: StaffTabMood.gaji.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 118),
        children: [
          // Pemilih Bulan dengan Tombol Taktil & Rolling Label
          NfStaggeredEntrance(
            index: 0,
            child: StaffCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              radius: 20,
              borderColor: StaffTabMood.gaji.accent.withValues(alpha: isDark ? 0.28 : 0.16),
              child: Row(
                children: [
                  NfPressScale(
                    onTap: () => _shiftMonth(-1),
                    child: StaffSquircleIcon(
                      icon: Icons.chevron_left_rounded,
                      color: StaffTabMood.gaji.accent,
                      size: 36,
                      iconSize: 22,
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: NfRollingText(
                        text: formatYmLabelId(_ym),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  NfPressScale(
                    onTap: () => _shiftMonth(1),
                    child: StaffSquircleIcon(
                      icon: Icons.chevron_right_rounded,
                      color: StaffTabMood.gaji.accent,
                      size: 36,
                      iconSize: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Kartu Slip Gaji Resmi dengan Logo NutriFresh (di-capture untuk PNG resmi)
          NfStaggeredEntrance(
            index: 1,
            child: RepaintBoundary(
              key: _slipCaptureKey,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFDDE5DF)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECF8F1),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFC5E4D3)),
                          ),
                          child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SLIP GAJI KARYAWAN',
                                style: TextStyle(
                                  color: Color(0xFF102218),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                'NutriFresh Buah & Parsel • ${formatYmLabelId(_ym)}',
                                style: const TextStyle(
                                  color: Color(0xFF5F7167),
                                  fontSize: 11.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 22, color: Color(0xFFE2E8F0)),
                    _SlipMeta('Nama', vm.profile?.name ?? '-'),
                    _SlipMeta('Jabatan', vm.profile?.formattedRole ?? '-'),
                    _SlipMeta('Cabang', vm.myBranchName),
                    _SlipMeta(
                      'Kehadiran',
                      '${slip.hadir} hari hadir • ${slip.telat}x terlambat • ${slip.lemburJam.toStringAsFixed(1)} jam lembur',
                    ),
                    const Divider(height: 22, color: Color(0xFFE2E8F0)),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15803D).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'A. PENGHASILAN',
                          style: TextStyle(
                            fontSize: 10.6,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF15803D),
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _SlipLine('Gaji Pokok', formatStaffRupiah(slip.baseSalary)),
                    _SlipLine('Tunjangan', formatStaffRupiah(slip.allowance)),
                    _SlipLine(
                      'Bonus Lembur (${slip.lemburJam.toStringAsFixed(1)} jam × ${formatStaffRupiah(slip.overtimeRate)})',
                      formatStaffRupiah(slip.overtimeBonus),
                    ),
                    _SlipLine('Total Bruto', formatStaffRupiah(slip.bruto), bold: true),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'B. POTONGAN',
                          style: TextStyle(
                            fontSize: 10.6,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFDC2626),
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _SlipLine(
                      'Potongan Terlambat (${slip.telat}x × ${formatStaffRupiah(slip.lateRate)})',
                      '-${formatStaffRupiah(slip.lateCut)}',
                      danger: slip.lateCut > 0,
                    ),
                    _SlipLine(
                      'Potongan Kasbon Disetujui',
                      '-${formatStaffRupiah(slip.kasbonCut)}',
                      danger: slip.kasbonCut > 0,
                    ),
                    _SlipLine(
                      'Total Potongan',
                      '-${formatStaffRupiah(slip.totalPotongan)}',
                      bold: true,
                      danger: slip.totalPotongan > 0,
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(15),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF0E3B28), Color(0xFF16A34A)],
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'TAKE HOME PAY (GAJI BERSIH)',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                NfRollingPrice(
                                  amount: slip.netPay,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Terbilang: ${terbilangRupiah(slip.netPay)}',
                                  style: const TextStyle(
                                    color: Color(0xFFBBF7D0),
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: NfBotanicalLineArtPainter(
                                  phase: 0.25,
                                  opacity: 0.14,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'NutriFresh Office / HRD • ${vm.settings.shopAddress}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),
          NfStaggeredEntrance(
            index: 2,
            child: StaffGradientButton(
              label: _exporting
                  ? 'Menyiapkan Slip Gaji...'
                  : 'Simpan / Bagikan Slip Gaji Resmi (PNG)',
              icon: Icons.download_rounded,
              colors: const [Color(0xFF16A34A), Color(0xFF0E5E32)],
              height: 52,
              loading: _exporting,
              onTap: _shareSlipPng,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlipMeta extends StatelessWidget {
  const _SlipMeta(this.label, this.val);
  final String label;
  final String val;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B), fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Text(
              val,
              style: const TextStyle(fontSize: 11.8, color: Color(0xFF102218), fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlipLine extends StatelessWidget {
  const _SlipLine(this.label, this.val, {this.bold = false, this.danger = false});
  final String label;
  final String val;
  final bool bold;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: const Color(0xFF102218),
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            val,
            style: TextStyle(
              fontSize: 12.2,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              color: danger ? const Color(0xFFDC2626) : const Color(0xFF102218),
            ),
          ),
        ],
      ),
    );
  }
}
