import 'dart:ui';

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';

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
                  color: Colors.black
                      .withValues(alpha: isDark ? shadowOpacity * 3.2 : shadowOpacity),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: borderRadius,
              border: Border.all(color: stroke, width: 1.0),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.12 : 0.45),
                  Colors.white.withValues(alpha: isDark ? 0.02 : 0.08),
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

/// Tombol aksi utama penuh dengan kilau halus & indikator loading terpadu.
class NfPrimaryButton extends StatelessWidget {
  const NfPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgTop = isDark ? NfColors.sage : NfColors.pine;
    final bgBottom = isDark ? NfColors.leaf : NfColors.forest;
    final fg = isDark ? NfColors.obsidian : Colors.white;
    final enabled = onPressed != null && !isLoading;

    return NfPressScale(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        duration: NfMotion.fast,
        opacity: enabled || isLoading ? 1.0 : 0.55,
        child: Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgTop, bgBottom],
            ),
            boxShadow: [
              BoxShadow(
                color: NfColors.forest.withValues(alpha: isDark ? 0.45 : 0.28),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: NfMotion.fast,
            child: isLoading
                ? SizedBox(
                    key: const ValueKey('loading'),
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      valueColor: AlwaysStoppedAnimation<Color>(fg),
                    ),
                  )
                : Text(
                    label,
                    key: ValueKey(label),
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

/// Tombol ikon melingkar berlapis kaca untuk aksi cepat / sosial login.
class NfGlassIconButton extends StatelessWidget {
  const NfGlassIconButton({
    super.key,
    required this.child,
    required this.onTap,
    this.size = 50,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = NfPressScale(
      onTap: onTap,
      scale: 0.92,
      child: SizedBox(
        width: size,
        height: size,
        child: NfGlassSurface(
          borderRadius: BorderRadius.circular(16),
          blur: 14,
          shadowOpacity: 0.05,
          child: Center(child: child),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

/// Item konfigurasi Floating Bottom Dock ala kaca iOS 26 / X.
class NfDockItem {
  const NfDockItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// Floating Bottom Dock dengan kapsul aktif yang meluncur mulus (GPU `AnimatedPositioned`).
class NfGlassBottomDock extends StatelessWidget {
  const NfGlassBottomDock({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<NfDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeFg = isDark ? NfColors.mint : NfColors.forest;
    final idleFg = isDark
        ? NfColors.inkDark.withValues(alpha: 0.62)
        : NfColors.inkLight.withValues(alpha: 0.54);
    final pillColor = isDark
        ? NfColors.mint.withValues(alpha: 0.18)
        : NfColors.forest.withValues(alpha: 0.11);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: NfGlassSurface(
          borderRadius: BorderRadius.circular(32),
          blur: 24,
          padding: const EdgeInsets.all(6),
          tintColor: isDark
              ? NfColors.surfaceDark.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.70),
          shadowOpacity: 0.12,
          child: SizedBox(
            height: 58,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final segW = constraints.maxWidth / items.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 380),
                      curve: NfMotion.spring,
                      left: segW * currentIndex,
                      top: 0,
                      bottom: 0,
                      width: segW,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: pillColor,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: isDark
                                ? NfColors.mint.withValues(alpha: 0.25)
                                : Colors.white.withValues(alpha: 0.85),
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
                              scale: 0.94,
                              onTap: () => onSelect(i),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      i == currentIndex
                                          ? items[i].activeIcon
                                          : items[i].icon,
                                      size: 21,
                                      color:
                                          i == currentIndex ? activeFg : idleFg,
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
