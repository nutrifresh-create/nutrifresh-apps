import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import '../utils/qris_engine.dart';

/// Angka harga Rupiah yang bergulir mulus (odometer) setiap kali nilai berubah.
class NfRollingPrice extends StatelessWidget {
  const NfRollingPrice({
    super.key,
    required this.amount,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.duration = const Duration(milliseconds: 340),
  });

  final int amount;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (NfMotion.reducedMotion) {
      return Text(
        '$prefix${formatRupiah(amount)}$suffix',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: effectiveStyle,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: amount.toDouble(), end: amount.toDouble()),
      duration: duration,
      curve: NfMotion.glide,
      builder: (_, val, __) => Text(
        '$prefix${formatRupiah(val.round())}$suffix',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: effectiveStyle,
      ),
    );
  }
}

/// Angka bulat/label singkat dengan animasi gulir vertikal (slot/odometer) saat berubah.
class NfRollingText extends StatelessWidget {
  const NfRollingText({
    super.key,
    required this.text,
    this.style,
    this.duration = const Duration(milliseconds: 220),
  });

  final String text;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (NfMotion.reducedMotion) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: effectiveStyle,
      );
    }
    return ClipRect(
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: NfMotion.glide,
        switchOutCurve: NfMotion.exit,
        transitionBuilder: (child, anim) {
          final isIncoming = child.key == ValueKey<String>(text);
          final beginOffset = isIncoming
              ? const Offset(0, 0.65)
              : const Offset(0, -0.65);
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: beginOffset,
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          );
        },
        child: Text(
          text,
          key: ValueKey<String>(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: effectiveStyle,
        ),
      ),
    );
  }
}

/// Wrapper kemunculan bertahap (*staggered entrance*) ringan berbasis GPU untuk daftar/form.
class NfStaggeredEntrance extends StatefulWidget {
  const NfStaggeredEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.stepMs = 45,
    this.maxDelayMs = 260,
    this.slideY = 14.0,
    this.duration = const Duration(milliseconds: 340),
  });

  final Widget child;
  final int index;
  final int stepMs;
  final int maxDelayMs;
  final double slideY;
  final Duration duration;

  @override
  State<NfStaggeredEntrance> createState() => _NfStaggeredEntranceState();
}

class _NfStaggeredEntranceState extends State<NfStaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: NfMotion.d(widget.duration),
    );
    if (NfMotion.reducedMotion) {
      _ctrl.value = 1.0;
    } else {
      final delay = (widget.index * widget.stepMs).clamp(0, widget.maxDelayMs);
      if (delay <= 0) {
        _ctrl.forward();
      } else {
        _delayTimer = Timer(Duration(milliseconds: delay), () {
          if (mounted) _ctrl.forward();
        });
      }
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (NfMotion.reducedMotion) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (_, child) {
        final t = NfMotion.glide.transform(_ctrl.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * widget.slideY),
            child: child,
          ),
        );
      },
    );
  }
}

/// Controller untuk memicu getaran salah (*shake + red glow + staggered clear*) pada `NfPinOtpBoxes`.
class NfPinBoxController extends ChangeNotifier {
  int _errorSeq = 0;
  bool _clearAfterError = false;

  int get errorSeq => _errorSeq;
  bool get clearAfterError => _clearAfterError;

  void triggerErrorShake({bool clearAfter = true}) {
    _clearAfterError = clearAfter;
    _errorSeq++;
    notifyListeners();
  }
}

/// Kotak PIN / OTP 6 digit dengan animasi gulir angka vertikal (*odometer digit roll*),
/// sorotan border aktif, serta animasi getar + tepi merah + hapus berurutan saat salah.
class NfPinOtpBoxes extends StatefulWidget {
  const NfPinOtpBoxes({
    super.key,
    required this.controller,
    this.boxController,
    this.length = 6,
    this.obscureText = false,
    this.accentColor,
    this.onCompleted,
    this.onChanged,
  });

  final TextEditingController controller;
  final NfPinBoxController? boxController;
  final int length;
  final bool obscureText;
  final Color? accentColor;
  final ValueChanged<String>? onCompleted;
  final ValueChanged<String>? onChanged;

  @override
  State<NfPinOtpBoxes> createState() => _NfPinOtpBoxesState();
}

class _NfPinOtpBoxesState extends State<NfPinOtpBoxes>
    with TickerProviderStateMixin {
  final _focusNode = FocusNode();
  late final AnimationController _shakeCtrl;
  late final AnimationController _cursorCtrl;
  bool _isError = false;
  Timer? _clearTimer;
  Timer? _errResetTimer;
  int _lastLen = 0;

  @override
  void initState() {
    super.initState();
    _lastLen = widget.controller.text.length;
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: NfMotion.d(const Duration(milliseconds: 460)),
    );
    _cursorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    if (!NfMotion.reducedMotion) {
      _cursorCtrl.repeat(reverse: true);
    }
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChanged);
    widget.boxController?.addListener(_onBoxSignal);
  }

  @override
  void didUpdateWidget(covariant NfPinOtpBoxes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxController != widget.boxController) {
      oldWidget.boxController?.removeListener(_onBoxSignal);
      widget.boxController?.addListener(_onBoxSignal);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    _clearTimer?.cancel();
    _errResetTimer?.cancel();
    _focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChanged);
    widget.boxController?.removeListener(_onBoxSignal);
    _focusNode.dispose();
    _shakeCtrl.dispose();
    _cursorCtrl.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  void _onTextChanged() {
    final txt = widget.controller.text;
    if (_isError && txt.length > _lastLen) {
      _isError = false;
    }
    if (txt.length != _lastLen) {
      final grew = txt.length > _lastLen;
      _lastLen = txt.length;
      if (grew) NfMotion.tap();
      widget.onChanged?.call(txt);
      if (grew && txt.length == widget.length) {
        widget.onCompleted?.call(txt);
      }
    }
    if (mounted) setState(() {});
  }

  void _onBoxSignal() {
    if (!mounted) return;
    NfMotion.light();
    setState(() => _isError = true);
    if (!NfMotion.reducedMotion) {
      _shakeCtrl.forward(from: 0);
    }
    _clearTimer?.cancel();
    _errResetTimer?.cancel();
    if (widget.boxController?.clearAfterError == true &&
        widget.controller.text.isNotEmpty) {
      // Hapus angka satu per satu secara berurutan agar tampak bergulir keluar mulus!
      _clearTimer = Timer.periodic(const Duration(milliseconds: 52), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        final cur = widget.controller.text;
        if (cur.isEmpty) {
          t.cancel();
          return;
        }
        widget.controller.text = cur.substring(0, cur.length - 1);
      });
    }
    _errResetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _isError = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.accentColor ?? (isDark ? NfColors.mint : NfColors.emerald);
    final raw = widget.controller.text;
    final hasFocus = _focusNode.hasFocus;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusNode.requestFocus(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // TextField tersembunyi untuk dukungan penuh keyboard HP, tempel (paste), & autofill
          Opacity(
            opacity: 0.0,
            child: SizedBox(
              height: 50,
              width: double.infinity,
              child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                keyboardType: TextInputType.number,
                maxLength: widget.length,
                enableInteractiveSelection: false,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(widget.length),
                ],
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _shakeCtrl,
            builder: (_, child) {
              final s = _shakeCtrl.value;
              final dx = s > 0 && s < 1
                  ? math.sin(s * math.pi * 4.5) * 9.5 * (1.0 - s)
                  : 0.0;
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < widget.length; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: i == 0 ? 0 : 4,
                        right: i == widget.length - 1 ? 0 : 4,
                      ),
                      child: _buildBox(
                        index: i,
                        char: i < raw.length ? raw[i] : '',
                        isActive: hasFocus &&
                            (i == raw.length ||
                                (raw.length == widget.length &&
                                    i == widget.length - 1)),
                        isFilled: i < raw.length,
                        isDark: isDark,
                        accent: accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBox({
    required int index,
    required String char,
    required bool isActive,
    required bool isFilled,
    required bool isDark,
    required Color accent,
  }) {
    final borderColor = _isError
        ? NfColors.danger
        : isActive
            ? accent
            : isFilled
                ? accent.withValues(alpha: 0.55)
                : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight);
    final fillBg = _isError
        ? NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.06)
        : isActive
            ? accent.withValues(alpha: isDark ? 0.14 : 0.05)
            : (isDark ? NfColors.elevatedDark : Colors.white);

    final display = char.isEmpty ? '' : (widget.obscureText ? '●' : char);

    return AnimatedContainer(
      duration: NfMotion.d(const Duration(milliseconds: 180)),
      curve: NfMotion.glide,
      height: 50,
      decoration: BoxDecoration(
        color: fillBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: (_isError || isActive) ? 2.0 : 1.2,
        ),
        boxShadow: isActive && !_isError
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: NfMotion.d(const Duration(milliseconds: 210)),
          switchInCurve: NfMotion.spring,
          switchOutCurve: NfMotion.exit,
          transitionBuilder: (child, anim) {
            final incoming = child.key == ValueKey<String>('d_${index}_$display');
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: incoming
                      ? const Offset(0, 0.72)
                      : const Offset(0, -0.72),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            );
          },
          child: display.isNotEmpty
              ? Text(
                  display,
                  key: ValueKey<String>('d_${index}_$display'),
                  style: TextStyle(
                    fontSize: widget.obscureText ? 16 : 20,
                    fontWeight: FontWeight.w800,
                    color: _isError
                        ? NfColors.danger
                        : (isDark ? NfColors.inkDark : NfColors.inkLight),
                  ),
                )
              : (isActive
                  ? FadeTransition(
                      key: ValueKey<String>('cur_$index'),
                      opacity: _cursorCtrl,
                      child: Container(
                        width: 2,
                        height: 20,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    )
                  : SizedBox.shrink(key: ValueKey<String>('empty_$index'))),
        ),
      ),
    );
  }
}

/// Ikon centang dalam lingkaran yang tergambar mulus (*stroke draw* + pantulan pegas).
class NfStrokeCheckmark extends StatefulWidget {
  const NfStrokeCheckmark({
    super.key,
    this.size = 76,
    this.color = NfColors.emerald,
    this.filledBadge = false,
    this.duration = const Duration(milliseconds: 680),
  });

  final double size;
  final Color color;
  final bool filledBadge;
  final Duration duration;

  @override
  State<NfStrokeCheckmark> createState() => _NfStrokeCheckmarkState();
}

class _NfStrokeCheckmarkState extends State<NfStrokeCheckmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: NfMotion.d(widget.duration),
    );
    if (NfMotion.reducedMotion) {
      _ctrl.value = 1.0;
    } else {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        final pop = widget.filledBadge
            ? NfMotion.spring.transform((t / 0.55).clamp(0.0, 1.0))
            : 0.92 + 0.08 * NfMotion.spring.transform(t);
        return Transform.scale(
          scale: pop.clamp(0.0, 1.15),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _StrokeCheckPainter(
                progress: t,
                color: widget.color,
                filledBadge: widget.filledBadge,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StrokeCheckPainter extends CustomPainter {
  const _StrokeCheckPainter({
    required this.progress,
    required this.color,
    required this.filledBadge,
  });

  final double progress;
  final Color color;
  final bool filledBadge;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.44;
    final sw = size.width * 0.075;

    if (filledBadge) {
      final badgeP = (progress / 0.45).clamp(0.0, 1.0);
      canvas.drawCircle(
        c,
        r * (0.4 + 0.6 * badgeP),
        Paint()..color = color.withValues(alpha: badgeP),
      );
    } else {
      final circleP = Curves.easeOutCubic.transform((progress / 0.56).clamp(0.0, 1.0));
      final ringPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;
      if (circleP >= 0.995) {
        canvas.drawCircle(c, r, ringPaint);
      } else {
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: r),
          -math.pi / 2,
          math.pi * 2 * circleP,
          false,
          ringPaint,
        );
      }
    }

    final checkP = Curves.easeOutCubic.transform(
      ((progress - 0.42) / 0.58).clamp(0.0, 1.0),
    );
    if (checkP <= 0) return;

    final p1 = Offset(c.dx - r * 0.42, c.dy + r * 0.03);
    final p2 = Offset(c.dx - r * 0.10, c.dy + r * 0.36);
    final p3 = Offset(c.dx + r * 0.46, c.dy - r * 0.30);

    final path = Path()..moveTo(p1.dx, p1.dy);
    if (checkP < 0.42) {
      final seg = checkP / 0.42;
      path.lineTo(
        p1.dx + (p2.dx - p1.dx) * seg,
        p1.dy + (p2.dy - p1.dy) * seg,
      );
    } else {
      final seg = ((checkP - 0.42) / 0.58).clamp(0.0, 1.0);
      path.lineTo(p2.dx, p2.dy);
      path.lineTo(
        p2.dx + (p3.dx - p2.dx) * seg,
        p2.dy + (p3.dy - p2.dy) * seg,
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = filledBadge ? Colors.white : color
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _StrokeCheckPainter old) =>
      old.progress != progress || old.color != color || old.filledBadge != filledBadge;
}

/// Loader kelopak botani berputar ala Video 2 (OTP checking → morphing verified badge).
class NfPetalSpinner extends StatefulWidget {
  const NfPetalSpinner({
    super.key,
    this.size = 64,
    this.color = NfColors.emerald,
  });

  final double size;
  final Color color;

  @override
  State<NfPetalSpinner> createState() => _NfPetalSpinnerState();
}

class _NfPetalSpinnerState extends State<NfPetalSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );
    if (!NfMotion.reducedMotion) {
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
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => CustomPaint(
          painter: _PetalSpinnerPainter(
            progress: _ctrl.value,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _PetalSpinnerPainter extends CustomPainter {
  const _PetalSpinnerPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    const count = 7;
    final orbit = size.width * 0.30;
    final baseAngle = progress * math.pi * 2;
    final pulse = 0.85 + 0.15 * math.sin(progress * math.pi * 2);

    for (var i = 0; i < count; i++) {
      final a = baseAngle + (i * math.pi * 2 / count);
      final pt = Offset(c.dx + math.cos(a) * orbit * pulse, c.dy + math.sin(a) * orbit * pulse);
      final alpha = (0.35 + 0.65 * ((i + 1) / count)).clamp(0.25, 1.0);
      canvas.save();
      canvas.translate(pt.dx, pt.dy);
      canvas.rotate(a + math.pi / 2);
      final petal = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * 0.15,
          height: size.width * 0.25,
        ),
        Radius.circular(size.width * 0.10),
      );
      canvas.drawRRect(
        petal,
        Paint()..color = color.withValues(alpha: alpha),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PetalSpinnerPainter old) =>
      old.progress != progress || old.color != color;
}

/// Status transisi verifikasi OTP/PIN: kotak input → kelopak berputar → lencana centang memantul!
enum NfVerifyState { idle, checking, verified }

class NfVerificationMorph extends StatelessWidget {
  const NfVerificationMorph({
    super.key,
    required this.state,
    required this.idleChild,
    this.checkingLabel = 'Memeriksa kode...',
    this.verifiedLabel = 'Terverifikasi!',
    this.accentColor = NfColors.emerald,
  });

  final NfVerifyState state;
  final Widget idleChild;
  final String checkingLabel;
  final String verifiedLabel;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: NfMotion.d(const Duration(milliseconds: 340)),
      switchInCurve: NfMotion.spring,
      switchOutCurve: NfMotion.exit,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.86, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: switch (state) {
        NfVerifyState.idle => KeyedSubtree(
            key: const ValueKey('v_idle'),
            child: idleChild,
          ),
        NfVerifyState.checking => Padding(
            key: const ValueKey('v_checking'),
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NfPetalSpinner(size: 62, color: accentColor),
                const SizedBox(height: 12),
                Text(
                  checkingLabel,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        NfVerifyState.verified => Padding(
            key: const ValueKey('v_verified'),
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NfStrokeCheckmark(
                  size: 72,
                  color: accentColor,
                  filledBadge: true,
                ),
                const SizedBox(height: 10),
                Text(
                  verifiedLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ],
            ),
          ),
      },
    );
  }
}

/// Overlay transisi sukses ala Video 1: centang melingkar → pusaran pita botani → logo NutriFresh!
class NfSuccessVortexOverlay extends StatefulWidget {
  const NfSuccessVortexOverlay({
    super.key,
    required this.onComplete,
    this.label = 'Selamat Datang!',
  });

  final VoidCallback onComplete;
  final String label;

  @override
  State<NfSuccessVortexOverlay> createState() => _NfSuccessVortexOverlayState();
}

class _NfSuccessVortexOverlayState extends State<NfSuccessVortexOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: NfMotion.reducedMotion
          ? const Duration(milliseconds: 180)
          : const Duration(milliseconds: 1120),
    );
    _ctrl.forward().whenComplete(() {
      if (mounted && !_done) {
        _done = true;
        widget.onComplete();
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        // Latar penuh 100% solid cepat agar titik PIN & form lama tidak tembus/blur di belakang.
        final bgAlpha = Curves.easeOut.transform((t / 0.14).clamp(0.0, 1.0));
        final checkPhase = ((t - 0.10) / 0.36).clamp(0.0, 1.0);
        final checkFadeOut = 1.0 - ((t - 0.44) / 0.14).clamp(0.0, 1.0);
        // Pita orbit halus berhenti & memudar tuntas SEBELUM logo muncul (tidak bertabrakan).
        final swirlPhase = ((t - 0.42) / 0.30).clamp(0.0, 1.0);
        final logoPhase = NfMotion.spring.transform(((t - 0.66) / 0.34).clamp(0.0, 1.0));

        return IgnorePointer(
          child: Opacity(
            opacity: bgAlpha.clamp(0.0, 1.0),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0A261A), Color(0xFF123D29)],
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (swirlPhase > 0 && swirlPhase < 1)
                    CustomPaint(
                      painter: _VortexSwirlPainter(progress: swirlPhase),
                    ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (checkFadeOut > 0.01 && checkPhase > 0)
                          Opacity(
                            opacity: checkFadeOut.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 0.88 + 0.12 * checkFadeOut,
                              child: SizedBox(
                                width: 82,
                                height: 82,
                                child: CustomPaint(
                                  painter: _StrokeCheckPainter(
                                    progress: checkPhase,
                                    color: const Color(0xFF4ADE80),
                                    filledBadge: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (logoPhase > 0.01)
                          Opacity(
                            opacity: logoPhase.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: 0.72 + 0.28 * logoPhase,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(22),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.24),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    padding: const EdgeInsets.all(9),
                                    child: Image.asset(
                                      'assets/images/logo.png',
                                      fit: BoxFit.contain,
                                      isAntiAlias: true,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    widget.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.4,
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
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VortexSwirlPainter extends CustomPainter {
  const _VortexSwirlPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final eased = Curves.easeOutCubic.transform(progress);
    final fade = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    if (fade <= 0.01) return;

    // 2 pita orbit vektor tajam (tapered SweepGradient, anti-aliased, tanpa lingkaran blur/pixel).
    for (var i = 0; i < 2; i++) {
      final r = 42.0 + eased * (56.0 + i * 24.0);
      final rot = eased * math.pi * (i == 0 ? 1.8 : -1.4) + (i * math.pi);
      final rect = Rect.fromCircle(center: c, radius: r);
      final color = i == 0 ? const Color(0xFF4ADE80) : const Color(0xFFA7F3D0);
      final shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 1.4,
        colors: [
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.72 * fade),
        ],
        transform: GradientRotation(rot),
      ).createShader(rect);

      canvas.drawArc(
        rect,
        rot,
        math.pi * 1.35,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 0 ? 3.5 : 2.2
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VortexSwirlPainter old) =>
      old.progress != progress;
}

/// Checkbox kotak membulat dengan pantulan pegas ala Video 3 (Keranjang Belanja).
class NfSpringCheckbox extends StatelessWidget {
  const NfSpringCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor = NfColors.emerald,
  });

  final bool value;
  final VoidCallback onChanged;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        NfMotion.tap();
        onChanged();
      },
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: AnimatedScale(
          scale: value ? 1.0 : 0.94,
          duration: NfMotion.d(const Duration(milliseconds: 220)),
          curve: NfMotion.spring,
          child: AnimatedContainer(
            duration: NfMotion.d(const Duration(milliseconds: 200)),
            curve: NfMotion.glide,
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: value ? activeColor : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: value
                    ? activeColor
                    : (isDark ? NfColors.mutedDark : const Color(0xFFCBD5E1)),
                width: 1.8,
              ),
            ),
            child: AnimatedSwitcher(
              duration: NfMotion.d(const Duration(milliseconds: 180)),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: value
                  ? const Icon(
                      Icons.check_rounded,
                      key: ValueKey('chk_on'),
                      size: 15,
                      color: Colors.white,
                    )
                  : const SizedBox.shrink(key: ValueKey('chk_off')),
            ),
          ),
        ),
      ),
    );
  }
}
