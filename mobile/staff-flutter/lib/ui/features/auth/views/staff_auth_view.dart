import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/staff_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Halaman Login Staff & Kurir v2.1 (Botanical Wave + Google Sign-In + Vortex Sukses ala Customer!).
class StaffAuthView extends StatefulWidget {
  const StaffAuthView({
    super.key,
    required this.vm,
    required this.onAuthenticated,
    required this.onToggleTheme,
  });

  final StaffViewModel vm;
  final VoidCallback onAuthenticated;
  final VoidCallback onToggleTheme;

  @override
  State<StaffAuthView> createState() => _StaffAuthViewState();
}

class _StaffAuthViewState extends State<StaffAuthView>
    with SingleTickerProviderStateMixin {
  bool _showSuccessVortex = false;
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    if (!NfMotion.reducedMotion) _waveCtrl.repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _waveCtrl,
              builder: (_, __) => CustomPaint(
                painter: NfOrganicWavePainter(
                  phase: _waveCtrl.value,
                  modeProgress: 0.45,
                  isDark: isDark,
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _waveCtrl,
              builder: (_, __) => CustomPaint(
                painter: NfBotanicalLineArtPainter(
                  phase: _waveCtrl.value,
                  opacity: 0.16,
                ),
              ),
            ),
            AnimatedBuilder(
              animation: vm,
              builder: (context, _) {
                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            NfPressScale(
                              onTap: widget.onToggleTheme,
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Icon(
                                  isDark
                                      ? Icons.light_mode_rounded
                                      : Icons.dark_mode_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        NfStaggeredEntrance(
                          index: 0,
                          child: Container(
                            width: 88,
                            height: 88,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(26),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 26,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: Image.asset(
                              'assets/images/logo.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        NfStaggeredEntrance(
                          index: 1,
                          child: Column(
                            children: [
                              const Text(
                                'Portal Staff NutriFresh',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Absensi GPS + Selfie, Peta Antar Kurir, Jadwal Shift, Pengajuan HR & Slip Gaji Resmi',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.86),
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        NfStaggeredEntrance(
                          index: 2,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: isDark ? NfColors.cardDark : Colors.white,
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 30,
                                  offset: Offset(0, 14),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Masuk Akun Karyawan',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: isDark
                                        ? Colors.white
                                        : NfColors.inkLight,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Gunakan email Google yang terdaftar aktif di NutriFresh Office.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                ),
                                if (vm.authError != null &&
                                    vm.authError!.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: NfColors.danger
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: NfColors.danger
                                            .withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      vm.authError!,
                                      style: const TextStyle(
                                        color: NfColors.danger,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 18),
                                if (vm.loadingAuth)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Center(
                                      child: NfFruitMorphLoader(
                                        size: 36,
                                        color: Color(0xFF0F766E),
                                        label: 'Memverifikasi akun staff...',
                                      ),
                                    ),
                                  )
                                else
                                  StaffGradientButton(
                                    label: 'Masuk dengan Google Staff',
                                    icon: Icons.login_rounded,
                                    colors: const [
                                      Color(0xFF14B8A6),
                                      Color(0xFF0F766E),
                                    ],
                                    height: 52,
                                    onTap: () async {
                                      final ok = await vm.loginWithGoogle();
                                      if (ok && mounted) {
                                        NfMotion.success();
                                        setState(() => _showSuccessVortex = true);
                                      }
                                    },
                                  ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.verified_user_outlined,
                                      size: 14,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Terlindungi verifikasi peran karyawan & Owner',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'NutriFresh Staff • v${StaffConfig.appVersion} Native',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (_showSuccessVortex)
              Positioned.fill(
                child: NfSuccessVortexOverlay(
                  label: 'Selamat Bertugas!',
                  onComplete: widget.onAuthenticated,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
