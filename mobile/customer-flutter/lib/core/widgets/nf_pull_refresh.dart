import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_fruit_loader.dart';

/// Pengganti `RefreshIndicator` standar agar **tidak pernah muncul spinner lingkaran biasa**.
/// Menampilkan animasi **siluet buah morph (`NfFruitMorphLoader`)** yang meluncur turun & membesar halus
/// saat pengguna menarik layar ke bawah.
class NfFruitPullRefresh extends StatefulWidget {
  const NfFruitPullRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.color = NfColors.forest,
    this.edgeOffset = 0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final Color color;
  final double edgeOffset;

  @override
  State<NfFruitPullRefresh> createState() => _NfFruitPullRefreshState();
}

class _NfFruitPullRefreshState extends State<NfFruitPullRefresh> {
  double _pull = 0.0;
  bool _refreshing = false;
  static const double _trigger = 74.0;

  Future<void> _startRefresh() async {
    if (_refreshing) return;
    NfMotion.light();
    setState(() {
      _refreshing = true;
      _pull = _trigger;
    });
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _pull = 0.0;
        });
      }
    }
  }

  bool _onNotification(ScrollNotification n) {
    if (_refreshing) return false;
    if (n.depth != 0) return false;
    if (n is OverscrollNotification && n.overscroll < 0) {
      final next = (_pull + (-n.overscroll * 0.55)).clamp(0.0, _trigger + 34.0);
      if (next != _pull) setState(() => _pull = next);
    } else if (n is ScrollUpdateNotification && n.metrics.pixels < 0) {
      final next = (-n.metrics.pixels * 0.9).clamp(0.0, _trigger + 34.0);
      if (next != _pull) setState(() => _pull = next);
    } else if (n is ScrollEndNotification) {
      if (_pull >= _trigger) {
        _startRefresh();
      } else if (_pull > 0) {
        setState(() => _pull = 0.0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visible = _pull > 2 || _refreshing;
    final progress = (_pull / _trigger).clamp(0.0, 1.0);

    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(
            top: widget.edgeOffset + (visible ? 10 + (_pull * 0.22) : -54),
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  duration: NfMotion.reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  opacity: visible ? (0.35 + progress * 0.65).clamp(0.0, 1.0) : 0.0,
                  child: AnimatedScale(
                    duration: NfMotion.reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: NfMotion.glide,
                    scale: _refreshing ? 1.0 : (0.72 + progress * 0.28),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isDark
                            ? NfColors.surfaceDark.withValues(alpha: 0.96)
                            : Colors.white.withValues(alpha: 0.96),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Center(
                        child: NfFruitMorphLoader(
                          size: 26,
                          strokeWidth: 2.0,
                          color: isDark ? NfColors.mint : widget.color,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
