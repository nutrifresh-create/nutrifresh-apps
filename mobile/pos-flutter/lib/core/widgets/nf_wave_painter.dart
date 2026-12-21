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

    // Latar belakang hijau botani yang ikut bergeser halus saat Masuk <-> Daftar
    final bgRect = Rect.fromLTWH(0, 0, w, h);
    final cTop = Color.lerp(
      isDark ? const Color(0xFF0E291F) : const Color(0xFF0F3D2A),
      isDark ? const Color(0xFF0E2A31) : const Color(0xFF0F5E56),
      m,
    )!;
    final cMid = Color.lerp(
      isDark ? const Color(0xFF1B4332) : const Color(0xFF166534),
      isDark ? const Color(0xFF164E63) : const Color(0xFF0D7A5F),
      m,
    )!;
    final cBot = Color.lerp(
      isDark ? const Color(0xFF102A20) : const Color(0xFF2D6A4F),
      isDark ? const Color(0xFF0F2922) : const Color(0xFF15803D),
      m,
    )!;
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [cTop, cMid, cBot],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, bgPaint);

    // Lapisan 1 — pita diagonal segar di kanan atas (ikut berubah warna saat Daftar)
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
          colors: [
            Color.lerp(
              isDark ? const Color(0xFF40916C) : const Color(0xFF74C69D),
              isDark ? const Color(0xFF2DD4BF) : const Color(0xFF5EEAD4),
              m,
            )!,
            Color.lerp(
              isDark ? const Color(0xFF2D6A4F) : const Color(0xFF40916C),
              isDark ? const Color(0xFF0F766E) : const Color(0xFF14B8A6),
              m,
            )!,
          ],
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
          colors: [
            Color.lerp(
              isDark ? const Color(0xFF52B788) : const Color(0xFF95D5B2),
              isDark ? const Color(0xFF34D399) : const Color(0xFFFDE047),
              m * 0.65,
            )!,
            Color.lerp(
              isDark ? const Color(0xFF84CC16) : const Color(0xFFB5E48C),
              isDark ? const Color(0xFF2DD4BF) : const Color(0xFF86EFAC),
              m,
            )!,
          ],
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
      ..moveTo(-w * 0.2, h * 0.06 + shift)
      ..lineTo(w * 1.2, -h * 0.30 + shift)
      ..lineTo(w * 1.2, h * 0.32 + shift)
      ..lineTo(-w * 0.2, h * 0.68 + shift)
      ..close();
    canvas.drawPath(
      band1,
      Paint()
        ..color = (isDark ? const Color(0xFF52B788) : const Color(0xFF95D5B2))
            .withValues(alpha: 0.38),
    );

    final band2 = Path()
      ..moveTo(-w * 0.2, h * 0.20 + shift * 1.08)
      ..lineTo(w * 1.2, -h * 0.18 + shift * 1.08)
      ..lineTo(w * 1.2, h * 0.48 + shift * 1.08)
      ..lineTo(-w * 0.2, h * 0.86 + shift * 1.08)
      ..close();
    canvas.drawPath(
      band2,
      Paint()
        ..color = (isDark ? const Color(0xFF2D6A4F) : const Color(0xFF40916C))
            .withValues(alpha: 0.62),
    );

    final band3 = Path()
      ..moveTo(-w * 0.2, h * 0.40 + shift * 1.18)
      ..lineTo(w * 1.2, 0.0 + shift * 1.18)
      ..lineTo(w * 1.2, h * 0.72 + shift * 1.18)
      ..lineTo(-w * 0.2, h * 1.12 + shift * 1.18)
      ..close();
    canvas.drawPath(
      band3,
      Paint()
        ..color = (isDark ? const Color(0xFF0A1410) : const Color(0xFF143527))
            .withValues(alpha: 0.52),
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

/// Ilustrasi garis botani & siluet buah super halus (Opsi C) di atas gelombang Splash/Login.
/// Memberi nuansa toko buah segar yang tetap bersih & editorial tanpa foto/PNG ramai.
class NfBotanicalLineArtPainter extends CustomPainter {
  const NfBotanicalLineArtPainter({
    this.phase = 0.0,
    this.opacity = 0.16,
    this.color = Colors.white,
  });

  final double phase;
  final double opacity;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final drift = math.sin(phase * math.pi * 2) * 5.0;

    final line = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final softLine = Paint()
      ..color = color.withValues(alpha: opacity * 0.62)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;

    // 1. Daun botani memanjang di sudut kanan atas
    canvas.save();
    canvas.translate(w * 0.86, h * 0.24 + drift * 0.6);
    canvas.rotate(-0.48 + (drift * 0.008));
    final leaf1 = Path()
      ..moveTo(-58, 0)
      ..quadraticBezierTo(-10, -40, 62, -6)
      ..quadraticBezierTo(6, 36, -58, 0);
    canvas.drawPath(leaf1, line);
    final midrib1 = Path()
      ..moveTo(-54, 0)
      ..quadraticBezierTo(2, -4, 52, -5);
    canvas.drawPath(midrib1, softLine);
    // Tulang daun halus
    for (final t in [-24.0, -4.0, 16.0, 34.0]) {
      canvas.drawLine(Offset(t, -2), Offset(t + 12, -16), softLine);
      canvas.drawLine(Offset(t, -1), Offset(t + 11, 13), softLine);
    }
    canvas.restore();

    // 2. Siluet irisan jeruk / buah bulat halus di kanan tengah
    canvas.save();
    canvas.translate(w * 0.78, h * 0.56 - drift * 0.5);
    canvas.rotate(drift * 0.006);
    canvas.drawCircle(Offset.zero, 44, line);
    canvas.drawCircle(Offset.zero, 36, softLine);
    for (var i = 0; i < 6; i++) {
      final a = (i * math.pi / 3) + 0.2;
      canvas.drawLine(
        Offset(math.cos(a) * 8, math.sin(a) * 8),
        Offset(math.cos(a) * 34, math.sin(a) * 34),
        softLine,
      );
    }
    canvas.drawCircle(Offset.zero, 4.5, softLine);
    canvas.restore();

    // 3. Siluet alpukat / pir tipis di sisi kiri atas
    canvas.save();
    canvas.translate(w * 0.14, h * 0.72 + drift * 0.4);
    canvas.rotate(0.32);
    final pear = Path()
      ..moveTo(0, -34)
      ..cubicTo(12, -26, 22, -4, 24, 14)
      ..cubicTo(25, 30, 13, 38, 0, 38)
      ..cubicTo(-13, 38, -25, 30, -24, 14)
      ..cubicTo(-22, -4, -12, -26, 0, -34);
    canvas.drawPath(pear, softLine);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, 14), width: 18, height: 22),
      softLine,
    );
    canvas.restore();

    // 4. Ranting daun mini di sebelah tengah bawah kanan
    canvas.save();
    canvas.translate(w * 0.94, h * 0.70 + drift * 0.35);
    canvas.rotate(-2.4);
    final leaf2 = Path()
      ..moveTo(-34, 0)
      ..quadraticBezierTo(0, -22, 34, 0)
      ..quadraticBezierTo(0, 22, -34, 0);
    canvas.drawPath(leaf2, softLine);
    canvas.drawLine(const Offset(-30, 0), const Offset(28, 0), softLine);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant NfBotanicalLineArtPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.opacity != opacity ||
        oldDelegate.color != color;
  }
}
