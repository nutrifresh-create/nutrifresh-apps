import 'dart:convert';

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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = placeholderColor ??
        (isDark ? NfColors.elevatedDark : NfColors.ivory);
    final accent = accentColor ?? (isDark ? NfColors.mint : NfColors.sage);
    final cleanUrl = url.trim();

    if (cleanUrl.startsWith('data:image/')) {
      final comma = cleanUrl.indexOf(',');
      if (comma > 0) {
        try {
          final bytes = base64Decode(cleanUrl.substring(comma + 1));
          return Image.memory(
            bytes,
            fit: fit,
            alignment: alignment,
            errorBuilder: (_, __, ___) => hidePlaceholderOnError
                ? const SizedBox.shrink()
                : _FallbackSurface(
                    bg: bg,
                    icon: fallbackIcon,
                    iconSize: fallbackIconSize,
                    color: accent,
                  ),
          );
        } catch (_) {}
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
              duration: const Duration(milliseconds: 300),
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
              duration: fadeDuration,
              curve: NfMotion.glide,
              child: zoomSettle
                  ? AnimatedScale(
                      scale: loaded ? 1.0 : 1.045,
                      duration: fadeDuration,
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
          duration: NfMotion.medium,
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
