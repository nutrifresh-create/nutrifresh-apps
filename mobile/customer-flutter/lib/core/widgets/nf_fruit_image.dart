import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_fruit_loader.dart';

/// Komponen gambar buah & banner standar NutriFresh tanpa pop-in mendadak:
/// - Menampilkan **siluet animasi morph buah** (`NfFruitMorphLoader`) berlatar pastel halus saat gambar dimuat.
/// - Begitu frame gambar siap, gambar **fade-in + zoom-settle** mulus (`1.04 → 1.0`, 420 ms).
/// - Untuk gambar yang sudah di-cache (`wasSynchronouslyLoaded`), langsung tampil tajam tanpa kedipan.
/// - Begitu selesai dimuat, loader animasi dilepas otomatis agar scrolling tetap hemat baterai & 60–120 fps.
class NfFruitImage extends StatelessWidget {
  const NfFruitImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.placeholderColor,
    this.accentColor,
    this.loaderSize = 26,
    this.fallbackIconSize = 30,
    this.fallbackIcon = Icons.eco_rounded,
    this.showLoader = true,
    this.fadeDuration = const Duration(milliseconds: 420),
    this.zoomSettle = true,
    this.hidePlaceholderOnError = false,
  });

  final String url;
  final BoxFit fit;
  final Alignment alignment;
  final Color? placeholderColor;
  final Color? accentColor;
  final double loaderSize;
  final double fallbackIconSize;
  final IconData fallbackIcon;
  final bool showLoader;
  final Duration fadeDuration;
  final bool zoomSettle;
  final bool hidePlaceholderOnError;

  // Cache LRU untuk decode gambar base64 agar tidak decode ulang di setiap build/scroll!
  static final LinkedHashMap<int, Uint8List> _b64Cache =
      LinkedHashMap<int, Uint8List>();

  static Uint8List? _decodeBase64Cached(String dataUri) {
    final key = Object.hash(dataUri.length, dataUri.hashCode);
    final cached = _b64Cache.remove(key);
    if (cached != null) {
      _b64Cache[key] = cached;
      return cached;
    }
    final comma = dataUri.indexOf(',');
    if (comma <= 0) return null;
    try {
      final bytes = base64Decode(dataUri.substring(comma + 1));
      if (_b64Cache.length >= 48) {
        _b64Cache.remove(_b64Cache.keys.first);
      }
      _b64Cache[key] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static String _resolveUrl(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '';
    if (clean.startsWith('http://') ||
        clean.startsWith('https://') ||
        clean.startsWith('data:image/')) {
      return clean;
    }
    if (clean.startsWith('/')) {
      return 'https://nutrifresh.my.id$clean';
    }
    if (clean.startsWith('assets/') || clean.startsWith('images/')) {
      return 'https://nutrifresh.my.id/$clean';
    }
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = placeholderColor ??
        (isDark ? NfColors.elevatedDark : NfColors.ivory);
    final accent = accentColor ?? (isDark ? NfColors.mint : NfColors.sage);
    final cleanUrl = _resolveUrl(url);
    final effFade = NfMotion.d(fadeDuration);

    if (cleanUrl.startsWith('data:image/')) {
      final bytes = _decodeBase64Cached(cleanUrl);
      if (bytes != null) {
        return Image.memory(
          bytes,
          fit: fit,
          alignment: alignment,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => hidePlaceholderOnError
              ? const SizedBox.shrink()
              : _FallbackSurface(
                  bg: bg,
                  icon: fallbackIcon,
                  iconSize: fallbackIconSize,
                  color: accent,
                ),
        );
      }
    }

    if (!cleanUrl.startsWith('http')) {
      return hidePlaceholderOnError
          ? const SizedBox.shrink()
          : _FallbackSurface(
              bg: bg,
              icon: fallbackIcon,
              iconSize: fallbackIconSize,
              color: accent,
            );
    }

    return Image.network(
      cleanUrl,
      fit: fit,
      alignment: alignment,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) {
          return child;
        }
        final loaded = frame != null;
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: NfMotion.d(const Duration(milliseconds: 300)),
              child: loaded
                  ? const SizedBox.shrink(key: ValueKey('img_loaded_bg'))
                  : _ShimmerFruitPlaceholder(
                      key: const ValueKey('img_loading_bg'),
                      bg: bg,
                      accent: accent,
                      loaderSize: loaderSize,
                      showLoader: showLoader,
                    ),
            ),
            AnimatedOpacity(
              opacity: loaded ? 1.0 : 0.0,
              duration: effFade,
              curve: NfMotion.glide,
              child: zoomSettle
                  ? AnimatedScale(
                      scale: loaded ? 1.0 : 1.045,
                      duration: effFade,
                      curve: NfMotion.glide,
                      child: child,
                    )
                  : child,
            ),
          ],
        );
      },
      errorBuilder: (_, __, ___) {
        if (hidePlaceholderOnError) {
          return const SizedBox.shrink();
        }
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: NfMotion.d(NfMotion.medium),
          curve: NfMotion.glide,
          builder: (_, t, child) => Opacity(opacity: t, child: child),
          child: _FallbackSurface(
            bg: bg,
            icon: fallbackIcon,
            iconSize: fallbackIconSize,
            color: accent,
          ),
        );
      },
    );
  }
}

class _ShimmerFruitPlaceholder extends StatelessWidget {
  const _ShimmerFruitPlaceholder({
    super.key,
    required this.bg,
    required this.accent,
    required this.loaderSize,
    required this.showLoader,
  });

  final Color bg;
  final Color accent;
  final double loaderSize;
  final bool showLoader;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            bg,
            Color.lerp(bg, accent, 0.08)!,
            bg,
          ],
        ),
      ),
      child: showLoader
          ? Center(
              child: NfFruitMorphLoader(
                size: loaderSize,
                strokeWidth: loaderSize < 20 ? 1.6 : 2.1,
                color: accent.withValues(alpha: 0.72),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _FallbackSurface extends StatelessWidget {
  const _FallbackSurface({
    required this.bg,
    required this.icon,
    required this.iconSize,
    required this.color,
  });

  final Color bg;
  final IconData icon;
  final double iconSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: bg,
      child: Center(
        child: Icon(
          icon,
          size: iconSize,
          color: color.withValues(alpha: 0.58),
        ),
      ),
    );
  }
}
