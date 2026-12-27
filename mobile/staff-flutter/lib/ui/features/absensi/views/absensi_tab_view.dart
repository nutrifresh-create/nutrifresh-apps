import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'dzikir_reader_sheet.dart';

/// Tab 1: Absensi GPS + Auto-Selfie Watermark + Dzikir Pagi/Petang + Riwayat + Sub-Tab Jadwal Shift (Saya / Semua Tim).
class AbsensiTabView extends StatefulWidget {
  const AbsensiTabView({
    super.key,
    required this.vm,
    required this.onJumpToAntaran,
    this.accentColor,
  });

  final StaffViewModel vm;
  final VoidCallback onJumpToAntaran;
  final Color? accentColor;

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
      final camOk = await StaffPermissionHelper.ensureCamera(
        context,
        subtitle: 'Kamera depan dipakai untuk foto selfie absensi masuk/pulang.',
      );
      if (!camOk) {
        if (mounted) {
          setState(() {
            _showNoPhotoFallback = true;
            _pendingIsClockOut = isOut;
          });
        }
        return;
      }
      if (!mounted) return;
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

          // 3. GPU Spring Sliding Segment: Absen Hari Ini | Jadwal Shift
          NfStaggeredEntrance(
            index: 0,
            child: NfSlidingSegment(
              options: const ['absen', 'jadwal'],
              labels: [
                'Absen Hari Ini',
                schedShort.isNotEmpty ? 'Jadwal ($schedShort)' : 'Jadwal Shift',
              ],
              selected: _subTab == 0 ? 'absen' : 'jadwal',
              accentColor: widget.accentColor ?? StaffTabMood.absensi.accent,
              height: 44,
              onSelect: (val) => setState(() => _subTab = val == 'absen' ? 0 : 1),
            ),
          ),
          const SizedBox(height: 14),

          AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 280)),
            switchInCurve: NfMotion.glide,
            switchOutCurve: NfMotion.exit,
            child: Column(
              key: ValueKey('absensi_sub_$_subTab'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _subTab == 0
                  ? _buildClockInView(context, isDark, cardBg, hairline, muted)
                  : _buildScheduleSubTab(context, isDark, cardBg, hairline, muted),
            ),
          ),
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
    final accent = widget.accentColor ?? StaffTabMood.absensi.accent;
    final gradStart = Color.lerp(accent, Colors.white, 0.08)!;
    final gradEnd = Color.lerp(accent, NfColors.obsidian, 0.28)!;
    final solidAccent = accent;

    const shiftMeta = <({String name, Color color, IconData icon})>[
      (name: 'Shift 1', color: Color(0xFF0D7A5F), icon: Icons.wb_sunny_rounded),
      (name: 'Shift 2', color: Color(0xFF0284C7), icon: Icons.wb_twilight_rounded),
      (name: 'Magang Pagi', color: Color(0xFFD97706), icon: Icons.school_rounded),
      (name: 'Magang Siang', color: Color(0xFF7C3AED), icon: Icons.auto_stories_rounded),
    ];

    return [
      // Kartu Utama Absensi bergaya Kartu Member (Gradien dinamis mencolok + panel kaca internal!)
      NfStaggeredEntrance(
        index: 1,
        child: AnimatedContainer(
          duration: NfMotion.d(const Duration(milliseconds: 900)),
          curve: Curves.easeInOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [gradStart, gradEnd],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: solidAccent.withValues(alpha: isDark ? 0.42 : 0.30),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                // Aksen cahaya melingkar halus ala kartu VIP/Member
                Positioned(
                  right: -28,
                  top: -28,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Positioned(
                  left: -26,
                  bottom: -34,
                  child: Container(
                    width: 108,
                    height: 108,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.05),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Baris Atas 1:1 Kartu Member: Badge Shift Emas + Tanggal + Pill Kaca Ganti Shift
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: att != null && att.hasClockedOut
                                  ? const Color(0xFF4ADE80)
                                  : const Color(0xFFFBBF24),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  att != null && att.hasClockedOut
                                      ? Icons.verified_rounded
                                      : Icons.fingerprint_rounded,
                                  size: 12,
                                  color: const Color(0xFF3B2A00),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  att != null && att.hasClockedOut
                                      ? 'SELESAI'
                                      : _activeShift.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.3,
                                    color: Color(0xFF3B2A00),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  formatFullDateId(_now),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${_shiftTimeLabel(_activeShift)} WIB',
                                  style: const TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (att == null)
                            NfPressScale(
                              onTap: () {
                                NfMotion.tap();
                                setState(
                                  () => _showShiftPicker = !_showShiftPicker,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5.5,
                                ),
                                decoration: BoxDecoration(
                                  color: _showShiftPicker
                                      ? const Color(0xFFFBBF24)
                                      : Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _showShiftPicker
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.tune_rounded,
                                      size: 13.5,
                                      color: _showShiftPicker
                                          ? const Color(0xFF3B2A00)
                                          : Colors.white,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _showShiftPicker ? 'Tutup' : 'Ganti Shift',
                                      style: TextStyle(
                                        color: _showShiftPicker
                                            ? const Color(0xFF3B2A00)
                                            : Colors.white,
                                        fontSize: 10.6,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),

                      // Grid 2x2 Pemilih Shift Kaca Transparan
                      AnimatedSize(
                        duration: NfMotion.d(NfMotion.medium),
                        curve: NfMotion.glide,
                        child: (_showShiftPicker && att == null)
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Column(
                                  children: [
                                    for (var row = 0; row < 2; row++) ...[
                                      if (row > 0) const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          for (var col = 0; col < 2; col++) ...[
                                            if (col > 0) const SizedBox(width: 8),
                                            Expanded(
                                              child: Builder(builder: (_) {
                                                final sm =
                                                    shiftMeta[row * 2 + col];
                                                final sel =
                                                    _activeShift == sm.name;
                                                return NfPressScale(
                                                  onTap: () => setState(() {
                                                    _selectedShift = sm.name;
                                                    _showShiftPicker = false;
                                                  }),
                                                  child: AnimatedContainer(
                                                    duration: NfMotion.d(
                                                      NfMotion.fast,
                                                    ),
                                                    padding:
                                                        const EdgeInsets.all(10),
                                                    decoration: BoxDecoration(
                                                      color: sel
                                                          ? const Color(0xFFFBBF24)
                                                          : Colors.white
                                                              .withValues(
                                                                alpha: 0.14,
                                                              ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            14,
                                                          ),
                                                      border: Border.all(
                                                        color: sel
                                                            ? Colors.white
                                                                .withValues(
                                                                  alpha: 0.5,
                                                                )
                                                            : Colors.white
                                                                .withValues(
                                                                  alpha: 0.18,
                                                                ),
                                                        width: 1.2,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Container(
                                                          width: 28,
                                                          height: 28,
                                                          decoration:
                                                              BoxDecoration(
                                                            color: sel
                                                                ? const Color(
                                                                        0xFF3B2A00)
                                                                    .withValues(
                                                                      alpha: 0.12,
                                                                    )
                                                                : Colors.white
                                                                    .withValues(
                                                                      alpha: 0.16,
                                                                    ),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(9),
                                                          ),
                                                          child: Icon(
                                                            sm.icon,
                                                            size: 15,
                                                            color: sel
                                                                ? const Color(
                                                                    0xFF3B2A00,
                                                                  )
                                                                : Colors.white,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(
                                                                sm.name,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: TextStyle(
                                                                  fontSize: 11.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w900,
                                                                  color: sel
                                                                      ? const Color(
                                                                          0xFF3B2A00,
                                                                        )
                                                                      : Colors
                                                                          .white,
                                                                ),
                                                              ),
                                                              Text(
                                                                _shiftTimeLabel(
                                                                  sm.name,
                                                                ),
                                                                style: TextStyle(
                                                                  fontSize: 10,
                                                                  color: sel
                                                                      ? const Color(
                                                                              0xFF3B2A00)
                                                                          .withValues(
                                                                            alpha:
                                                                                0.78,
                                                                          )
                                                                      : Colors
                                                                          .white
                                                                          .withValues(
                                                                            alpha:
                                                                                0.78,
                                                                          ),
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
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
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      const SizedBox(height: 12),

                      // Panel Kaca Status GPS + Tombol Cek GPS yang proporsional (tidak menyaingi tombol utama!)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: gps.withinRadius
                                ? const Color(0xFF4ADE80).withValues(alpha: 0.45)
                                : Colors.white.withValues(alpha: 0.20),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: gps.withinRadius
                                    ? const Color(0xFF4ADE80)
                                        .withValues(alpha: 0.24)
                                    : (gps.hasCoords ||
                                            gps.errorMessage.isNotEmpty
                                        ? const Color(0xFFFCA5A5)
                                            .withValues(alpha: 0.24)
                                        : Colors.white.withValues(alpha: 0.16)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                gps.withinRadius
                                    ? Icons.verified_rounded
                                    : Icons.my_location_rounded,
                                size: 18,
                                color: gps.withinRadius
                                    ? const Color(0xFF86EFAC)
                                    : (gps.hasCoords ||
                                            gps.errorMessage.isNotEmpty
                                        ? const Color(0xFFFECACA)
                                        : Colors.white),
                              ),
                            ),
                            const SizedBox(width: 10),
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
                                                    ? 'Di Dalam Radius (${gps.distanceMeters!.round()}m / ${geo.radiusMeters.round()}m)'
                                                    : 'Di Luar Radius (${gps.distanceMeters!.round()}m • maks ${geo.radiusMeters.round()}m)')
                                                : 'GPS belum diperiksa')),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.6,
                                      fontWeight: FontWeight.w800,
                                      color: gps.withinRadius
                                          ? const Color(0xFFBBF7D0)
                                          : (gps.errorMessage.isNotEmpty ||
                                                  gps.hasCoords
                                              ? const Color(0xFFFEE2E2)
                                              : Colors.white),
                                    ),
                                  ),
                                  if (gps.accuracyMeters != null)
                                    Text(
                                      '${geo.name} • Akurasi ±${gps.accuracyMeters!.round()}m',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.4,
                                        color:
                                            Colors.white.withValues(alpha: 0.80),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            NfPressScale(
                              onTap: gps.checking
                                  ? null
                                  : () async {
                                      final ok =
                                          await StaffPermissionHelper.ensureLocation(
                                        context,
                                        subtitle:
                                            'GPS dibutuhkan untuk memverifikasi jarak radius toko saat absensi.',
                                      );
                                      if (ok && mounted) {
                                        await vm.refreshGps();
                                      }
                                    },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10.5,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: gps.withinRadius
                                      ? Colors.white.withValues(alpha: 0.20)
                                      : Colors.white.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: Colors.white.withValues(
                                      alpha: gps.withinRadius ? 0.28 : 0.0,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.gps_fixed_rounded,
                                      size: 12.5,
                                      color: gps.withinRadius
                                          ? Colors.white
                                          : gradEnd,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      gps.checking ? 'Cek...' : 'Cek GPS',
                                      style: TextStyle(
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w900,
                                        color: gps.withinRadius
                                            ? Colors.white
                                            : gradEnd,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Info Jadwal Hari Ini (jika ada)
                      if (vm.todaySchedule != null) ...[
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: vm.todaySchedule!.isNonWork
                                ? const Color(0xFFFBBF24).withValues(alpha: 0.24)
                                : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: vm.todaySchedule!.isNonWork
                                  ? const Color(0xFFFBBF24)
                                      .withValues(alpha: 0.48)
                                  : Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.event_available_rounded,
                                size: 16,
                                color: vm.todaySchedule!.isNonWork
                                    ? const Color(0xFFFDE047)
                                    : Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  vm.todaySchedule!.isNonWork
                                      ? 'Jadwal hari ini: ${vm.todaySchedule!.shiftName}. Masuk darurat wajib isi alasan.'
                                      : 'Jadwal hari ini: ${vm.todaySchedule!.shiftName}${vm.todaySchedule!.note.isNotEmpty ? ' • ${vm.todaySchedule!.note}' : ''}',
                                  style: const TextStyle(
                                    fontSize: 11.4,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Banner Alasan Ringkas Kaca Transparan
                      if (att == null) ...[
                        const SizedBox(height: 9),
                        NfPressScale(
                          onTap: () => setState(
                            () => _showReasonDrawer = !_showReasonDrawer,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: _needsReason
                                  ? const Color(0xFFFBBF24)
                                      .withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _needsReason
                                    ? const Color(0xFFFBBF24)
                                        .withValues(alpha: 0.55)
                                    : Colors.white.withValues(alpha: 0.15),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _needsReason
                                      ? Icons.warning_amber_rounded
                                      : Icons.edit_note_rounded,
                                  size: 17,
                                  color: _needsReason
                                      ? const Color(0xFFFDE047)
                                      : Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _reasonCtrl.text.trim().isNotEmpty
                                        ? 'Alasan: ${_reasonCtrl.text.trim()}'
                                        : (_isLateNow
                                            ? 'Lewat toleransi ${vm.settings.lateToleranceMinutes} mnt • Ketuk isi alasan'
                                            : (_isScheduleMismatch
                                                ? 'Shift beda dari jadwal • Ketuk isi alasan'
                                                : 'Tambah catatan / alasan absen (opsional)')),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: _needsReason
                                          ? const Color(0xFFFEF08A)
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _showReasonDrawer
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ],
                            ),
                          ),
                        ),
                        AnimatedSize(
                          duration: NfMotion.d(NfMotion.medium),
                          curve: NfMotion.glide,
                          child: _showReasonDrawer
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 9),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final r in _quickReasons)
                                            Builder(builder: (_) {
                                              final sel =
                                                  _reasonCtrl.text.trim() == r;
                                              return NfPressScale(
                                                onTap: () => setState(
                                                  () => _reasonCtrl.text = r,
                                                ),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 10,
                                                    vertical: 5.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: sel
                                                        ? Colors.white
                                                        : Colors.white
                                                            .withValues(
                                                              alpha: 0.16,
                                                            ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      999,
                                                    ),
                                                    border: Border.all(
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: sel ? 0.9 : 0.22,
                                                      ),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    r,
                                                    style: TextStyle(
                                                      fontSize: 10.8,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: sel
                                                          ? gradEnd
                                                          : Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          'Alasan Keterlambatan / Beda Jadwal',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.90),
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      TextField(
                                        controller: _reasonCtrl,
                                        onChanged: (_) => setState(() {}),
                                        style: const TextStyle(
                                          color: NfColors.inkLight,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        decoration: InputDecoration(
                                          hintText:
                                              'Contoh: Macet di jalan / ganti shift rekan',
                                          hintStyle: TextStyle(
                                            color: NfColors.mutedLight
                                                .withValues(alpha: 0.85),
                                            fontSize: 11.8,
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          isDense: true,
                                          filled: true,
                                          fillColor: Colors.white
                                              .withValues(alpha: 0.96),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(13),
                                            borderSide: BorderSide.none,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Tombol Aksi Utama: Aksi aktif tampil putih solid kontras tinggi di atas semua warna mood!
                      Row(
                        children: [
                          Expanded(
                            child: _HeroClockButton(
                              label: 'Absen Masuk',
                              icon: Icons.camera_alt_rounded,
                              primaryAccent: gradEnd,
                              isPrimaryAction: att == null,
                              loading: _submitting && !_pendingIsClockOut,
                              disabled: att != null || !gps.withinRadius,
                              onTap: () {
                                if (_needsReason &&
                                    _reasonCtrl.text.trim().isEmpty) {
                                  setState(() => _showReasonDrawer = true);
                                }
                                _handleClockAction(isOut: false);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _HeroClockButton(
                              label: 'Absen Pulang',
                              icon: Icons.logout_rounded,
                              primaryAccent: gradEnd,
                              isPrimaryAction: att != null && !att.hasClockedOut,
                              loading: _submitting && _pendingIsClockOut,
                              disabled: att == null ||
                                  att.hasClockedOut ||
                                  !gps.withinRadius,
                              onTap: () => _handleClockAction(isOut: true),
                            ),
                          ),
                        ],
                      ),

                      if (_showNoPhotoFallback) ...[
                        const SizedBox(height: 10),
                        _HeroClockButton(
                          label: _pendingIsClockOut
                              ? 'Lanjut Absen Pulang Tanpa Foto'
                              : 'Lanjut Absen Masuk Tanpa Foto',
                          icon: Icons.bolt_rounded,
                          primaryAccent: const Color(0xFFB45309),
                          isPrimaryAction: true,
                          loading: _submitting,
                          disabled: false,
                          height: 44,
                          onTap: () => _handleClockAction(
                            isOut: _pendingIsClockOut,
                            skipCamera: true,
                          ),
                        ),
                      ],

                      const SizedBox(height: 11),
                      Divider(
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                      const SizedBox(height: 9),
                      // Status Ringkas Tanpa Kotak Bersarang (bersih & informatif!)
                      Row(
                        children: [
                          if (att != null && att.hasClockedOut)
                            const NfStrokeCheckmark(
                              size: 18,
                              color: Color(0xFF86EFAC),
                            )
                          else
                            Icon(
                              att == null
                                  ? (gps.withinRadius
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.location_off_outlined)
                                  : Icons.work_history_rounded,
                              size: 15.5,
                              color: att == null
                                  ? (gps.withinRadius
                                      ? const Color(0xFF86EFAC)
                                      : Colors.white.withValues(alpha: 0.85))
                                  : const Color(0xFFFDE047),
                            ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              att == null
                                  ? (gps.withinRadius
                                      ? 'GPS terverifikasi • Siap Absen Masuk sekarang.'
                                      : 'Dekati lokasi toko (maks ${geo.radiusMeters.round()}m) untuk mengaktifkan Absen Masuk.')
                                  : (att.hasClockedOut
                                      ? 'Selesai bertugas • ${formatIsoTimeWib(att.clockInTime)} – ${formatIsoTimeWib(att.clockOutTime)} (${att.durationText})'
                                      : 'Bertugas (${att.shiftName}) sejak ${formatIsoTimeWib(att.clockInTime)} WIB • ${att.status}'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),

      const SizedBox(height: 14),

      // Kartu Absen Dzikir Pagi & Petang Penuh Warna + Spring Checkbox
      NfStaggeredEntrance(
        index: 2,
        child: StaffCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StaffSectionHeader(
                title: 'Dzikir Pagi & Petang',
                subtitle: 'Ketuk ceklis absen atau buka bacaan Rumaysho',
                badge:
                    '${(dz?.hasPagi == true ? 1 : 0) + (dz?.hasPetang == true ? 1 : 0)}/2',
                color: const Color(0xFFD97706),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _DzikirToggleCard(
                      title: 'Dzikir Pagi',
                      icon: Icons.wb_sunny_rounded,
                      checked: dz?.hasPagi == true,
                      timeText: dz?.hasPagi == true
                          ? '${formatIsoTimeWib(dz!.pagiAt)} WIB'
                          : 'Belum diceklis',
                      gradient: const [Color(0xFFF59E0B), Color(0xFFEA580C)],
                      onToggle: () => vm.toggleDzikirToday('pagi'),
                      onRead: () => DzikirReaderSheet.show(
                        context,
                        vm: vm,
                        initialPeriod: 'pagi',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DzikirToggleCard(
                      title: 'Dzikir Petang',
                      icon: Icons.nights_stay_rounded,
                      checked: dz?.hasPetang == true,
                      timeText: dz?.hasPetang == true
                          ? '${formatIsoTimeWib(dz!.petangAt)} WIB'
                          : 'Belum diceklis',
                      gradient: const [Color(0xFF6366F1), Color(0xFF4338CA)],
                      onToggle: () => vm.toggleDzikirToday('petang'),
                      onRead: () => DzikirReaderSheet.show(
                        context,
                        vm: vm,
                        initialPeriod: 'petang',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),

      const SizedBox(height: 16),
      NfStaggeredEntrance(
        index: 3,
        child: Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: StaffSectionHeader(
            title: 'Riwayat Absensi Saya',
            badge: '${history.length} Terakhir',
            color: accent,
          ),
        ),
      ),
      if (history.isEmpty)
        NfStaggeredEntrance(
          index: 4,
          child: StaffEmptyCard(
            icon: Icons.history_toggle_off_rounded,
            title: 'Belum ada riwayat absensi',
            subtitle: 'Catatan absen masuk, pulang, dan dzikir Anda akan tampil rapi di sini.',
            color: accent,
          ),
        )
      else
        for (var idx = 0; idx < history.length; idx++) ...[
          NfStaggeredEntrance(
            index: 4 + idx,
            child: Builder(builder: (_) {
              final rec = history[idx];
              final dzDay = vm.dzikirForDate(rec.dateStr);
              return Container(
                margin: const EdgeInsets.only(bottom: 9),
                child: StaffCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          StaffSquircleIcon(
                            icon: rec.isLate
                                ? Icons.schedule_rounded
                                : Icons.check_circle_rounded,
                            color: rec.isLate
                                ? NfColors.danger
                                : const Color(0xFF16A34A),
                            size: 34,
                            iconSize: 18,
                            radius: 10,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${formatYmdLongId(rec.dateStr)} • ${rec.shiftName}',
                                  style: const TextStyle(
                                    fontSize: 12.6,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${formatIsoTimeWib(rec.clockInTime)} – ${rec.hasClockedOut ? formatIsoTimeWib(rec.clockOutTime) : 'Bertugas'}${rec.durationText.isNotEmpty ? ' • ${rec.durationText}' : ''}',
                                  style: TextStyle(
                                    fontSize: 11.4,
                                    color: muted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: (rec.isLate
                                      ? NfColors.danger
                                      : const Color(0xFF16A34A))
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              rec.status,
                              style: TextStyle(
                                fontSize: 10.2,
                                fontWeight: FontWeight.w800,
                                color: rec.isLate
                                    ? NfColors.danger
                                    : const Color(0xFF15803D),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (rec.photoInUrl.isNotEmpty ||
                          rec.photoOutUrl.isNotEmpty ||
                          dzDay?.hasPagi == true ||
                          dzDay?.hasPetang == true) ...[
                        const SizedBox(height: 9),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (rec.photoInUrl.isNotEmpty)
                              StaffPillChip(
                                label: 'Foto Masuk',
                                icon: Icons.photo_camera_rounded,
                                selected: false,
                                color: accent,
                                compact: true,
                                onTap: () => _openPhotoLightbox(
                                  rec.photoInUrl,
                                  'Selfie Masuk • ${rec.dateStr}',
                                ),
                              ),
                            if (rec.photoOutUrl.isNotEmpty)
                              StaffPillChip(
                                label: 'Foto Pulang',
                                icon: Icons.photo_camera_back_rounded,
                                selected: false,
                                color: NfColors.sky,
                                compact: true,
                                onTap: () => _openPhotoLightbox(
                                  rec.photoOutUrl,
                                  'Selfie Pulang • ${rec.dateStr}',
                                ),
                              ),
                            if (dzDay?.hasPagi == true)
                              StaffPillChip(
                                label: 'Pagi ✓',
                                icon: Icons.wb_sunny_rounded,
                                selected: false,
                                color: const Color(0xFFD97706),
                                compact: true,
                                onTap: () {},
                              ),
                            if (dzDay?.hasPetang == true)
                              StaffPillChip(
                                label: 'Petang ✓',
                                icon: Icons.nights_stay_rounded,
                                selected: false,
                                color: const Color(0xFF4F46E5),
                                compact: true,
                                onTap: () {},
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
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
    final accent = widget.accentColor ?? StaffTabMood.absensi.accent;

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
      NfSlidingSegment(
        options: const ['mine', 'team'],
        labels: const ['Jadwal Saya', 'Semua Tim Cabang'],
        selected: _schedShowAllTeam ? 'team' : 'mine',
        accentColor: accent,
        height: 40,
        onSelect: (v) => setState(() => _schedShowAllTeam = v == 'team'),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          'Jam Shift • S1: ${vm.settings.shift1Start}–${vm.settings.shift1End} • S2: ${vm.settings.shift2Start}–${vm.settings.shift2End} WIB',
          style: TextStyle(
            fontSize: 11.2,
            fontWeight: FontWeight.w700,
            color: isDark ? NfColors.mint : accent,
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (!_schedShowAllTeam) ...[
        if (myUpcoming.isEmpty)
          StaffEmptyCard(
            icon: Icons.calendar_month_rounded,
            title: 'Belum ada jadwal shift mendatang',
            subtitle: 'Jadwal shift yang disusun Kepala Toko atau Owner akan muncul otomatis di sini.',
            color: accent,
          )
        else
          for (var i = 0; i < myUpcoming.take(21).length; i++) ...[
            NfStaggeredEntrance(
              index: i,
              child: Builder(builder: (_) {
                final s = myUpcoming[i];
                final dt = DateTime.tryParse(s.date);
                final isToday = s.date == today;
                final isTomorrow = s.date == tomorrow;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: StaffCard(
                    padding: const EdgeInsets.all(13),
                    radius: 18,
                    borderColor: isToday ? accent : null,
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: isToday
                                ? LinearGradient(
                                    colors: [
                                      Color.lerp(accent, Colors.white, 0.12)!,
                                      accent,
                                    ],
                                  )
                                : null,
                            color: isToday
                                ? null
                                : accent.withValues(alpha: 0.12),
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
                                  color: isToday ? Colors.white : accent,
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
                                  Flexible(
                                    child: Text(
                                      formatYmdLongId(s.date),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.6,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (isToday || isTomorrow) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isToday
                                            ? accent
                                            : const Color(0xFF2563EB),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        isToday ? 'HARI INI' : 'BESOK',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                s.isNonWork
                                    ? (s.note.isNotEmpty
                                        ? s.note
                                        : 'Hari libur / tidak bertugas')
                                    : '${_shiftTimeLabel(s.shiftName)}${s.note.isNotEmpty ? ' • ${s.note}' : ''}',
                                style: TextStyle(fontSize: 11.4, color: muted),
                              ),
                            ],
                          ),
                        ),
                        _ShiftPill(shiftName: s.shiftName),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ],
      ] else ...[
        if (teamDates.isEmpty)
          StaffEmptyCard(
            icon: Icons.groups_rounded,
            title: 'Belum ada jadwal tim cabang',
            subtitle: 'Susun jadwal mingguan di tab Tim agar seluruh anggota cabang dapat melihatnya.',
            color: accent,
          )
        else
          for (var i = 0; i < teamDates.take(14).length; i++) ...[
            NfStaggeredEntrance(
              index: i,
              child: Builder(builder: (_) {
                final d = teamDates[i];
                final list = teamByDate[d]!;
                final s1 = list
                    .where((x) =>
                        x.shiftName == 'Shift 1' || x.shiftName == 'Full Day')
                    .length;
                final s2 = list
                    .where((x) =>
                        x.shiftName == 'Shift 2' || x.shiftName == 'Full Day')
                    .length;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: StaffCard(
                    padding: const EdgeInsets.all(13),
                    radius: 18,
                    borderColor: d == today ? accent : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                formatYmdLongId(d),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                'S1: $s1 • S2: $s2',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final item in list)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3.5),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.employeeName}${vm.isMyRecord(empId: item.employeeId, empName: item.employeeName) ? ' (Saya)' : ''}',
                                    style: TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: vm.isMyRecord(
                                        empId: item.employeeId,
                                        empName: item.employeeName,
                                      )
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
                  ),
                );
              }),
            ),
          ],
      ],
    ];
  }
}

class _DzikirToggleCard extends StatelessWidget {
  const _DzikirToggleCard({
    required this.title,
    required this.icon,
    required this.checked,
    required this.timeText,
    required this.gradient,
    required this.onToggle,
    required this.onRead,
  });

  final String title;
  final IconData icon;
  final bool checked;
  final String timeText;
  final List<Color> gradient;
  final VoidCallback onToggle;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final c = gradient.first;
    return AnimatedContainer(
      duration: NfMotion.d(NfMotion.medium),
      curve: NfMotion.glide,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: checked
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              )
            : null,
        color: checked
            ? null
            : c.withValues(alpha: isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: checked ? Colors.transparent : c.withValues(alpha: 0.24),
        ),
        boxShadow: checked
            ? [
                BoxShadow(
                  color: gradient.last.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: checked
                      ? Colors.white.withValues(alpha: 0.22)
                      : c.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: checked ? Colors.white : c,
                ),
              ),
              const Spacer(),
              NfSpringCheckbox(
                value: checked,
                activeColor: checked ? const Color(0xFF16A34A) : c,
                onChanged: onToggle,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: checked ? Colors.white : null,
            ),
          ),
          Text(
            timeText,
            style: TextStyle(
              fontSize: 10.6,
              fontWeight: FontWeight.w700,
              color: checked ? Colors.white.withValues(alpha: 0.88) : c,
            ),
          ),
          const SizedBox(height: 10),
          NfPressScale(
            onTap: onRead,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: checked
                    ? Colors.white.withValues(alpha: 0.20)
                    : (isDark ? NfColors.cardDark : Colors.white),
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                'Baca Dzikir →',
                style: TextStyle(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                  color: checked ? Colors.white : c,
                ),
              ),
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

/// Tombol aksi Absen Masuk / Pulang:
/// - Aksi utama yang siap ditekan tampil **putih solid** berbayangan lembut agar kontras tajam di semua warna mood.
/// - Aksi utama yang menunggu GPS tampil **kaca terang berbingkai tegas** (terbedakan jelas dari tombol sekunder nonaktif).
class _HeroClockButton extends StatelessWidget {
  const _HeroClockButton({
    required this.label,
    required this.icon,
    required this.primaryAccent,
    required this.onTap,
    this.isPrimaryAction = false,
    this.loading = false,
    this.disabled = false,
    this.height = 46,
  });

  final String label;
  final IconData icon;
  final Color primaryAccent;
  final VoidCallback? onTap;
  final bool isPrimaryAction;
  final bool loading;
  final bool disabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isOff = disabled || onTap == null;
    final active = !isOff && !loading;
    final solidWhite = !isOff && isPrimaryAction;
    final fgColor = solidWhite
        ? primaryAccent
        : Colors.white.withValues(
            alpha: isOff ? (isPrimaryAction ? 0.84 : 0.56) : 1.0,
          );
    return NfPressScale(
      onTap: active ? onTap : null,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: solidWhite
              ? Colors.white
              : Colors.white.withValues(
                  alpha: isOff ? (isPrimaryAction ? 0.22 : 0.10) : 0.24,
                ),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: solidWhite
                ? Colors.white
                : Colors.white.withValues(
                    alpha: isOff ? (isPrimaryAction ? 0.40 : 0.16) : 0.42,
                  ),
            width: isPrimaryAction ? 1.25 : 1.0,
          ),
          boxShadow: solidWhite
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: NfMotion.d(NfMotion.fast),
            child: loading
                ? NfFruitMorphLoader(
                    key: const ValueKey('hero_btn_load'),
                    size: 20,
                    strokeWidth: 2.0,
                    color: solidWhite ? primaryAccent : Colors.white,
                  )
                : Row(
                    key: ValueKey('$label-$isOff-$isPrimaryAction'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 17, color: fgColor),
                      const SizedBox(width: 6.5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fgColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 12.8,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
