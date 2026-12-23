import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';

/// Indikator loading siluet line buah yang bermorfing mulus:
/// Alpukat -> Apel -> Jeruk -> Stroberi -> Alpukat.
///
/// Menggantikan `CircularProgressIndicator` biasa di seluruh aplikasi NutriFresh.
class NfFruitMorphLoader extends StatefulWidget {
  const NfFruitMorphLoader({
    super.key,
    this.size = 34,
    this.color,
    this.labelColor,
    this.strokeWidth = 2.4,
    this.label,
  });

  final double size;
  final Color? color;
  final Color? labelColor;
  final double strokeWidth;
  final String? label;

  @override
  State<NfFruitMorphLoader> createState() => _NfFruitMorphLoaderState();
}

class _NfFruitMorphLoaderState extends State<NfFruitMorphLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    if (!NfMotion.reducedMotion) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant NfFruitMorphLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (NfMotion.reducedMotion && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 0.0;
    } else if (!NfMotion.reducedMotion && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveColor = widget.color ?? Theme.of(context).colorScheme.primary;
    final loader = SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _FruitMorphPainter(
              progress: _ctrl.value,
              color: effectiveColor,
              strokeWidth: widget.strokeWidth,
            ),
          );
        },
      ),
    );

    if (widget.label == null || widget.label!.isEmpty) return loader;
    final effectiveLabelColor = widget.labelColor ??
        (effectiveColor.computeLuminance() > 0.72
            ? effectiveColor.withValues(alpha: 0.92)
            : Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        loader,
        const SizedBox(height: 10),
        Text(
          widget.label!,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: effectiveLabelColor,
          ),
        ),
      ],
    );
  }
}

/// Setiap bentuk buah disimpan dalam 16 titik sampel ternormalisasi (`0..1`)
/// sehingga interpolasi kurva Catmull-Rom tertutup antar buah selalu halus tanpa patah.
class _FruitShape {
  const _FruitShape({
    required this.outer,
    required this.leafStart,
    required this.leafTip,
    required this.seedAlpha,
    required this.seedCenter,
    required this.seedRadius,
  });

  final List<Offset> outer;
  final Offset leafStart;
  final Offset leafTip;
  final double seedAlpha;
  final Offset seedCenter;
  final Size seedRadius;

  static const _avocado = _FruitShape(
    outer: [
      Offset(0.50, 0.17),
      Offset(0.60, 0.21),
      Offset(0.66, 0.34),
      Offset(0.73, 0.48),
      Offset(0.80, 0.62),
      Offset(0.81, 0.76),
      Offset(0.73, 0.87),
      Offset(0.61, 0.93),
      Offset(0.50, 0.94),
      Offset(0.39, 0.93),
      Offset(0.27, 0.87),
      Offset(0.19, 0.76),
      Offset(0.20, 0.62),
      Offset(0.27, 0.48),
      Offset(0.34, 0.34),
      Offset(0.40, 0.21),
    ],
    leafStart: Offset(0.50, 0.17),
    leafTip: Offset(0.56, 0.08),
    seedAlpha: 1.0,
    seedCenter: Offset(0.50, 0.67),
    seedRadius: Size(0.135, 0.155),
  );

  static const _apple = _FruitShape(
    outer: [
      Offset(0.50, 0.28),
      Offset(0.63, 0.20),
      Offset(0.78, 0.25),
      Offset(0.87, 0.39),
      Offset(0.88, 0.56),
      Offset(0.83, 0.73),
      Offset(0.73, 0.87),
      Offset(0.58, 0.92),
      Offset(0.50, 0.89),
      Offset(0.42, 0.92),
      Offset(0.27, 0.87),
      Offset(0.17, 0.73),
      Offset(0.12, 0.56),
      Offset(0.13, 0.39),
      Offset(0.22, 0.25),
      Offset(0.37, 0.20),
    ],
    leafStart: Offset(0.50, 0.27),
    leafTip: Offset(0.64, 0.11),
    seedAlpha: 0.0,
    seedCenter: Offset(0.50, 0.56),
    seedRadius: Size(0.03, 0.03),
  );

  static const _orange = _FruitShape(
    outer: [
      Offset(0.50, 0.20),
      Offset(0.64, 0.22),
      Offset(0.75, 0.30),
      Offset(0.83, 0.42),
      Offset(0.86, 0.56),
      Offset(0.83, 0.70),
      Offset(0.75, 0.82),
      Offset(0.64, 0.89),
      Offset(0.50, 0.92),
      Offset(0.36, 0.89),
      Offset(0.25, 0.82),
      Offset(0.17, 0.70),
      Offset(0.14, 0.56),
      Offset(0.17, 0.42),
      Offset(0.25, 0.30),
      Offset(0.36, 0.22),
    ],
    leafStart: Offset(0.50, 0.20),
    leafTip: Offset(0.67, 0.12),
    seedAlpha: 0.0,
    seedCenter: Offset(0.50, 0.56),
    seedRadius: Size(0.02, 0.02),
  );

  static const _strawberry = _FruitShape(
    outer: [
      Offset(0.50, 0.24),
      Offset(0.66, 0.22),
      Offset(0.80, 0.29),
      Offset(0.85, 0.42),
      Offset(0.81, 0.56),
      Offset(0.74, 0.69),
      Offset(0.66, 0.80),
      Offset(0.57, 0.89),
      Offset(0.50, 0.93),
      Offset(0.43, 0.89),
      Offset(0.34, 0.80),
      Offset(0.26, 0.69),
      Offset(0.19, 0.56),
      Offset(0.15, 0.42),
      Offset(0.20, 0.29),
      Offset(0.34, 0.22),
    ],
    leafStart: Offset(0.50, 0.24),
    leafTip: Offset(0.50, 0.10),
    seedAlpha: 0.45,
    seedCenter: Offset(0.50, 0.56),
    seedRadius: Size(0.028, 0.042),
  );

  static const List<_FruitShape> sequence = [
    _avocado,
    _apple,
    _orange,
    _strawberry,
  ];
}

class _FruitMorphPainter extends CustomPainter {
  const _FruitMorphPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    const shapes = _FruitShape.sequence;
    final scaled = progress * shapes.length;
    final fromIdx = scaled.floor() % shapes.length;
    final toIdx = (fromIdx + 1) % shapes.length;
    final rawFrac = scaled - scaled.floor();

    // Tahan bentuk sebentar di tiap buah (0..0.38) agar siluet terbaca jelas,
    // lalu morph halus (0.38..1.0) menuju buah berikutnya.
    final morphRaw = ((rawFrac - 0.35) / 0.65).clamp(0.0, 1.0);
    final t = Curves.easeInOutCubic.transform(morphRaw);

    final a = shapes[fromIdx];
    final b = shapes[toIdx];
    final w = size.width;
    final h = size.height;

    final pts = <Offset>[
      for (var i = 0; i < a.outer.length; i++)
        Offset(
          _lerp(a.outer[i].dx, b.outer[i].dx, t) * w,
          _lerp(a.outer[i].dy, b.outer[i].dy, t) * h,
        ),
    ];

    final path = _buildSmoothClosedPath(pts);

    // Kilau latar super lembut di belakang garis siluet
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );

    // Garis siluet utama
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    // Tangkai / daun halus di bagian atas
    final ls = Offset(
      _lerp(a.leafStart.dx, b.leafStart.dx, t) * w,
      _lerp(a.leafStart.dy, b.leafStart.dy, t) * h,
    );
    final lt = Offset(
      _lerp(a.leafTip.dx, b.leafTip.dx, t) * w,
      _lerp(a.leafTip.dy, b.leafTip.dy, t) * h,
    );
    final ctrl = Offset((ls.dx + lt.dx) / 2 - w * 0.04, (ls.dy + lt.dy) / 2);
    final stemPath = Path()
      ..moveTo(ls.dx, ls.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, lt.dx, lt.dy);
    canvas.drawPath(stemPath, strokePaint..strokeWidth = strokeWidth * 0.9);

    // Aksen daun mini
    final leafW = w * 0.11;
    final leafPath = Path()
      ..moveTo(ls.dx, ls.dy - h * 0.03)
      ..quadraticBezierTo(
        ls.dx + leafW,
        ls.dy - h * 0.14,
        lt.dx + w * 0.07,
        lt.dy + h * 0.02,
      )
      ..quadraticBezierTo(
        ls.dx + w * 0.03,
        ls.dy - h * 0.01,
        ls.dx,
        ls.dy - h * 0.03,
      );
    canvas.drawPath(leafPath, strokePaint..strokeWidth = strokeWidth * 0.72);

    // Biji alpukat / bintik stroberi (muncul & menghilang halus)
    final seedAlpha = _lerp(a.seedAlpha, b.seedAlpha, t);
    if (seedAlpha > 0.04) {
      final sc = Offset(
        _lerp(a.seedCenter.dx, b.seedCenter.dx, t) * w,
        _lerp(a.seedCenter.dy, b.seedCenter.dy, t) * h,
      );
      final rx = _lerp(a.seedRadius.width, b.seedRadius.width, t) * w;
      final ry = _lerp(a.seedRadius.height, b.seedRadius.height, t) * h;
      final oval = Rect.fromCenter(center: sc, width: rx * 2, height: ry * 2);
      canvas.drawOval(
        oval,
        Paint()
          ..color = color.withValues(alpha: seedAlpha * 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.85,
      );
    }

    // Titik cahaya bergerak halus mengikuti keliling buah
    final metrics = path.computeMetrics().toList();
    if (metrics.isNotEmpty) {
      final metric = metrics.first;
      final pos = ((progress * 2.0) % 1.0) * metric.length;
      final seg = metric.extractPath(
        pos,
        math.min(metric.length, pos + metric.length * 0.22),
      );
      canvas.drawPath(
        seg,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.55
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  Path _buildSmoothClosedPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    final n = pts.length;
    path.moveTo(
      (pts[n - 1].dx + pts[0].dx) / 2,
      (pts[n - 1].dy + pts[0].dy) / 2,
    );
    for (var i = 0; i < n; i++) {
      final p0 = pts[i];
      final p1 = pts[(i + 1) % n];
      path.quadraticBezierTo(
        p0.dx,
        p0.dy,
        (p0.dx + p1.dx) / 2,
        (p0.dy + p1.dy) / 2,
      );
    }
    path.close();
    return path;
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  bool shouldRepaint(covariant _FruitMorphPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
