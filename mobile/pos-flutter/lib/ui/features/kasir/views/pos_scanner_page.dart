import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_permission_helper.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';

/// Pemindai Barcode Timbangan (EAN-13), PLU Produk & QR Member 100% Native Offline
/// dengan pengecekan izin kamera eksplisit, pemulihan error & input manual cadangan.
class PosScannerPage extends StatefulWidget {
  const PosScannerPage({super.key});

  static Future<String?> open(BuildContext context) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PosScannerPage()),
    );
  }

  @override
  State<PosScannerPage> createState() => _PosScannerPageState();
}

class _PosScannerPageState extends State<PosScannerPage> {
  MobileScannerController? _ctrl;
  bool _checkingPerm = true;
  bool _permGranted = false;
  bool _permPermanentlyDenied = false;
  String? _startError;
  bool _captured = false;
  bool _torchOn = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux)) {
      setState(() {
        _checkingPerm = false;
        _permGranted = false;
        _startError = 'desktop_usb';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openManualCodeInput();
      });
      return;
    }

    setState(() {
      _checkingPerm = true;
      _startError = null;
    });

    try {
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        var status = await Permission.camera.status;
        if (!status.isGranted) {
          status = await Permission.camera.request();
        }
        if (!mounted) return;

        if (!status.isGranted) {
          setState(() {
            _checkingPerm = false;
            _permGranted = false;
            _permPermanentlyDenied = status.isPermanentlyDenied;
          });
          return;
        }
      }

      await _ctrl?.dispose();
      final ctrl = MobileScannerController(
        autoStart: false,
        detectionSpeed: DetectionSpeed.noDuplicates,
        formats: const [
          BarcodeFormat.qrCode,
          BarcodeFormat.ean13,
          BarcodeFormat.ean8,
          BarcodeFormat.code128,
          BarcodeFormat.code39,
          BarcodeFormat.upcA,
          BarcodeFormat.upcE,
          BarcodeFormat.itf,
          BarcodeFormat.codabar,
        ],
      );
      _ctrl = ctrl;

      setState(() {
        _checkingPerm = false;
        _permGranted = true;
      });

      // Mulai kamera setelah widget terpasang agar surface texture siap sempurna.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || _ctrl != ctrl) return;
        try {
          await ctrl.start();
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _startError = _friendlyError(e);
          });
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingPerm = false;
        _startError = _friendlyError(e);
      });
    }
  }

  String _friendlyError(Object err) {
    final s = '$err';
    if (s.toLowerCase().contains('permission')) {
      return 'Izin kamera belum aktif. Izinkan kamera untuk memindai barcode.';
    }
    return 'Kamera sedang sibuk atau belum siap. Ketuk Coba Lagi atau masukkan kode secara manual.';
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_captured) return;
    for (final b in capture.barcodes) {
      final raw = (b.rawValue ?? '').trim();
      if (raw.isNotEmpty) {
        _captured = true;
        NfMotion.success();
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  Future<void> _openManualCodeInput() async {
    final res = await showPosInputSheet(
      context,
      title: 'Ketik Kode Barcode / PLU',
      subtitle: 'Mendukung stiker timbangan EAN-13, kode PLU buah & QR Member',
      labelText: 'Kode Barcode / PLU / Member',
      hintText: 'Contoh: 0200105005003 / MEM-1234',
      confirmLabel: 'Pakai Kode',
      icon: Icons.qr_code_rounded,
      color: const Color(0xFF0F766E),
      requiredValue: true,
    );
    if (mounted && res != null && res.isNotEmpty) {
      _captured = true;
      NfMotion.tap();
      Navigator.of(context).pop(res);
    }
  }

  Widget _buildFallbackPanel({
    required IconData icon,
    required String title,
    required String subtitle,
    required String primaryLabel,
    required VoidCallback onPrimary,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF141D1A),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PosSquircleIcon(
                icon: icon,
                color: const Color(0xFF34D399),
                size: 54,
                iconSize: 28,
                radius: 18,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.78),
                  fontSize: 12.2,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              PosGradientButton(
                label: primaryLabel,
                icon: Icons.refresh_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 46,
                onTap: onPrimary,
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _openManualCodeInput,
                icon: const Icon(Icons.keyboard_rounded, color: Color(0xFF6EE7B7), size: 18),
                label: const Text(
                  'Ketik Kode Barcode / PLU Manual',
                  style: TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    final showLiveCamera = !_checkingPerm && _permGranted && _startError == null && ctrl != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_checkingPerm)
            const Center(
              child: NfFruitMorphLoader(
                size: 40,
                color: Color(0xFF34D399),
                labelColor: Colors.white70,
                label: 'Menyiapkan kamera scanner...',
              ),
            )
          else if (_startError == 'desktop_usb')
            _buildFallbackPanel(
              icon: Icons.qr_code_scanner_rounded,
              title: 'Mode Scanner Barcode USB / Keyboard',
              subtitle:
                  'Arahkan barcode gun USB ke kode barang atau ketik PLU / barcode timbangan secara langsung.',
              primaryLabel: 'Input / Scan Barcode USB',
              onPrimary: _openManualCodeInput,
            )
          else if (!_permGranted)
            _buildFallbackPanel(
              icon: Icons.camera_alt_rounded,
              title: 'Izin Kamera Diperlukan',
              subtitle: _permPermanentlyDenied
                  ? 'Izin kamera ditolak permanen. Buka halaman izin lalu aktifkan Kamera.'
                  : 'Aktifkan akses kamera untuk memindai stiker timbangan EAN-13, PLU buah & QR Member.',
              primaryLabel: _permPermanentlyDenied ? 'Buka Izin Kamera' : 'Izinkan Kamera',
              onPrimary: () async {
                if (_permPermanentlyDenied) {
                  await PosPermissionHelper.openDirectSetting('camera');
                }
                await _initCamera();
              },
            )
          else if (_startError != null || ctrl == null)
            _buildFallbackPanel(
              icon: Icons.videocam_off_rounded,
              title: 'Kamera Belum Dapat Dibuka',
              subtitle: _startError ?? 'Kamera sedang digunakan aplikasi lain.',
              primaryLabel: 'Coba Buka Kamera Lagi',
              onPrimary: _initCamera,
            )
          else
            MobileScanner(
              controller: ctrl,
              onDetect: _onDetect,
              errorBuilder: (ctx, error, _) => _buildFallbackPanel(
                icon: Icons.videocam_off_rounded,
                title: 'Kamera Scanner Terkendala',
                subtitle: error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'Izin kamera belum diberikan. Ketuk tombol di bawah untuk mengizinkan.'
                    : 'Kamera gagal diinisialisasi (${error.errorCode.name}). Coba lagi atau ketik kode manual.',
                primaryLabel: 'Coba Lagi',
                onPrimary: _initCamera,
              ),
            ),

          if (showLiveCamera)
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: const Color(0xFF34D399), width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF34D399).withValues(alpha: 0.30),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _circleBtn(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      Flexible(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'Scan Barcode / QR Member',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (showLiveCamera)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _circleBtn(
                              icon: _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                              onTap: () async {
                                try {
                                  await ctrl.toggleTorch();
                                  if (mounted) setState(() => _torchOn = !_torchOn);
                                } catch (_) {}
                              },
                            ),
                            const SizedBox(width: 8),
                            _circleBtn(
                              icon: Icons.cameraswitch_rounded,
                              onTap: () async {
                                try {
                                  await ctrl.switchCamera();
                                } catch (_) {}
                              },
                            ),
                          ],
                        )
                      else
                        const SizedBox(width: 42),
                    ],
                  ),
                  if (showLiveCamera)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NfPressScale(
                          onTap: _openManualCodeInput,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.keyboard_rounded, color: Colors.white, size: 17),
                                SizedBox(width: 7),
                                Text(
                                  'Ketik Kode Manual',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Text(
                            'Arahkan kamera ke stiker timbangan EAN-13, kode PLU buah, atau QR Kartu Member NutriFresh.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleBtn({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}
