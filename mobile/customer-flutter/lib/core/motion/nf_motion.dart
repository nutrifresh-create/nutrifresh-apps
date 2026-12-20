import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Kurva gerak halus & haptics terstandar untuk seluruh aplikasi NutriFresh.
abstract final class NfMotion {
  static bool reducedMotion = false;

  static const Curve glide = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve spring = Cubic(0.32, 1.18, 0.44, 1.0);
  static const Curve exit = Cubic(0.4, 0.0, 1.0, 1.0);

  static Duration d(Duration normal) =>
      reducedMotion ? Duration.zero : normal;

  static const Duration fast = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 380);
  static const Duration slow = Duration(milliseconds: 620);
  static const Duration waveMorph = Duration(milliseconds: 700);

  static void tap() => HapticFeedback.selectionClick();
  static void light() => HapticFeedback.lightImpact();
  static void success() => HapticFeedback.mediumImpact();

  /// Transisi rute layar mulus (scale halus + slide lembut + fade).
  static Route<T> glideRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        final enter = CurvedAnimation(parent: animation, curve: glide);
        final leave = CurvedAnimation(parent: secondaryAnimation, curve: glide);
        return FadeTransition(
          opacity: Tween<double>(begin: 0.0, end: 1.0).animate(enter),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(enter),
            child: ScaleTransition(
              scale: Tween<double>(begin: 1.0, end: 0.96).animate(leave),
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// Bottom sheet dengan animasi pegas masuk & keluar halus + drag-to-dismiss native.
  static Future<T?> showSmoothSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useSafeArea = true,
    Color? barrierColor,
  }) {
    light();
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      backgroundColor: Colors.transparent,
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.48),
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 420),
        reverseDuration: Duration(milliseconds: 300),
        curve: glide,
        reverseCurve: exit,
      ),
      builder: builder,
    );
  }
}

/// Pembungkus animasi masuk halus (fade + slide ringan + scale) agar elemen tidak muncul mendadak.
class NfReveal extends StatefulWidget {
  const NfReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 360),
    this.offsetY = 14.0,
    this.beginScale = 0.985,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;
  final double beginScale;

  @override
  State<NfReveal> createState() => _NfRevealState();
}

class _NfRevealState extends State<NfReveal> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _shown = true);
      });
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dur = NfMotion.d(widget.duration);
    return TweenAnimationBuilder<double>(
      duration: dur,
      curve: NfMotion.glide,
      tween: Tween(begin: _shown ? 0.0 : 0.0, end: _shown ? 1.0 : 0.0),
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * widget.offsetY),
          child: Transform.scale(
            scale: widget.beginScale + ((1 - widget.beginScale) * t),
            child: child,
          ),
        ),
      ),
      child: widget.child,
    );
  }
}

/// Tombol taktil berbasis skala pegas agar setiap sentuhan terasa hidup seperti aplikasi native iOS/Android.
class NfPressScale extends StatefulWidget {
  const NfPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.965,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool haptic;

  @override
  State<NfPressScale> createState() => _NfPressScaleState();
}

class _NfPressScaleState extends State<NfPressScale> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v || !mounted) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
      onTapCancel: () => _setPressed(false),
      onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) NfMotion.tap();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: NfMotion.glide,
        child: widget.child,
      ),
    );
  }
}
