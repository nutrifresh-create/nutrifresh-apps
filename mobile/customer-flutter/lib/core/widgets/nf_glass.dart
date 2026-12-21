import 'dart:ui';

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_fruit_loader.dart';

/// Wadah kaca nyata berbasis GPU (`BackdropFilter`) — setara visual `UIVisualEffectView` / X.
class NfGlassSurface extends StatelessWidget {
  const NfGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blur = 20,
    this.padding,
    this.tintColor,
    this.borderColor,
    this.shadowOpacity = 0.08,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final Color? borderColor;
  final double shadowOpacity;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = tintColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.62));
    final stroke = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.85));

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadowOpacity <= 0
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: isDark ? shadowOpacity * 3.2 : shadowOpacity,
                  ),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: AnimatedContainer(
            duration: NfMotion.d(NfMotion.medium),
            curve: NfMotion.glide,
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: borderRadius,
              border: Border.all(color: stroke, width: 1.0),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.08 : 0.22),
                  Colors.white.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Tombol aksi utama penuh dengan loader siluet buah morphing (tanpa spinner lingkaran biasa!).
class NfPrimaryButton extends StatelessWidget {
  const NfPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.height = 54,
    this.accentColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final double height;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawBase = accentColor ?? (isDark ? NfColors.mint : NfColors.forest);
    // Di Dark Mode, jika accentColor terlalu gelap (mis. forest/mood), cerahkan sedikit agar tombol selalu kontras.
    final base = (isDark && rawBase.computeLuminance() < 0.14)
        ? Color.lerp(rawBase, NfColors.mint, 0.42)!
        : rawBase;
    final bgTop = isDark
        ? Color.lerp(base, Colors.white, 0.18)!
        : Color.lerp(base, Colors.white, 0.12)!;
    final fg = base.computeLuminance() > 0.42 ? NfColors.obsidian : Colors.white;
    final enabled = onPressed != null && !isLoading;

    return NfPressScale(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        duration: NfMotion.d(NfMotion.fast),
        opacity: enabled || isLoading ? 1.0 : 0.55,
        child: AnimatedContainer(
          duration: NfMotion.d(NfMotion.medium),
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgTop, base],
            ),
            boxShadow: [
              BoxShadow(
                color: base.withValues(alpha: isDark ? 0.42 : 0.28),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: NfMotion.d(NfMotion.fast),
            child: isLoading
                ? NfFruitMorphLoader(
                    key: const ValueKey('loading'),
                    size: 26,
                    strokeWidth: 2.1,
                    color: fg,
                  )
                : Text(
                    label,
                    key: ValueKey(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: fg,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Tombol ikon melingkar berlapis kaca untuk aksi cepat.
class NfGlassIconButton extends StatelessWidget {
  const NfGlassIconButton({
    super.key,
    required this.child,
    required this.onTap,
    this.size = 46,
    this.tooltip,
    this.tintColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;
  final Color? tintColor;

  @override
  Widget build(BuildContext context) {
    final btn = NfPressScale(
      onTap: onTap,
      scale: 0.92,
      child: SizedBox(
        width: size,
        height: size,
        child: NfGlassSurface(
          borderRadius: BorderRadius.circular(99),
          blur: 16,
          tintColor: tintColor,
          shadowOpacity: 0.05,
          child: Center(child: child),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

/// Item konfigurasi Floating Bottom Dock ala kaca iOS 26 / Alan.
class NfDockItem {
  const NfDockItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;
}

/// Tombol segmen kapsul geser (sliding pill) dengan pegas GPU halus tanpa kedipan warna.
class NfSlidingSegment extends StatelessWidget {
  const NfSlidingSegment({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
    this.labels,
    this.accentColor,
    this.height = 42,
    this.fontSize = 12.5,
  });

  final List<String> options;
  final List<String>? labels;
  final String selected;
  final ValueChanged<String> onSelect;
  final Color? accentColor;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawAccent = accentColor ?? (isDark ? NfColors.mint : NfColors.forest);
    final darkPillBg = rawAccent.computeLuminance() < 0.20
        ? Color.lerp(rawAccent, NfColors.mint, 0.52)!
        : rawAccent.withValues(alpha: 0.90);
    final activeTextColor = isDark
        ? (darkPillBg.computeLuminance() > 0.42 ? NfColors.obsidian : Colors.white)
        : rawAccent;
    final rawIdx = options.indexOf(selected);
    final hasSelection = rawIdx >= 0;
    final activeIdx = hasSelection ? rawIdx : 0;

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segW = constraints.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: NfMotion.d(const Duration(milliseconds: 340)),
                curve: NfMotion.spring,
                left: segW * activeIdx,
                top: 0,
                bottom: 0,
                width: segW,
                child: AnimatedOpacity(
                  duration: NfMotion.d(NfMotion.fast),
                  opacity: hasSelection ? 1.0 : 0.0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isDark ? darkPillBg : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: isDark
                          ? null
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.09),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (options[i] != selected) {
                            NfMotion.tap();
                            onSelect(options[i]);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: AnimatedDefaultTextStyle(
                              duration: NfMotion.d(NfMotion.fast),
                              style: TextStyle(
                                fontSize: fontSize,
                                fontWeight: (hasSelection && i == activeIdx)
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: (hasSelection && i == activeIdx)
                                    ? activeTextColor
                                    : (isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight),
                              ),
                              child: Text(
                                labels != null ? labels![i] : options[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Floating Bottom Dock dengan kapsul kaca meluncur & pewarnaan adaptif sesuai mood kategori.
class NfGlassBottomDock extends StatelessWidget {
  const NfGlassBottomDock({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelect,
    this.accentColor,
  });

  final List<NfDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mood = accentColor ?? NfColors.forest;
    final activeFg = isDark ? Color.lerp(mood, Colors.white, 0.58)! : mood;
    final idleFg = isDark
        ? NfColors.inkDark.withValues(alpha: 0.60)
        : NfColors.inkLight.withValues(alpha: 0.52);
    final pillColor = mood.withValues(alpha: isDark ? 0.28 : 0.13);
    final dockTint = isDark
        ? Color.lerp(NfColors.surfaceDark, mood, 0.20)!.withValues(alpha: 0.72)
        : Color.lerp(Colors.white, mood, 0.08)!.withValues(alpha: 0.72);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: NfGlassSurface(
          borderRadius: BorderRadius.circular(32),
          blur: 24,
          padding: const EdgeInsets.all(6),
          tintColor: dockTint,
          borderColor: isDark
              ? mood.withValues(alpha: 0.32)
              : Colors.white.withValues(alpha: 0.88),
          shadowOpacity: 0.12,
          child: SizedBox(
            height: 58,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final segW = constraints.maxWidth / items.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: NfMotion.d(const Duration(milliseconds: 400)),
                      curve: NfMotion.spring,
                      left: segW * currentIndex,
                      top: 0,
                      bottom: 0,
                      width: segW,
                      child: AnimatedContainer(
                        duration: NfMotion.d(NfMotion.medium),
                        decoration: BoxDecoration(
                          color: pillColor,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: isDark
                                ? mood.withValues(alpha: 0.42)
                                : Colors.white.withValues(alpha: 0.90),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(
                            child: NfPressScale(
                              scale: 0.93,
                              onTap: () => onSelect(i),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        AnimatedSwitcher(
                                          duration: NfMotion.d(NfMotion.fast),
                                          child: Icon(
                                            i == currentIndex
                                                ? items[i].activeIcon
                                                : items[i].icon,
                                            key: ValueKey(
                                              '${i}_${i == currentIndex}',
                                            ),
                                            size: 21,
                                            color: i == currentIndex
                                                ? activeFg
                                                : idleFg,
                                          ),
                                        ),
                                        if (items[i].badgeCount > 0)
                                          Positioned(
                                            right: -8,
                                            top: -4,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: mood,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                items[i].badgeCount > 9
                                                    ? '9+'
                                                    : '${items[i].badgeCount}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      items[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: i == currentIndex
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: i == currentIndex
                                            ? activeFg
                                            : idleFg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
