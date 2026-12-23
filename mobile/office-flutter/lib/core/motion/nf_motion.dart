import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/nutrifresh_theme.dart';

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
      transitionDuration: d(const Duration(milliseconds: 440)),
      reverseTransitionDuration: d(const Duration(milliseconds: 320)),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        if (reducedMotion) return child;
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

  /// Bottom sheet dengan permukaan solid membulat 28px + animasi pegas masuk & keluar halus.
  static Future<T?> showSmoothSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useSafeArea = true,
    bool isDismissible = true,
    bool enableDrag = true,
    Color? barrierColor,
    Color? backgroundColor,
    double? maxWidth,
  }) {
    light();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      constraints: maxWidth != null ? BoxConstraints(maxWidth: maxWidth) : null,
      backgroundColor: backgroundColor ??
          (isDark ? NfColors.surfaceDark : Colors.white),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.48),
      sheetAnimationStyle: AnimationStyle(
        duration: d(const Duration(milliseconds: 380)),
        reverseDuration: d(const Duration(milliseconds: 280)),
        curve: glide,
        reverseCurve: exit,
      ),
      builder: builder,
    );
  }
}

/// Overlay toast ringan di atas modal bottom sheet (`rootOverlay: true`) agar pesan validasi,
/// salin teks, & error di dalam sheet SELALU terlihat jelas (tidak tertutup backdrop modal).
abstract final class NfToast {
  static OverlayEntry? _activeEntry;
  static Timer? _activeTimer;

  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    bool isWarning = false,
    bool isSuccess = false,
    bool? bottomCapsule,
    Duration duration = const Duration(milliseconds: 2400),
  }) {
    final text = message.trim();
    if (text.isEmpty) return;
    _activeTimer?.cancel();
    _activeEntry?.remove();
    _activeEntry = null;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
      return;
    }

    // Sukses/tambah buah/klaim voucher tampil sebagai kapsul gelap mengambang di bawah (ala Video 3),
    // sedangkan pesan error/peringatan tetap di atas agar tidak tertutup keyboard & modal sheet!
    final useBottomCapsule = bottomCapsule ?? (isSuccess && !isError && !isWarning);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) {
        final topPad = MediaQuery.paddingOf(ctx).top;
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        final kbBottom = MediaQuery.viewInsetsOf(ctx).bottom;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isError
            ? const Color(0xFFB91C1C)
            : (isWarning
                ? const Color(0xFFD97706)
                : (useBottomCapsule
                    ? const Color(0xFF141C18)
                    : (isSuccess
                        ? NfColors.forest
                        : (isDark ? NfColors.elevatedDark : const Color(0xFF1A2A23)))));
        final icon = isError
            ? Icons.error_outline_rounded
            : (isWarning
                ? Icons.warning_amber_rounded
                : (isSuccess
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded));

        final capsule = TweenAnimationBuilder<double>(
          duration: NfMotion.d(const Duration(milliseconds: 280)),
          curve: NfMotion.spring,
          tween: Tween(begin: 0.0, end: 1.0),
          builder: (_, t, child) => Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - t) * (useBottomCapsule ? 18 : -14)),
              child: Transform.scale(
                scale: 0.92 + 0.08 * t,
                child: child,
              ),
            ),
          ),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: useBottomCapsule ? 16 : 14,
              vertical: useBottomCapsule ? 10 : 11,
            ),
            decoration: BoxDecoration(
              color: bg.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(useBottomCapsule ? 99 : 16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: useBottomCapsule ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSuccess && useBottomCapsule
                      ? const Color(0xFF4ADE80)
                      : Colors.white,
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    text,
                    maxLines: useBottomCapsule ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.6,
                      fontWeight: FontWeight.w700,
                      height: 1.32,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        if (useBottomCapsule) {
          return Positioned(
            bottom: (kbBottom > 0 ? kbBottom + 14 : bottomPad + 92),
            left: 20,
            right: 20,
            child: IgnorePointer(
              child: Center(
                child: Material(
                  color: Colors.transparent,
                  child: capsule,
                ),
              ),
            ),
          );
        }

        return Positioned(
          top: topPad + 12,
          left: 16,
          right: 16,
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: capsule,
            ),
          ),
        );
      },
    );

    _activeEntry = entry;
    overlay.insert(entry);
    _activeTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        entry.remove();
        _activeEntry = null;
      }
    });
  }
}

/// Pembuka tautan eksternal aman (WhatsApp, Google Maps, IG/TikTok, Browser) dengan `try/catch`
/// dan notifikasi toast bila aplikasi target belum terpasang.
Future<bool> nfOpenExternalUrl(
  BuildContext? context,
  String rawUrl, {
  String fallbackError = 'Tidak dapat membuka tautan di perangkat ini.',
}) async {
  final clean = rawUrl.trim();
  if (clean.isEmpty) return false;
  final uri = Uri.tryParse(clean);
  if (uri == null) return false;
  try {
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      final inApp = await launchUrl(uri, mode: LaunchMode.platformDefault);
      if (!inApp && context != null && context.mounted) {
        NfToast.show(context, fallbackError, isError: true);
      }
      return inApp;
    }
    return true;
  } catch (_) {
    if (context != null && context.mounted) {
      NfToast.show(context, fallbackError, isError: true);
    }
    return false;
  }
}

/// Format tanggal/jam ISO UTC Supabase -> waktu lokal perangkat (WIB/WITA/WIT).
abstract final class NfTime {
  static DateTime? parseLocal(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final dt = DateTime.tryParse(s);
    if (dt == null) return null;
    return dt.isUtc ? dt.toLocal() : dt;
  }

  static String _p2(int n) => n.toString().padLeft(2, '0');

  /// `21/12/2026 14:05` (waktu lokal perangkat).
  static String formatDateTime(String raw) {
    final dt = parseLocal(raw);
    if (dt == null) {
      final clean = raw.replaceFirst('T', ' ').trim();
      return clean.length >= 16 ? clean.substring(0, 16) : clean;
    }
    return '${_p2(dt.day)}/${_p2(dt.month)}/${dt.year} ${_p2(dt.hour)}:${_p2(dt.minute)}';
  }

  /// `21/12/2026` (waktu lokal perangkat).
  static String formatDate(String raw) {
    final dt = parseLocal(raw);
    if (dt == null) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
    return '${_p2(dt.day)}/${_p2(dt.month)}/${dt.year}';
  }

  /// `14:05` (waktu lokal perangkat).
  static String formatTime(String raw) {
    final dt = parseLocal(raw);
    if (dt == null) {
      return raw.length >= 16 ? raw.substring(11, 16) : '';
    }
    return '${_p2(dt.hour)}:${_p2(dt.minute)}';
  }

  /// `Baru saja`, `12 dtk lalu`, `3 mnt lalu`, dst.
  static String formatRelative(String raw) {
    final dt = parseLocal(raw);
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative || diff.inSeconds < 8) return 'Baru saja';
    if (diff.inSeconds < 60) return '${diff.inSeconds} dtk lalu';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    return formatDateTime(raw);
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
    if (NfMotion.reducedMotion || widget.delay == Duration.zero) {
      if (NfMotion.reducedMotion) {
        _shown = true;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _shown = true);
        });
      }
    } else {
      Future<void>.delayed(NfMotion.d(widget.delay), () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (NfMotion.reducedMotion) return widget.child;
    final dur = NfMotion.d(widget.duration);
    return TweenAnimationBuilder<double>(
      duration: dur,
      curve: NfMotion.glide,
      tween: Tween(begin: 0.0, end: _shown ? 1.0 : 0.0),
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
        scale: (_pressed && !NfMotion.reducedMotion) ? widget.scale : 1.0,
        duration: NfMotion.d(const Duration(milliseconds: 140)),
        curve: NfMotion.glide,
        child: widget.child,
      ),
    );
  }
}
