import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Popout pembaruan APK NutriFresh POS di dalam aplikasi (*in-app OTA*) —
/// desain gradien botani seragam 1:1 dengan NutriFresh Customer & Staff.
class PosUpdateDialog extends StatefulWidget {
  const PosUpdateDialog({
    super.key,
    required this.info,
  });

  final PosUpdateInfo info;

  static Future<void> show(
    BuildContext context, {
    required PosUpdateInfo info,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: !info.force,
      barrierLabel: 'Pembaruan NutriFresh POS',
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: NfMotion.d(const Duration(milliseconds: 300)),
      pageBuilder: (_, __, ___) => PosUpdateDialog(info: info),
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: NfMotion.spring,
          reverseCurve: NfMotion.exit,
        );
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  static Future<void> showUpToDate(
    BuildContext context, {
    required String localVersionName,
    required int localVersionCode,
  }) {
    final dispVer = localVersionName.startsWith('v')
        ? localVersionName
        : 'v$localVersionName';
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: NfColors.emerald.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.verified_rounded,
                      color: NfColors.emerald,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Aplikasi Sudah Terbaru',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'NutriFresh POS $dispVer (build $localVersionCode)',
                          style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Saat versi baru tersedia, popout pembaruan akan muncul otomatis dan langsung terpasang di dalam aplikasi tanpa perlu uninstall.',
                style: TextStyle(fontSize: 12.8, color: muted, height: 1.45),
              ),
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: NfColors.forest,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  'Mengerti',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  State<PosUpdateDialog> createState() => _PosUpdateDialogState();
}

enum _PosOtaPhase { ready, downloading, awaitingPermission, readyToInstall, error }

class _PosUpdateDialogState extends State<PosUpdateDialog>
    with WidgetsBindingObserver {
  _PosOtaPhase _phase = _PosOtaPhase.ready;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String _statusText = '';
  String? _errorText;
  String? _downloadedPath;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _cancelled = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _phase == _PosOtaPhase.awaitingPermission &&
        _downloadedPath != null &&
        mounted) {
      _resumeInstallAfterPermission();
    }
  }

  Future<void> _resumeInstallAfterPermission() async {
    final allowed = await PosUpdateService.instance.canRequestPackageInstalls();
    if (!mounted) return;
    if (allowed) {
      await _triggerNativeInstall(_downloadedPath!);
    }
  }

  String _fmtMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _startUpdate() async {
    if (!PosUpdateService.supportsInAppUpdate) {
      await nfOpenExternalUrl(context, PosConfig.downloadPageUrl);
      return;
    }

    if (_phase == _PosOtaPhase.awaitingPermission) {
      NfMotion.tap();
      try {
        await PosUpdateService.instance.openUnknownSourcesSettings();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _phase = _PosOtaPhase.error;
          _errorText = 'Gagal membuka pengaturan izin: $e';
        });
      }
      return;
    }

    if (_phase == _PosOtaPhase.readyToInstall && _downloadedPath != null) {
      NfMotion.tap();
      await _triggerNativeInstall(_downloadedPath!);
      return;
    }

    if (_phase == _PosOtaPhase.downloading) return;

    NfMotion.tap();
    _cancelled = false;
    setState(() {
      _phase = _PosOtaPhase.downloading;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorText = null;
      _statusText = 'Menghubungkan ke server NutriFresh...';
    });

    try {
      final path = await PosUpdateService.instance.downloadApk(
        apkUrl: widget.info.apkUrl,
        versionName: widget.info.remoteVersionName,
        isCancelled: () => _cancelled || !mounted,
        onProgress: (received, total) {
          if (!mounted || _cancelled) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
            if (total > 0) {
              _statusText =
                  'Mengunduh ${_fmtMb(received)} / ${_fmtMb(total)} MB';
            } else {
              _statusText = 'Mengunduh ${_fmtMb(received)} MB...';
            }
          });
        },
      );
      if (!mounted || _cancelled) return;
      _downloadedPath = path;

      final canInstall =
          await PosUpdateService.instance.canRequestPackageInstalls();
      if (!mounted) return;
      if (!canInstall) {
        setState(() {
          _phase = _PosOtaPhase.awaitingPermission;
          _statusText = 'Unduhan selesai! Aktifkan izin pemasangan sekali saja.';
        });
        return;
      }

      await _triggerNativeInstall(path);
    } catch (e) {
      if (!mounted) return;
      if (_cancelled) {
        setState(() {
          _phase = _PosOtaPhase.ready;
          _statusText = '';
        });
        return;
      }
      setState(() {
        _phase = _PosOtaPhase.error;
        _errorText = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
    }
  }

  Future<void> _triggerNativeInstall(String path) async {
    setState(() {
      _phase = _PosOtaPhase.readyToInstall;
      _statusText = PosUpdateService.isDesktopPlatform ? 'Menjalankan installer desktop...' : 'Membuka pemasang Android...';
    });
    try {
      await PosUpdateService.instance.installApk(path);
      if (!mounted) return;
      setState(() {
        _statusText =
            PosUpdateService.isDesktopPlatform ? 'Installer telah dibuka! Ikuti petunjuk singkat untuk menyelesaikan pembaruan.' : 'Ketuk "Update" / "Pasang" pada popout Android untuk menyelesaikan.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _PosOtaPhase.error;
        _errorText = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
    }
  }

  Future<void> _dismissLater() async {
    NfMotion.tap();
    await PosUpdateService.instance.markDismissed(widget.info.remoteVersionCode);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final info = widget.info;
    final isLocked = info.force || _phase == _PosOtaPhase.downloading;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    final progress = (_totalBytes > 0)
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : (_phase == _PosOtaPhase.readyToInstall ||
                _phase == _PosOtaPhase.awaitingPermission)
            ? 1.0
            : null;
    final pctInt = progress != null ? (progress * 100).round() : 0;

    final String primaryLabel = switch (_phase) {
      _PosOtaPhase.downloading => 'Mengunduh Pembaruan...',
      _PosOtaPhase.awaitingPermission => 'Aktifkan Izin Instalasi',
      _PosOtaPhase.readyToInstall => 'Pasang Pembaruan Sekarang',
      _PosOtaPhase.error => 'Coba Unduh Lagi',
      _PosOtaPhase.ready => 'Perbarui Sekarang',
    };

    final IconData primaryIcon = switch (_phase) {
      _PosOtaPhase.downloading => Icons.downloading_rounded,
      _PosOtaPhase.awaitingPermission => Icons.admin_panel_settings_rounded,
      _PosOtaPhase.readyToInstall => Icons.system_update_rounded,
      _PosOtaPhase.error => Icons.refresh_rounded,
      _PosOtaPhase.ready => Icons.download_rounded,
    };

    return PopScope(
      canPop: !isLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !info.force) {
          PosUpdateService.instance.markDismissed(info.remoteVersionCode);
        }
      },
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 392),
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: hairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 36,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header gradien botani seragam NutriFresh
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF166534),
                              Color(0xFF0E3B28),
                            ],
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.22),
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.cloud_download_rounded,
                                    color: Color(0xFFBEF264),
                                    size: 23,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        info.force
                                            ? 'PEMBARUAN WAJIB'
                                            : 'PEMBARUAN TERSEDIA',
                                        style: const TextStyle(
                                          color: Color(0xFFBEF264),
                                          fontSize: 10.2,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'Versi Baru NutriFresh POS Siap!',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16.2,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    info.displayLocalVersion,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.82),
                                      fontSize: 11.4,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 7),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 13,
                                      color: Colors.white70,
                                    ),
                                  ),
                                  Text(
                                    info.displayRemoteVersion,
                                    style: const TextStyle(
                                      color: Color(0xFFBEF264),
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Isi: Catatan rilis + Jaminan tanpa uninstall + Progres in-app
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? NfColors.elevatedDark
                                    : const Color(0xFFF6F9F6),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: hairline),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'YANG BARU DI VERSI INI',
                                    style: TextStyle(
                                      fontSize: 10.2,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.6,
                                      color: isDark
                                          ? NfColors.mint
                                          : NfColors.emerald,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxHeight: 150),
                                    child: SingleChildScrollView(
                                      physics: const BouncingScrollPhysics(),
                                      child: Text(
                                        info.notes.isNotEmpty
                                            ? info.notes
                                            : 'Pembaruan fitur kasir terbaru, animasi lebih halus, cetak struk & performa lebih stabil.',
                                        style: const TextStyle(
                                          fontSize: 12.2,
                                          height: 1.45,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 1.5),
                                  child: Icon(
                                    Icons.verified_user_rounded,
                                    size: 15,
                                    color: Color(0xFF16A34A),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'Update langsung di dalam aplikasi tanpa uninstall — data shift, keranjang & printer Bluetooth Anda tetap aman.',
                                    style: TextStyle(
                                      fontSize: 11.3,
                                      height: 1.38,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // Progres unduhan in-app
                            AnimatedSize(
                              duration: NfMotion.d(const Duration(milliseconds: 280)),
                              curve: NfMotion.glide,
                              child: (_phase == _PosOtaPhase.downloading ||
                                      _phase == _PosOtaPhase.readyToInstall ||
                                      _phase == _PosOtaPhase.awaitingPermission)
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  _statusText,
                                                  style: const TextStyle(
                                                    fontSize: 11.6,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if (progress != null)
                                                Text(
                                                  '$pctInt%',
                                                  style: TextStyle(
                                                    fontSize: 12.6,
                                                    fontWeight: FontWeight.w900,
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                    color: isDark
                                                        ? NfColors.mint
                                                        : NfColors.emerald,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 7),
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(99),
                                            child: LinearProgressIndicator(
                                              value: progress,
                                              minHeight: 8.5,
                                              backgroundColor: isDark
                                                  ? Colors.white12
                                                  : const Color(0xFFE2E8F0),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<
                                                      Color>(
                                                Color(0xFF16A34A),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),

                            // Panduan izin 1x bila Android belum mengizinkan instal APK
                            if (_phase == _PosOtaPhase.awaitingPermission) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF3B2808)
                                      : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF854D0E)
                                        : const Color(0xFFFCD34D),
                                  ),
                                ),
                                child: Text(
                                  'Izin 1 Kali Saja: Aktifkan saklar "Izinkan dari sumber ini" untuk NutriFresh POS, lalu tekan Kembali — pemasangan akan lanjut otomatis!',
                                  style: TextStyle(
                                    fontSize: 11.4,
                                    height: 1.4,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFF78350F),
                                  ),
                                ),
                              ),
                            ],

                            // Pesan galat jika koneksi terputus
                            if (_phase == _PosOtaPhase.error &&
                                _errorText != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: NfColors.danger.withValues(
                                    alpha: isDark ? 0.22 : 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: NfColors.danger.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  _errorText!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFB91C1C),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 16),

                            // Tombol Aksi Utama
                            if (_phase == _PosOtaPhase.downloading)
                              Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  color: NfColors.forest.withValues(
                                    alpha: isDark ? 0.24 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: NfColors.forest.withValues(
                                      alpha: isDark ? 0.50 : 0.28,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    NfFruitMorphLoader(
                                      size: 20,
                                      strokeWidth: 2.0,
                                      color: isDark
                                          ? NfColors.mint
                                          : NfColors.forest,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      primaryLabel,
                                      style: TextStyle(
                                        fontSize: 13.4,
                                        fontWeight: FontWeight.w900,
                                        color: isDark
                                            ? NfColors.mint
                                            : NfColors.forest,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              SizedBox(
                                height: 48,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: NfColors.forest,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                  onPressed: _startUpdate,
                                  icon: Icon(primaryIcon, size: 18),
                                  label: Text(
                                    primaryLabel,
                                    style: const TextStyle(
                                      fontSize: 13.4,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),

                            if (_phase == _PosOtaPhase.downloading) ...[
                              const SizedBox(height: 6),
                              TextButton(
                                onPressed: () {
                                  NfMotion.tap();
                                  _cancelled = true;
                                },
                                child: Text(
                                  'Batalkan Unduhan',
                                  style: TextStyle(
                                    color: muted,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],

                            if (_phase == _PosOtaPhase.error) ...[
                              const SizedBox(height: 6),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(40),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                                onPressed: () {
                                  NfMotion.tap();
                                  nfOpenExternalUrl(
                                    context,
                                    PosConfig.downloadPageUrl,
                                  );
                                },
                                icon: const Icon(
                                  Icons.open_in_browser_rounded,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Unduh lewat Browser (Cadangan)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],

                            if (!info.force &&
                                _phase != _PosOtaPhase.downloading) ...[
                              const SizedBox(height: 4),
                              TextButton(
                                onPressed: _dismissLater,
                                child: Text(
                                  'Nanti Saja',
                                  style: TextStyle(
                                    color: muted,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.2,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
