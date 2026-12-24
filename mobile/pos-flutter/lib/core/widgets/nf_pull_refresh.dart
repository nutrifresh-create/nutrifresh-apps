import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_fruit_loader.dart';

/// Pengganti `RefreshIndicator` standar agar **tidak pernah muncul spinner lingkaran biasa**.
/// Menampilkan animasi **siluet buah morph (`NfFruitMorphLoader`)** yang meluncur turun & membesar halus
/// saat pengguna menarik layar ke bawah, dan tetap stabil memicu refresh pada `BouncingScrollPhysics`.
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
  bool _isDragging = false;
  bool _startedAtTop = false;
  bool _armed = false;
  static const double _trigger = 70.0;

  Future<void> _startRefresh() async {
    if (_refreshing) return;
    _isDragging = false;
    _startedAtTop = false;
    _armed = false;
    NfMotion.light();
    setState(() {
      _refreshing = true;
      _pull = _trigger;
    });
    final minDelay = Future<void>.delayed(const Duration(milliseconds: 420));
    try {
      await Future.wait([widget.onRefresh(), minDelay]);
    } catch (_) {
      // Jangan biarkan error jaringan membuat indikator refresh macet.
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _pull = 0.0;
        });
      }
    }
  }

  void _updatePullDuringDrag(double next) {
    final clamped = next.clamp(0.0, _trigger + 36.0);
    if (clamped >= _trigger && !_armed) {
      _armed = true;
      NfMotion.tap();
    } else if (clamped < _trigger * 0.75 && _armed) {
      _armed = false;
    }
    if ((clamped - _pull).abs() > 0.5) {
      setState(() => _pull = clamped);
    }
  }

  void _finishDrag() {
    if (!_isDragging && _pull <= 0) return;
    _isDragging = false;
    _startedAtTop = false;
    if (_armed || _pull >= _trigger) {
      _startRefresh();
    } else if (_pull > 0) {
      _armed = false;
      setState(() => _pull = 0.0);
    }
  }

  bool _onNotification(ScrollNotification n) {
    if (_refreshing) return false;
    if (n.depth != 0) return false;
    if (n.metrics.axis != Axis.vertical) return false;

    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _isDragging = true;
        // Hanya izinkan tarik-refresh jika geseran jari dimulai saat posisi sudah di paling atas
        // agar scroll cepat kembali ke atas (bounce/overscroll) tidak pernah memicu reload sendiri!
        _startedAtTop = n.metrics.pixels <= 1.0;
        _armed = false;
      }
    } else if (n is OverscrollNotification && n.overscroll < 0) {
      if (_isDragging && _startedAtTop) {
        _updatePullDuringDrag(_pull + (-n.overscroll * 0.65));
      }
    } else if (n is ScrollUpdateNotification) {
      if (n.dragDetails != null) {
        if (!_isDragging) {
          _isDragging = true;
          _startedAtTop = n.metrics.pixels <= 1.0;
        }
        if (_startedAtTop) {
          if (n.metrics.pixels < 0) {
            _updatePullDuringDrag(-n.metrics.pixels * 0.92);
          } else if (_pull > 0) {
            _updatePullDuringDrag(0.0);
          }
        }
      } else if (_isDragging) {
        // Pengguna baru saja melepas jari pada BouncingScrollPhysics (sebelum spring-back mengembalikan pixels ke 0).
        _finishDrag();
      }
    } else if (n is UserScrollNotification &&
        n.direction == ScrollDirection.idle &&
        _isDragging) {
      _finishDrag();
    } else if (n is ScrollEndNotification) {
      _finishDrag();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visible = _pull > 2 || _refreshing;
    final progress = (_pull / _trigger).clamp(0.0, 1.0);
    final targetTop =
        widget.edgeOffset + (visible ? 10.0 + (_pull * 0.24) : -56.0);

    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          AnimatedPositioned(
            duration: _isDragging || NfMotion.reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: NfMotion.glide,
            top: targetTop,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  duration: NfMotion.reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  opacity:
                      visible ? (0.35 + progress * 0.65).clamp(0.0, 1.0) : 0.0,
                  child: AnimatedScale(
                    duration: NfMotion.reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: NfMotion.glide,
                    scale: _refreshing
                        ? 1.04
                        : (_armed ? 1.06 : (0.72 + progress * 0.28)),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isDark
                            ? NfColors.surfaceDark.withValues(alpha: 0.96)
                            : Colors.white.withValues(alpha: 0.96),
                        border: _armed || _refreshing
                            ? Border.all(
                                color: (isDark ? NfColors.mint : widget.color)
                                    .withValues(alpha: 0.35),
                                width: 1.5,
                              )
                            : null,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Center(
                        // Hanya mount loader animasi saat ditarik/refresh agar tidak membakar baterai di latar (idle 0 FPS).
                        child: visible
                            ? NfFruitMorphLoader(
                                size: 26,
                                strokeWidth: 2.0,
                                color: isDark ? NfColors.mint : widget.color,
                              )
                            : const SizedBox.shrink(),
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
