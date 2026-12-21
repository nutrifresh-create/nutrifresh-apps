import 'package:flutter/material.dart';

import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_wave_painter.dart';

/// Layar sambut ringan NutriFresh POS Native dengan Fruit Morph Loader.
class PosSplashView extends StatefulWidget {
  const PosSplashView({super.key});

  @override
  State<PosSplashView> createState() => _PosSplashViewState();
}

class _PosSplashViewState extends State<PosSplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0A3A35), Color(0xFF0F766E), Color(0xFF15803D)],
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) => CustomPaint(
              painter: NfBotanicalLineArtPainter(phase: _ctrl.value, opacity: 0.16),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                ),
                const SizedBox(height: 18),
                const Text(
                  'NutriFresh POS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Kasir Cepat • Stok Minus • Printer Thermal',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 28),
                const NfFruitMorphLoader(
                  size: 40,
                  strokeWidth: 2.2,
                  color: Colors.white,
                  label: 'Menyiapkan data toko...',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
