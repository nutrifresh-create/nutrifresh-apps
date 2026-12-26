import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../view_models/auth_view_model.dart';

/// Bottom sheet Reverse WhatsApp Verification (Meta Cloud API — 100% gratis, anti nomor palsu).
/// Pelanggan cukup ketuk "Buka WhatsApp & Kirim Kode", tekan Kirim di WhatsApp,
/// lalu kembali ke aplikasi — status otomatis terverifikasi & langsung masuk!
class WaVerifySheet extends StatefulWidget {
  const WaVerifySheet({
    super.key,
    required this.viewModel,
    required this.verificationId,
    required this.pollSecret,
    required this.code,
    required this.waUrl,
    required this.phoneDisplay,
    required this.isResetPin,
    this.isExistingClaim = false,
    this.expiresInSec = 600,
  });

  final AuthViewModel viewModel;
  final String verificationId;
  final String pollSecret;
  final String code;
  final String waUrl;
  final String phoneDisplay;
  final bool isResetPin;
  final bool isExistingClaim;
  final int expiresInSec;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required AuthViewModel viewModel,
    required String verificationId,
    required String pollSecret,
    required String code,
    required String waUrl,
    required String phoneDisplay,
    required bool isResetPin,
    bool isExistingClaim = false,
    int expiresInSec = 600,
  }) {
    return NfMotion.showSmoothSheet<Map<String, dynamic>>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black.withValues(alpha: 0.48),
      builder: (_) => WaVerifySheet(
        viewModel: viewModel,
        verificationId: verificationId,
        pollSecret: pollSecret,
        code: code,
        waUrl: waUrl,
        phoneDisplay: phoneDisplay,
        isResetPin: isResetPin,
        isExistingClaim: isExistingClaim,
        expiresInSec: expiresInSec,
      ),
    );
  }

  @override
  State<WaVerifySheet> createState() => _WaVerifySheetState();
}

class _WaVerifySheetState extends State<WaVerifySheet>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  Timer? _clockTimer;
  late int _remainingSec = widget.expiresInSec;
  bool _checkingNow = false;
  bool _openedWaOnce = false;
  bool _verified = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _pollStatus(silent: true),
    );
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _verified) return;
      if (_remainingSec <= 1) {
        _pollTimer?.cancel();
        _clockTimer?.cancel();
        setState(() {
          _remainingSec = 0;
          _errorMsg =
              'Waktu verifikasi habis (10 menit). Tutup lalu kirim ulang permintaan baru.';
        });
      } else {
        setState(() => _remainingSec--);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Begitu pelanggan kembali dari WhatsApp, cek status langsung tanpa menunggu timer!
    if (state == AppLifecycleState.resumed && !_verified && _remainingSec > 0) {
      _pollStatus(silent: false);
    }
  }

  Future<void> _pollStatus({required bool silent}) async {
    if (_checkingNow || _verified || !mounted) return;
    if (!silent) {
      setState(() => _checkingNow = true);
    } else {
      _checkingNow = true;
    }
    try {
      final res = await widget.viewModel.checkWaVerificationStatus(
        verificationId: widget.verificationId,
        pollSecret: widget.pollSecret,
      );
      if (!mounted) return;
      final st = '${res['status'] ?? 'pending'}';
      if (st == 'verified') {
        _pollTimer?.cancel();
        _clockTimer?.cancel();
        NfMotion.success();
        setState(() {
          _verified = true;
          _errorMsg = null;
        });
        await Future<void>.delayed(
          NfMotion.d(const Duration(milliseconds: 780)),
        );
        if (!mounted) return;
        Navigator.of(context).pop(res);
      } else if (st == 'mismatch' || st == 'expired' || st == 'not_found') {
        _pollTimer?.cancel();
        NfMotion.light();
        setState(() {
          _errorMsg = '${res['error'] ?? 'Verifikasi gagal. Silakan coba lagi.'}';
        });
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          _errorMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        });
      }
    } finally {
      _checkingNow = false;
      if (!silent && mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _openWhatsApp() async {
    NfMotion.tap();
    setState(() {
      _openedWaOnce = true;
      _errorMsg = null;
    });
    await nfOpenExternalUrl(context, widget.waUrl);
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    NfMotion.tap();
    NfToast.show(context, 'Kode ${widget.code} disalin.', isSuccess: true);
  }

  String _fmtTimer(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottomInset),
      child: NfGlassSurface(
        blur: 28,
        borderRadius: BorderRadius.circular(30),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        tintColor: isDark
            ? NfColors.surfaceDark.withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.94),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.18),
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
                      color: const Color(0xFF25D366).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.chat_rounded,
                      color: Color(0xFF16A34A),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isResetPin
                              ? 'Konfirmasi Reset PIN via WA'
                              : (widget.isExistingClaim
                                  ? 'Aktifkan Akun Member Lama'
                                  : 'Verifikasi Nomor WhatsApp'),
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Pastikan kirim dari nomor ${widget.phoneDisplay}',
                          style: TextStyle(
                            fontSize: 12,
                            color: muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (_remainingSec <= 60
                              ? NfColors.danger
                              : NfColors.emerald)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _fmtTimer(_remainingSec),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: _remainingSec <= 60
                            ? NfColors.danger
                            : (isDark ? NfColors.mint : NfColors.forest),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_verified)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Column(
                    children: [
                      const NfStrokeCheckmark(
                        size: 64,
                        color: NfColors.leaf,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.isResetPin
                            ? 'PIN Baru Aktif!'
                            : 'Nomor WhatsApp Terverifikasi!',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Mengalihkan ke katalog NutriFresh...',
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ),
                )
              else ...[
                // Kartu Kode Verifikasi
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : NfColors.forest)
                        .withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: (isDark ? NfColors.mint : NfColors.emerald)
                          .withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'KODE VERIFIKASI ANDA',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.code,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.5,
                                color: isDark ? NfColors.mint : NfColors.forest,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: _copyCode,
                        tooltip: 'Salin kode',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _StepBullet(
                  num: '1',
                  text: 'Ketuk tombol hijau "Buka WhatsApp & Kirim Kode" di bawah.',
                  isDark: isDark,
                ),
                const SizedBox(height: 6),
                _StepBullet(
                  num: '2',
                  text: 'Di WhatsApp, cukup tekan tombol Kirim (➤) tanpa mengubah teks.',
                  isDark: isDark,
                ),
                const SizedBox(height: 6),
                _StepBullet(
                  num: '3',
                  text:
                      'Ketuk tombol "Buka NutriFresh" di balasan WA (atau kembali ke sini) — akun langsung aktif!',
                  isDark: isDark,
                ),
                const SizedBox(height: 14),
                if (_errorMsg != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: NfColors.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _errorMsg!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? const Color(0xFFFF9B9B)
                            : NfColors.danger,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: NfColors.emerald.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const NfFruitMorphLoader(
                          size: 20,
                          strokeWidth: 2.0,
                          color: NfColors.emerald,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _openedWaOnce
                                ? 'Menunggu pesan WhatsApp Anda masuk...'
                                : 'Gratis & aman — mencegah pendaftaran nomor palsu.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark ? NfColors.mint : NfColors.forest,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                NfPrimaryButton(
                  label: _openedWaOnce
                      ? 'Buka WhatsApp Lagi'
                      : 'Buka WhatsApp & Kirim Kode',
                  onPressed: _remainingSec > 0 ? _openWhatsApp : null,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: (_checkingNow || _remainingSec <= 0)
                          ? null
                          : () => _pollStatus(silent: false),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        _checkingNow ? 'Memeriksa...' : 'Cek Status Sekarang',
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(null),
                      child: const Text('Batal'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StepBullet extends StatelessWidget {
  const _StepBullet({
    required this.num,
    required this.text,
    required this.isDark,
  });

  final String num;
  final String text;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: (isDark ? NfColors.mint : NfColors.forest)
                .withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Text(
            num,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: isDark ? NfColors.mint : NfColors.forest,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.2,
              height: 1.35,
              color: isDark ? Colors.white.withValues(alpha: 0.86) : NfColors.inkLight,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
