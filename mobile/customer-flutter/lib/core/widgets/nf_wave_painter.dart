import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Painter gelombang organik berlapis ala `Duet`, memakai palet botani NutriFresh.
///
/// [modeProgress] : `0.0` = Masuk (gelombang penuh dramatis), `1.0` = Daftar (gelombang ringkas diagonal).
/// [phase]        : animasi alunan pelan berkelanjutan (`0..1`).
class NfOrganicWavePainter extends CustomPainter {
  const NfOrganicWavePainter({
    required this.phase,
    required this.modeProgress,
    required this.isDark,
  });

  final double phase;
  final double modeProgress;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = phase * math.pi * 2;
    final m = modeProgress.clamp(0.0, 1.0);

    // Latar belakang hijau botani dalam
    final bgRect = Rect.fromLTWH(0, 0, w, h);
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF0E291F), Color(0xFF1B4332), Color(0xFF102A20)]
            : const [Color(0xFF143527), Color(0xFF1B4332), Color(0xFF2D6A4F)],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, bgPaint);

    // Lapisan 1 — pita diagonal segar di kanan atas
    final ribbon1 = Path()
      ..moveTo(w * (0.28 + 0.14 * m), 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * (0.52 - 0.10 * m))
      ..cubicTo(
        w * (0.76 + 0.05 * math.sin(p)),
        h * (0.58 - 0.10 * m + 0.03 * math.cos(p)),
        w * (0.50 - 0.08 * m),
        h * (0.22 + 0.03 * math.sin(p)),
        w * (0.28 + 0.14 * m),
        0,
      )
      ..close();
    canvas.drawPath(
      ribbon1,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: isDark
              ? const [Color(0xFF40916C), Color(0xFF2D6A4F)]
              : const [Color(0xFF74C69D), Color(0xFF40916C)],
        ).createShader(bgRect),
    );

    // Lapisan 2 — gelombang lime-mint lembut melintang (signature Duet look)
    final ribbon2 = Path()
      ..moveTo(0, h * (0.22 + 0.08 * m + 0.025 * math.sin(p)))
      ..cubicTo(
        w * 0.28,
        h * (0.48 - 0.16 * m + 0.035 * math.cos(p)),
        w * 0.62,
        h * (0.10 + 0.14 * m - 0.03 * math.sin(p)),
        w,
        h * (0.34 - 0.08 * m + 0.025 * math.cos(p)),
      )
      ..lineTo(w, h * (0.64 - 0.10 * m))
      ..cubicTo(
        w * 0.68,
        h * (0.46 - 0.04 * m + 0.03 * math.sin(p + 1.0)),
        w * 0.30,
        h * (0.72 - 0.16 * m - 0.03 * math.cos(p)),
        0,
        h * (0.50 + 0.06 * m),
      )
      ..close();
    canvas.drawPath(
      ribbon2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: isDark
              ? const [Color(0xFF52B788), Color(0xFF84CC16)]
              : const [Color(0xFF95D5B2), Color(0xFFB5E48C)],
        ).createShader(bgRect),
    );

    // Lapisan 3 — pita tipis lime bercahaya di tengah
    final ribbon3 = Path()
      ..moveTo(0, h * (0.40 + 0.04 * m + 0.02 * math.cos(p + 0.8)))
      ..cubicTo(
        w * 0.34,
        h * (0.22 + 0.12 * m + 0.03 * math.sin(p)),
        w * 0.66,
        h * (0.64 - 0.16 * m - 0.03 * math.cos(p)),
        w,
        h * (0.44 - 0.06 * m + 0.02 * math.sin(p)),
      )
      ..lineTo(w, h * (0.60 - 0.08 * m))
      ..cubicTo(
        w * 0.64,
        h * (0.76 - 0.14 * m),
        w * 0.32,
        h * (0.38 + 0.08 * m),
        0,
        h * (0.58 + 0.02 * m),
      )
      ..close();
    canvas.drawPath(
      ribbon3,
      Paint()
        ..color = (isDark ? const Color(0xFFD8F3DC) : const Color(0xFF52B788))
            .withValues(alpha: isDark ? 0.22 : 0.48),
    );

    // Lapisan 4 — pita gelap bawah sebagai pemisah kontras teks judul
    final baseWave = Path()
      ..moveTo(0, h * (0.56 - 0.06 * m + 0.015 * math.sin(p + 1.6)))
      ..cubicTo(
        w * 0.32,
        h * (0.64 - 0.08 * m),
        w * 0.66,
        h * (0.48 - 0.02 * m + 0.02 * math.cos(p)),
        w,
        h * (0.58 - 0.08 * m),
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      baseWave,
      Paint()
        ..color = (isDark ? const Color(0xFF0A1410) : const Color(0xFF143527))
            .withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant NfOrganicWavePainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.modeProgress != modeProgress ||
        oldDelegate.isDark != isDark;
  }
}

/// Sapuan diagonal transisi Splash -> Auth (mulus ala `Duet`).
class NfDiagonalSweepPainter extends CustomPainter {
  const NfDiagonalSweepPainter({
    required this.progress,
    required this.isDark,
  });

  final double progress;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0) return;

    final w = size.width;
    final h = size.height;
    final shift = (1.0 - p) * h * 1.15;

    final band1 = Path()
      ..moveTo(-w * 0.2, h * 0.12 + shift)
      ..lineTo(w * 1.2, -h * 0.25 + shift)
      ..lineTo(w * 1.2, h * 0.42 + shift)
      ..lineTo(-w * 0.2, h * 0.80 + shift)
      ..close();
    canvas.drawPath(
      band1,
      Paint()
        ..color = (isDark ? const Color(0xFF2D6A4F) : const Color(0xFF40916C))
            .withValues(alpha: 0.55),
    );

    final band2 = Path()
      ..moveTo(-w * 0.2, h * 0.34 + shift * 1.15)
      ..lineTo(w * 1.2, -h * 0.05 + shift * 1.15)
      ..lineTo(w * 1.2, h * 0.65 + shift * 1.15)
      ..lineTo(-w * 0.2, h * 1.05 + shift * 1.15)
      ..close();
    canvas.drawPath(
      band2,
      Paint()
        ..color = (isDark ? const Color(0xFF0A1410) : const Color(0xFF143527))
            .withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant NfDiagonalSweepPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}

/// Clipper lengkung lembut pada bagian atas kartu form putih/gelap di atas gelombang.
class NfSheetWaveClipper extends CustomClipper<Path> {
  const NfSheetWaveClipper({this.tilt = 0.0});

  final double tilt;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, 32 + (tilt * 10))
      ..cubicTo(
        w * 0.28,
        6 - (tilt * 10),
        w * 0.66,
        44 + (tilt * 6),
        w,
        18 - (tilt * 8),
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant NfSheetWaveClipper oldClipper) {
    return oldClipper.tilt != tilt;
  }
}
