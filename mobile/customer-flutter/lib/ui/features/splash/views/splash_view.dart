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
                              Color(0xFF143527),
                              Color(0xFF1B4332),
                              Color(0xFF2D6A4F),
                            ],
                    ),
                  ),
                ),

                // Sapuan diagonal ala `Duet`
                CustomPaint(
                  painter: NfDiagonalSweepPainter(
                    progress: sweepT,
                    isDark: isDark,
                  ),
                ),

                // Opsi C: siluet garis daun & buah halus transparan (bersih, tanpa foto/PNG)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (fruitT * (1 - sweepT * 0.55)).clamp(0.0, 1.0),
                      child: CustomPaint(
                        painter: NfBotanicalLineArtPainter(
                          phase: _ctrl.value * 0.35,
                          opacity: isDark ? 0.14 : 0.19,
                        ),
                      ),
                    ),
                  ),
                ),

                // Logo + Wordmark terpusat (anti-overflow di layar sempit / font besar)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: logoOpacity.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 0.65 + (0.35 * logoScale),
                              child: Container(
                                width: 62,
                                height: 62,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.22),
                                      blurRadius: 24,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.all(8),
                                child: Image.asset(
                                  'assets/images/logo.png',
                                  fit: BoxFit.contain,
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
                                  child: const Text(
                                    'NutriFresh',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.9,
                                    ),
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
