import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../auth/view_models/auth_view_model.dart';

/// Splash screen animasi ala `Duet`:
/// Logo NutriFresh muncul halus -> teks "NutriFresh" meluncur dari samping ->
/// sapuan gelombang diagonal membuka layar Auth atau Beranda.
class SplashView extends StatefulWidget {
  const SplashView({
    super.key,
    required this.authViewModel,
    required this.onFinished,
  });

  final AuthViewModel authViewModel;
  final VoidCallback onFinished;

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: NfMotion.reducedMotion
          ? const Duration(milliseconds: 520)
          : const Duration(milliseconds: 2150),
    );
    _boot();
  }

  Future<void> _boot() async {
    final restoreFuture = widget.authViewModel.restoreSession();
    await Future.wait([
      _ctrl.forward().orCancel.catchError((_) {}),
      restoreFuture,
    ]);
    if (!mounted || _navigated) return;
    _navigated = true;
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
        backgroundColor: isDark ? NfColors.obsidian : NfColors.forest,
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
            final wordmarkT = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.28, 0.62, curve: NfMotion.glide),
            ).value;
            final fruitT = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.06, 0.56, curve: NfMotion.glide),
            ).value;
            final sweepT = CurvedAnimation(
              parent: _ctrl,
              curve: const Interval(0.58, 1.0, curve: NfMotion.glide),
            ).value;

            return Stack(
              fit: StackFit.expand,
              children: [
                // Latar gradien botani penuh
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? const [
                              Color(0xFF0A1410),
                              Color(0xFF153226),
                              Color(0xFF0E231A),
                            ]
                          : const [
                              Color(0xFF0E3B28),
                              Color(0xFF166534),
                              Color(0xFF0D7A4B),
                            ],
                    ),
                  ),
                ),

                // Sapuan gelombang diagonal 3 lapis ala Video 4
                CustomPaint(
                  painter: NfDiagonalSweepPainter(
                    progress: sweepT,
                    isDark: isDark,
                  ),
                ),

                // Siluet garis daun & buah halus transparan
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (fruitT * (1 - sweepT * 0.55)).clamp(0.0, 1.0),
                      child: CustomPaint(
                        painter: NfBotanicalLineArtPainter(
                          phase: _ctrl.value * 0.45,
                          opacity: isDark ? 0.14 : 0.20,
                        ),
                      ),
                    ),
                  ),
                ),

                // Logo memantul elastis + putaran ringan -> Teks NutriFresh meluncur keluar dari samping
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Transform.translate(
                      offset: Offset(0, -sweepT * 26),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Opacity(
                              opacity: logoOpacity.clamp(0.0, 1.0),
                              child: Transform.rotate(
                                angle: (1 - logoScale) * -0.14,
                                child: Transform.scale(
                                  scale: 0.56 + (0.44 * logoScale),
                                  child: Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(21),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.24),
                                          blurRadius: 26,
                                          offset: const Offset(0, 10),
                                        ),
                                      ],
                                    ),
                                    padding: const EdgeInsets.all(8),
                                    child: Image.asset(
                                      'assets/images/logo.png',
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      isAntiAlias: true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            ClipRect(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: wordmarkT.clamp(0.0, 1.0),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 14),
                                  child: Opacity(
                                    opacity: wordmarkT.clamp(0.0, 1.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'NutriFresh',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 30,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.9,
                                            height: 1.05,
                                          ),
                                        ),
                                        Text(
                                          'Buah Segar Pilihan',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.80),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Indikator siluet buah morphing kecil di bagian bawah selama restore sesi
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: Center(
                        child: Opacity(
                          opacity: (fruitT * (1 - sweepT)).clamp(0.0, 1.0),
                          child: NfFruitMorphLoader(
                            size: 28,
                            strokeWidth: 2.0,
                            color: Colors.white.withValues(alpha: 0.80),
                          ),
                        ),
                      ),
                    ),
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
