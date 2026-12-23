import 'package:flutter/material.dart';

import '../../../../core/widgets/nf_fruit_loader.dart';

/// Layar Splash halus NutriFresh Office.
class OfficeSplashView extends StatelessWidget {
  const OfficeSplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F172A), Color(0xFF0F766E), Color(0xFF15803D)],
          ),
        ),
        child: Center(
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
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.business_center_rounded,
                    size: 46,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'NutriFresh Office',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Keuangan • HRD • Payroll Eksekutif',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.80),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 26),
              const NfFruitMorphLoader(
                size: 36,
                color: Colors.white,
                label: 'Memuat data perusahaan...',
                labelColor: Colors.white70,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
