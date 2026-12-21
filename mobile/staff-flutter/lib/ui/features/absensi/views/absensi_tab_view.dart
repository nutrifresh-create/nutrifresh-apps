import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'dzikir_reader_sheet.dart';

/// Tab 1: Absensi GPS + Auto-Selfie Watermark + Dzikir Pagi/Petang + Riwayat + Sub-Tab Jadwal Shift (Saya / Semua Tim).
class AbsensiTabView extends StatefulWidget {
  const AbsensiTabView({
    super.key,
    required this.vm,
    required this.onJumpToAntaran,
  });

  final StaffViewModel vm;
  final VoidCallback onJumpToAntaran;

  @override
  State<AbsensiTabView> createState() => _AbsensiTabViewState();
}

class _AbsensiTabViewState extends State<AbsensiTabView> {
  int _subTab = 0; // 0 = Absen Hari Ini, 1 = Jadwal Shift
  bool _schedShowAllTeam = false;
  bool _showShiftPicker = false;
  bool _showReasonDrawer = false;
  String? _selectedShift;
  bool _submitting = false;
  bool _showNoPhotoFallback = false;
  bool _pendingIsClockOut = false;

  final _reasonCtrl = TextEditingController();
  final _picker = ImagePicker();
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  static const _quickReasons = [
    'Ambil Stok / Kulakan',
    'Antar Pesanan Pelanggan',
    'Tukar / Ganti Shift',
    'Kendala di Jalan',
  ];

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.vm.gps.hasCoords && !widget.vm.gps.checking) {
        widget.vm.refreshGps();
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _reasonCtrl.dispose();
    super.dispose();
  }

  String get _activeShift => _selectedShift ?? widget.vm.computeDefaultShift();

  String _shiftTimeLabel(String name) {
    final s = widget.vm.settings;
    switch (name) {
      case 'Shift 2':
        return '${s.shift2Start} – ${s.shift2End}';
      case 'Magang Pagi':
        return '07:00 – 12:00';
      case 'Magang Siang':
        return '13:00 – 18:00';
      default:
        return '${s.shift1Start} – ${s.shift1End}';
    }
  }

  int _shiftStartMin(String name) {
    final s = widget.vm.settings;
    switch (name) {
      case 'Shift 2':
        return parseHmToMinutes(s.shift2Start, fallback: 840);
      case 'Magang Pagi':
        return 420;
      case 'Magang Siang':
        return 780;
      default:
        return parseHmToMinutes(s.shift1Start, fallback: 420);
    }
  }

  bool get _isLateNow {
    if (widget.vm.todayAttendance != null) return false;
    final w = toWib(_now);
    final nowMin = w.hour * 60 + w.minute;
    return nowMin - _shiftStartMin(_activeShift) >
        widget.vm.settings.lateToleranceMinutes;
  }

  bool get _isScheduleMismatch {
    final sched = widget.vm.todaySchedule;
    if (sched == null || sched.shiftName.isEmpty || sched.shiftName == 'Full Day') {
      return false;
    }
    return sched.shiftName.toLowerCase() != _activeShift.toLowerCase();
  }

  bool get _needsReason =>
      widget.vm.todayAttendance == null &&
      (_isLateNow ||
          _isScheduleMismatch ||
          (widget.vm.todaySchedule?.isNonWork == true));

  Future<void> _handleClockAction({
    required bool isOut,
    bool skipCamera = false,
  }) async {
    if (_submitting) return;
    NfMotion.tap();
    final vm = widget.vm;
    if (vm.isOfflineReadOnly) {
      NfToast.show(context, 'Mode offline baca-saja. Sambungkan internet untuk absen.', isError: true);
      return;
    }
    if (!vm.gps.hasCoords || !vm.gps.withinRadius) {
      NfToast.show(context, 'GPS harus berada di dalam radius toko. Ketuk Cek GPS.', isError: true);
      return;
    }
    if (!isOut && _needsReason && _reasonCtrl.text.trim().isEmpty) {
      setState(() => _showReasonDrawer = true);
      NfToast.show(context, 'Wajib isi alasan keterlambatan / beda jadwal terlebih dahulu.', isError: true);
      return;
    }

    Uint8List? photoBytes;
    if (!skipCamera) {
      try {
        final shot = await _picker.pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.front,
          maxWidth: 720,
          imageQuality: 68,
        );
        if (shot == null) {
          if (mounted) {
            setState(() {
              _showNoPhotoFallback = true;
              _pendingIsClockOut = isOut;
            });
            NfToast.show(
              context,
              'Kamera dibatalkan. Anda dapat tekan "Lanjut Tanpa Foto" jika darurat.',
            );
          }
          return;
        }
        photoBytes = await shot.readAsBytes();
      } catch (_) {
        if (mounted) {
          setState(() {
            _showNoPhotoFallback = true;
            _pendingIsClockOut = isOut;
          });
          NfToast.show(
            context,
            'Kamera tidak tersedia. Gunakan tombol "Lanjut Tanpa Foto".',
            isError: true,
          );
        }
        return;
      }
    }

    setState(() {
      _submitting = true;
      _showNoPhotoFallback = false;
    });
    try {
      if (isOut) {
        final rec = await vm.submitClockOut(photoBytes: photoBytes);
        if (mounted) {
          NfToast.show(
            context,
            'Absen Pulang berhasil! Durasi kerja ${rec.durationText.isNotEmpty ? rec.durationText : 'tercatat'}.',
          );
        }
      } else {
        final sched = vm.todaySchedule;
        var note = _reasonCtrl.text.trim();
        if (_isScheduleMismatch && sched != null) {
          note = '[Beda Jadwal: ${sched.shiftName}] $note'.trim();
        }
        final rec = await vm.submitClockIn(
          shiftName: _activeShift,
          note: note,
          photoBytes: photoBytes,
        );
        if (mounted) {
          _reasonCtrl.clear();
          NfToast.show(context, 'Absen Masuk tercatat (${rec.status})!');
        }
      }
    } catch (e) {
      if (mounted) NfToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openPhotoLightbox(String url, String title) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ],
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: InteractiveViewer(
                child: Image.network(url, fit: BoxFit.contain),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final cardBg = isDark ? NfColors.cardDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final todaySched = vm.todaySchedule;
    final schedShort = todaySched == null
        ? ''
        : (todaySched.shiftName.contains('1')
            ? 'S1'
            : (todaySched.shiftName.contains('2')
                ? 'S2'
                : (todaySched.shiftName.length > 6
                    ? todaySched.shiftName.substring(0, 6)
                    : todaySched.shiftName)));

    return NfFruitPullRefresh(
      color: StaffTabMood.absensi.accent,
      onRefresh: () async {
        await Future.wait([vm.loadAllData(silent: true), vm.refreshGps()]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 118),
        children: [
          // 1. Pengumuman Manajemen (maks 3)
          for (final ann in vm.announcements.take(3)) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: ann.isUrgent
                    ? (isDark ? const Color(0xFF2B1C0B) : const Color(0xFFFFFBEB))
                    : (isDark ? const Color(0xFF0E2233) : const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: ann.isUrgent
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
                      : const Color(0xFF3B82F6).withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    ann.isUrgent
                        ? Icons.campaign_rounded
                        : Icons.info_outline_rounded,
                    color: ann.isUrgent
                        ? const Color(0xFFD97706)
                        : const Color(0xFF2563EB),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ann.title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (ann.body.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            ann.body,
                            style: TextStyle(fontSize: 11.8, height: 1.35, color: muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. Quick Banner Antaran Aktif (ketuk langsung loncat ke Tab Antaran)
          if (vm.activeDeliveryCount > 0) ...[
            GestureDetector(
              onTap: () {
                NfMotion.tap();
                widget.onJumpToAntaran();
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF5B21B6), Color(0xFF7C3AED)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF6D28D9).withValues(alpha: 0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.two_wheeler_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${vm.readyDeliveryCount} Siap Antar • ${vm.onWayDeliveryCount} Di Jalan${vm.waitingCodCount > 0 ? ' • ${vm.waitingCodCount} Setor COD' : ''}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            vm.codToDepositTotal > 0
                                ? 'COD di tangan: ${formatStaffRupiah(vm.codToDepositTotal)} • Ketuk kelola →'
                                : 'Ketuk untuk buka daftar antaran & peta kurir →',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white),
                  ],
                ),
              ),
            ),
          ],

          // 3. Segmented Sub-Tab: Absen Hari Ini | Jadwal Shift
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : const Color(0xFFE8EFEA),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SubTabPill(
                    label: 'Absen Hari Ini',
                    selected: _subTab == 0,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                ),
                Expanded(
                  child: _SubTabPill(
                    label: 'Jadwal Shift',
                    badge: schedShort,
                    selected: _subTab == 1,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (_subTab == 0)
            ..._buildClockInView(context, isDark, cardBg, hairline, muted)
          else
            ..._buildScheduleSubTab(context, isDark, cardBg, hairline, muted),
        ],
      ),
    );
  }

  List<Widget> _buildClockInView(
    BuildContext context,
    bool isDark,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final vm = widget.vm;
    final att = vm.todayAttendance;
    final geo = vm.myBranchGeo;
    final gps = vm.gps;
    final dz = vm.todayDzikir;
    final history = vm.myAttendance.take(15).toList(growable: false);

    return [
      // Kartu Jam WIB + GPS + Shift + Tombol Absen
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
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Halo, ${vm.profile?.name ?? 'Staff'}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        formatFullDateId(_now),
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '${formatClockWib(_now, withSeconds: true)} WIB',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F766E),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Strip Status GPS
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: gps.withinRadius
                    ? const Color(0xFF16A34A).withValues(alpha: 0.11)
                    : (gps.errorMessage.isNotEmpty || (gps.hasCoords && !gps.withinRadius)
                        ? NfColors.danger.withValues(alpha: 0.10)
                        : (isDark ? Colors.white10 : const Color(0xFFF3F6F4))),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(
                    gps.withinRadius
                        ? Icons.verified_rounded
                        : Icons.location_searching_rounded,
                    size: 19,
                    color: gps.withinRadius
                        ? const Color(0xFF16A34A)
                        : (gps.hasCoords ? NfColors.danger : const Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          gps.checking
                              ? 'Memeriksa posisi GPS...'
                              : (gps.errorMessage.isNotEmpty
                                  ? gps.errorMessage
                                  : (gps.hasCoords
                                      ? (gps.withinRadius
                                          ? 'Di Dalam Radius Toko (${gps.distanceMeters!.round()} m / ${geo.radiusMeters.round()} m)'
                                          : 'Di Luar Radius Toko (${gps.distanceMeters!.round()} m, maks ${geo.radiusMeters.round()} m)')
                                      : 'GPS belum diperiksa')),
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w800,
                            color: gps.withinRadius
                                ? const Color(0xFF15803D)
                                : (gps.errorMessage.isNotEmpty || gps.hasCoords
                                    ? NfColors.danger
                                    : null),
                          ),
                        ),
                        if (gps.accuracyMeters != null)
                          Text(
                            '${geo.name} • Akurasi ±${gps.accuracyMeters!.round()} m',
                            style: TextStyle(fontSize: 10.5, color: muted),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: gps.checking ? null : vm.refreshGps,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 32),
                    ),
                    child: const Text('Cek GPS', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                  ),
                ],
              ),
            ),

            // Info Jadwal Hari Ini
            if (vm.todaySchedule != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: vm.todaySchedule!.isNonWork
                      ? const Color(0xFFFEF3C7)
                      : const Color(0xFF0F766E).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  vm.todaySchedule!.isNonWork
                      ? '📅 Jadwal hari ini: ${vm.todaySchedule!.shiftName}. Jika masuk darurat, wajib isi alasan.'
                      : '📅 Jadwal hari ini: ${vm.todaySchedule!.shiftName}${vm.todaySchedule!.note.isNotEmpty ? ' • ${vm.todaySchedule!.note}' : ''}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: vm.todaySchedule!.isNonWork
                        ? const Color(0xFF92400E)
                        : (isDark ? const Color(0xFF99F6E4) : const Color(0xFF0F766E)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Pilih Shift
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Shift: $_activeShift (${_shiftTimeLabel(_activeShift)})',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: att != null
                      ? null
                      : () => setState(() => _showShiftPicker = !_showShiftPicker),
                  child: Text(_showShiftPicker ? 'Tutup' : 'Ubah'),
                ),
              ],
            ),
            if (_showShiftPicker && att == null)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final sh in const ['Shift 1', 'Shift 2', 'Magang Pagi', 'Magang Siang'])
                    ChoiceChip(
                      label: Text('$sh (${_shiftTimeLabel(sh)})', style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w700)),
                      selected: _activeShift == sh,
                      onSelected: (_) => setState(() {
                        _selectedShift = sh;
                        _showShiftPicker = false;
                      }),
                    ),
                ],
              ),

            if (_isLateNow || _isScheduleMismatch) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _isLateNow
                      ? '⚠️ Melewati batas toleransi ${vm.settings.lateToleranceMinutes} menit. Wajib isi alasan sebelum Absen Masuk.'
                      : '⚠️ Shift dipilih ($_activeShift) berbeda dari jadwal (${vm.todaySchedule?.shiftName}). Wajib isi alasan.',
                  style: const TextStyle(
                    color: Color(0xFFC2410C),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],

            // Drawer Alasan
            if (_showReasonDrawer || _needsReason) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in _quickReasons)
                    ActionChip(
                      label: Text(r, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _reasonCtrl.text = r),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reasonCtrl,
                decoration: InputDecoration(
                  hintText: 'Tulis alasan keterlambatan / beda jadwal...',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ] else if (att == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _showReasonDrawer = true),
                  icon: const Icon(Icons.edit_note_rounded, size: 17),
                  label: const Text('+ Tambah Alasan / Catatan', style: TextStyle(fontSize: 12)),
                ),
              ),

            const SizedBox(height: 12),

            // Tombol Absen Masuk & Pulang
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: (_submitting || att != null || !gps.withinRadius)
                        ? null
                        : () => _handleClockAction(isOut: false),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('Absen Masuk', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: (_submitting ||
                            att == null ||
                            att.hasClockedOut ||
                            !gps.withinRadius)
                        ? null
                        : () => _handleClockAction(isOut: true),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Absen Pulang', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),

            if (_showNoPhotoFallback) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => _handleClockAction(
                          isOut: _pendingIsClockOut,
                          skipCamera: true,
                        ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB45309),
                  side: const BorderSide(color: Color(0xFFF59E0B)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.bolt_rounded, size: 17),
                label: Text(
                  _pendingIsClockOut
                      ? 'Lanjut Absen Pulang Tanpa Foto'
                      : 'Lanjut Absen Masuk Tanpa Foto',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
            ],

            const SizedBox(height: 12),
            // Box Status Absen Hari Ini
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F8F5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(
                    att == null
                        ? Icons.schedule_rounded
                        : (att.hasClockedOut
                            ? Icons.task_alt_rounded
                            : Icons.work_history_rounded),
                    color: att == null ? muted : const Color(0xFF0F766E),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      att == null
                          ? 'Belum absen masuk hari ini.'
                          : (att.hasClockedOut
                              ? 'Selesai bertugas • ${formatIsoTimeWib(att.clockInTime)} – ${formatIsoTimeWib(att.clockOutTime)} (${att.durationText})'
                              : 'Sedang bertugas (${att.shiftName}) sejak ${formatIsoTimeWib(att.clockInTime)} WIB • ${att.status}'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 12),

      // Kartu Absen Dzikir Pagi & Petang
      Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Dzikir Pagi & Petang',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
            ),
            Text(
              'Ketuk untuk ceklis absen dzikir atau buka bacaan Rumaysho interaktif',
              style: TextStyle(fontSize: 11.2, color: muted),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _DzikirToggleCard(
                    title: '☀️ Dzikir Pagi',
                    checked: dz?.hasPagi == true,
                    timeText: dz?.hasPagi == true ? formatIsoTimeWib(dz!.pagiAt) : 'Ketuk ceklis',
                    color: const Color(0xFFD97706),
                    onToggle: () => vm.toggleDzikirToday('pagi'),
                    onRead: () => DzikirReaderSheet.show(context, vm: vm, initialPeriod: 'pagi'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DzikirToggleCard(
                    title: '🌆 Dzikir Petang',
                    checked: dz?.hasPetang == true,
                    timeText: dz?.hasPetang == true ? formatIsoTimeWib(dz!.petangAt) : 'Ketuk ceklis',
                    color: const Color(0xFF4F46E5),
                    onToggle: () => vm.toggleDzikirToday('petang'),
                    onRead: () => DzikirReaderSheet.show(context, vm: vm, initialPeriod: 'petang'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      const SizedBox(height: 14),
      const Padding(
        padding: EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          'Riwayat Absensi Saya (15 Terakhir)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
      ),
      if (history.isEmpty)
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hairline),
          ),
          child: Center(
            child: Text('Belum ada riwayat absensi.', style: TextStyle(color: muted)),
          ),
        )
      else
        for (final rec in history) ...[
          Builder(builder: (_) {
            final dzDay = vm.dzikirForDate(rec.dateStr);
            return Container(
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
                          '${formatYmdLongId(rec.dateStr)} • ${rec.shiftName}',
                          style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: rec.isLate
                              ? NfColors.danger.withValues(alpha: 0.14)
                              : const Color(0xFF16A34A).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          rec.status,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: rec.isLate ? NfColors.danger : const Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${formatIsoTimeWib(rec.clockInTime)} – ${rec.hasClockedOut ? formatIsoTimeWib(rec.clockOutTime) : 'Bertugas'}${rec.durationText.isNotEmpty ? ' • ${rec.durationText}' : ''}',
                    style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600),
                  ),
                  if (rec.photoInUrl.isNotEmpty ||
                      rec.photoOutUrl.isNotEmpty ||
                      dzDay?.hasPagi == true ||
                      dzDay?.hasPetang == true) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (rec.photoInUrl.isNotEmpty)
                          ActionChip(
                            label: const Text('Foto Masuk', style: TextStyle(fontSize: 10.8)),
                            avatar: const Icon(Icons.photo_rounded, size: 14),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openPhotoLightbox(
                              rec.photoInUrl,
                              'Selfie Masuk • ${rec.dateStr}',
                            ),
                          ),
                        if (rec.photoOutUrl.isNotEmpty)
                          ActionChip(
                            label: const Text('Foto Pulang', style: TextStyle(fontSize: 10.8)),
                            avatar: const Icon(Icons.photo_rounded, size: 14),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openPhotoLightbox(
                              rec.photoOutUrl,
                              'Selfie Pulang • ${rec.dateStr}',
                            ),
                          ),
                        if (dzDay?.hasPagi == true)
                          const Chip(
                            label: Text('☀️ Pagi ✓', style: TextStyle(fontSize: 10.5)),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (dzDay?.hasPetang == true)
                          const Chip(
                            label: Text('🌆 Petang ✓', style: TextStyle(fontSize: 10.5)),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
    ];
  }

  List<Widget> _buildScheduleSubTab(
    BuildContext context,
    bool isDark,
    Color cardBg,
    Color hairline,
    Color muted,
  ) {
    final vm = widget.vm;
    final today = todayWibYmd();
    final tomorrow = formatYmd(nowWib().add(const Duration(days: 1)));

    final myUpcoming = vm.mySchedules
        .where((s) => s.date.compareTo(today) >= 0)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    final teamByDate = <String, List<ScheduleRecord>>{};
    for (final s in vm.schedules) {
      if (s.date.compareTo(today) < 0) continue;
      teamByDate.putIfAbsent(s.date, () => []).add(s);
    }
    final teamDates = teamByDate.keys.toList()..sort();

    return [
      Row(
        children: [
          ChoiceChip(
            label: const Text('Jadwal Saya', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
            selected: !_schedShowAllTeam,
            onSelected: (_) => setState(() => _schedShowAllTeam = false),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Semua Tim', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
            selected: _schedShowAllTeam,
            onSelected: (_) => setState(() => _schedShowAllTeam = true),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'S1: ${vm.settings.shift1Start}–${vm.settings.shift1End} • S2: ${vm.settings.shift2Start}–${vm.settings.shift2End}',
        style: TextStyle(fontSize: 11.2, color: muted),
      ),
      const SizedBox(height: 10),
      if (!_schedShowAllTeam) ...[
        if (myUpcoming.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: hairline),
            ),
            child: Center(
              child: Text('Belum ada jadwal shift mendatang.', style: TextStyle(color: muted)),
            ),
          )
        else
          for (final s in myUpcoming.take(21)) ...[
            Builder(builder: (_) {
              final dt = DateTime.tryParse(s.date);
              final isToday = s.date == today;
              final isTomorrow = s.date == tomorrow;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isToday ? const Color(0xFF0F766E) : hairline,
                    width: isToday ? 1.6 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isToday
                            ? const Color(0xFF0F766E)
                            : const Color(0xFF0F766E).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            dt != null ? '${dt.day}' : '--',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: isToday ? Colors.white : const Color(0xFF0F766E),
                            ),
                          ),
                          Text(
                            dt != null ? shortMonthId(dt.month) : '',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: isToday ? Colors.white70 : muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                formatYmdLongId(s.date),
                                style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800),
                              ),
                              if (isToday || isTomorrow) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isToday ? const Color(0xFF0F766E) : const Color(0xFF2563EB),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    isToday ? 'HARI INI' : 'BESOK',
                                    style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            s.isNonWork
                                ? (s.note.isNotEmpty ? s.note : 'Hari libur / tidak bertugas')
                                : '${_shiftTimeLabel(s.shiftName)}${s.note.isNotEmpty ? ' • ${s.note}' : ''}',
                            style: TextStyle(fontSize: 11.4, color: muted),
                          ),
                        ],
                      ),
                    ),
                    _ShiftPill(shiftName: s.shiftName),
                  ],
                ),
              );
            }),
          ],
      ] else ...[
        if (teamDates.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: hairline),
            ),
            child: Center(child: Text('Belum ada jadwal tim.', style: TextStyle(color: muted))),
          )
        else
          for (final d in teamDates.take(14)) ...[
            Builder(builder: (_) {
              final list = teamByDate[d]!;
              final s1 = list.where((x) => x.shiftName == 'Shift 1' || x.shiftName == 'Full Day').length;
              final s2 = list.where((x) => x.shiftName == 'Shift 2' || x.shiftName == 'Full Day').length;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: d == today ? const Color(0xFF0F766E) : hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            formatYmdLongId(d),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                          ),
                        ),
                        Text(
                          'S1: $s1 • S2: $s2',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final item in list)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${item.employeeName}${vm.isMyRecord(empId: item.employeeId, empName: item.employeeName) ? ' (Saya)' : ''}',
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: vm.isMyRecord(empId: item.employeeId, empName: item.employeeName)
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            _ShiftPill(shiftName: item.shiftName),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            }),
          ],
      ],
    ];
  }
}

class _SubTabPill extends StatelessWidget {
  const _SubTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = '',
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? const Color(0xFF0F766E) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          boxShadow: selected
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 8)]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: selected
                    ? (isDark ? Colors.white : const Color(0xFF0F766E))
                    : (isDark ? NfColors.mutedDark : NfColors.mutedLight),
              ),
            ),
            if (badge.isNotEmpty) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: selected && isDark ? Colors.white : const Color(0xFF0F766E),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DzikirToggleCard extends StatelessWidget {
  const _DzikirToggleCard({
    required this.title,
    required this.checked,
    required this.timeText,
    required this.color,
    required this.onToggle,
    required this.onRead,
  });

  final String title;
  final bool checked;
  final String timeText;
  final Color color;
  final VoidCallback onToggle;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: checked ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: checked ? 0.55 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              NfMotion.tap();
              onToggle();
            },
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
                      Text(
                        checked ? '✓ $timeText WIB' : timeText,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
                      ),
                    ],
                  ),
                ),
                Icon(
                  checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: color,
                  size: 20,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: onRead,
              style: OutlinedButton.styleFrom(
                foregroundColor: color,
                side: BorderSide(color: color.withValues(alpha: 0.4)),
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Buka Bacaan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShiftPill extends StatelessWidget {
  const _ShiftPill({required this.shiftName});
  final String shiftName;

  @override
  Widget build(BuildContext context) {
    final l = shiftName.toLowerCase();
    final Color c = l.contains('1') || l.contains('pagi')
        ? const Color(0xFF0F766E)
        : (l.contains('2') || l.contains('siang')
            ? const Color(0xFF2563EB)
            : (l.contains('full')
                ? const Color(0xFF7C3AED)
                : (l == 'libur' ? const Color(0xFF64748B) : const Color(0xFFEA580C))));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        shiftName,
        style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: c),
      ),
    );
  }
}
