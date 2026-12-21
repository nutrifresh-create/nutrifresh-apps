import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Splash screen Botanical Kinetic Opsi C khusus NutriFresh Staff (identik DNA Customer Flutter).
class StaffSplashView extends StatefulWidget {
  const StaffSplashView({
    super.key,
    required this.vm,
    required this.onFinished,
  });

  final StaffViewModel vm;
  final VoidCallback onFinished;

  @override
  State<StaffSplashView> createState() => _StaffSplashViewState();
}

class _StaffSplashViewState extends State<StaffSplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: NfMotion.reducedMotion
          ? const Duration(milliseconds: 520)
          : const Duration(milliseconds: 1950),
    );
    _boot();
  }

  Future<void> _boot() async {
    final bootFuture = widget.vm.boot();
    await Future.wait([
      _ctrl.forward().orCancel.catchError((_) {}),
      bootFuture,
    ]);
    if (!mounted || _done) return;
    _done = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: isDark ? NfColors.obsidian : const Color(0xFF0A3A36),
        body: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final logoScale = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.0, 0.38, curve: NfMotion.spring),
            ).value;
            final logoOpacity = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.0, 0.25, curve: Curves.easeOut),
            ).value;
            final wordT = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.28, 0.62, curve: NfMotion.glide),
            ).value;
            final sweepT = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.58, 1.0, curve: NfMotion.glide),
            ).value;

            return Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? const [
                              Color(0xFF071615),
                              Color(0xFF0D2E2B),
                              Color(0xFF0B221B),
                            ]
                          : const [
                              Color(0xFF093834),
                              Color(0xFF0F766E),
                              Color(0xFF0D7A4B),
                            ],
                    ),
                  ),
                ),
                CustomPaint(
                  painter: NfDiagonalSweepPainter(
                    progress: sweepT,
                    isDark: isDark,
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: logoOpacity.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: (0.78 + 0.22 * logoScale).clamp(0.5, 1.15),
                          child: Container(
                            width: 96,
                            height: 96,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 28,
                                  offset: Offset(0, 14),
                                ),
                              ],
                            ),
                            child: Image.asset(
                              'assets/images/logo.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Opacity(
                        opacity: wordT.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, (1 - wordT) * 14),
                          child: Column(
                            children: [
                              const Text(
                                'NutriFresh Staff',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Absensi GPS • Kurir • HRD',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
