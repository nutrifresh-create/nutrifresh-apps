import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_animations.dart';
import 'nf_fruit_loader.dart';

/// Squircle ikon berwarna pastel ala Grab / NutriFresh Customer.
class StaffSquircleIcon extends StatelessWidget {
  const StaffSquircleIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
    this.iconSize = 20,
    this.radius = 13,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: isDark ? Color.lerp(color, Colors.white, 0.30)! : color,
      ),
    );
  }
}

/// Pill lembut tanpa border hitam kaku — pengganti `ChoiceChip`/`FilterChip` Material bawaan.
class StaffPillChip extends StatelessWidget {
  const StaffPillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.color,
    this.icon,
    this.badge,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;
  final IconData? icon;
  final String? badge;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeTop = Color.lerp(color, Colors.white, 0.12)!;
    final idleBg = isDark ? NfColors.cardDark : Colors.white;
    final idleBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : color.withValues(alpha: 0.16);
    final fg = selected
        ? Colors.white
        : (isDark ? NfColors.inkDark : NfColors.inkLight);

    return NfPressScale(
      onTap: onTap,
      scale: 0.95,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        curve: NfMotion.glide,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 11 : 14,
          vertical: compact ? 7 : 9,
        ),
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [activeTop, color],
                )
              : null,
          color: selected ? null : idleBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? color.withValues(alpha: 0.0) : idleBorder,
            width: 1.1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: isDark ? 0.35 : 0.26),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: compact ? 14.5 : 16,
                color: selected
                    ? Colors.white
                    : (isDark ? Color.lerp(color, Colors.white, 0.35)! : color),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11.5 : 12.2,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                color: fg,
              ),
            ),
            if (badge != null && badge!.isNotEmpty) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.24)
                      : color.withValues(alpha: isDark ? 0.24 : 0.13),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: selected
                        ? Colors.white
                        : (isDark
                            ? Color.lerp(color, Colors.white, 0.35)!
                            : color),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kartu KPI Grab-style berwarna lembut dengan ikon squircle + angka gulir (odometer).
class StaffKpiTile extends StatelessWidget {
  const StaffKpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.priceAmount,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final int? priceAmount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentFg = isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    final body = Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark ? NfColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.24 : 0.16),
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: isDark ? 0.12 : 0.07),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StaffSquircleIcon(
                icon: icon,
                color: color,
                size: 32,
                iconSize: 17,
                radius: 10,
              ),
              const Spacer(),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accentFg.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.8,
              fontWeight: FontWeight.w700,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
          const SizedBox(height: 3),
          if (priceAmount != null)
            NfRollingPrice(
              amount: priceAmount!,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
                color: accentFg,
              ),
            )
          else
            NfRollingText(
              text: value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: accentFg,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return body;
    return NfPressScale(onTap: onTap, child: body);
  }
}

/// Header seksi dengan badge aksen lembut.
class StaffSectionHeader extends StatelessWidget {
  const StaffSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.badge,
    this.color = NfColors.forest,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final String? badge;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (badge != null && badge!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: isDark ? 0.24 : 0.13),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        badge!,
                        style: TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 11.2,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Kartu kosong modern dengan ikon melayang lembut (tidak kaku/statis).
class StaffEmptyCard extends StatefulWidget {
  const StaffEmptyCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color = NfColors.forest,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color color;

  @override
  State<StaffEmptyCard> createState() => _StaffEmptyCardState();
}

class _StaffEmptyCardState extends State<StaffEmptyCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _floatCtrl;

  @override
  void initState() {
    super.initState();
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (!NfMotion.reducedMotion) {
      _floatCtrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _floatCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark
        ? Color.lerp(widget.color, Colors.white, 0.35)!
        : widget.color;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: isDark ? NfColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: widget.color.withValues(alpha: isDark ? 0.20 : 0.14),
        ),
        boxShadow: [
          BoxShadow(
            color: widget.color.withValues(alpha: isDark ? 0.08 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: _floatCtrl,
            builder: (_, child) {
              final dy = math.sin(_floatCtrl.value * math.pi) * -5.0;
              return Transform.translate(offset: Offset(0, dy), child: child);
            },
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: widget.color.withValues(alpha: isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(widget.icon, size: 28, color: fg),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
          ),
          if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.6,
                height: 1.4,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tombol aksi gradien penuh warna dengan skala pegas & loader siluet buah.
class StaffGradientButton extends StatelessWidget {
  const StaffGradientButton({
    super.key,
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.loading = false,
    this.disabled = false,
    this.height = 48,
  });

  final String label;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback? onTap;
  final bool loading;
  final bool disabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isOff = disabled || onTap == null;
    final active = !isOff && !loading;
    return NfPressScale(
      onTap: active ? onTap : null,
      child: AnimatedOpacity(
        duration: NfMotion.d(NfMotion.fast),
        opacity: isOff ? 0.45 : 1.0,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: isOff
                ? null
                : [
                    BoxShadow(
                      color: colors.last.withValues(alpha: 0.30),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Center(
            child: AnimatedSwitcher(
              duration: NfMotion.d(NfMotion.fast),
              child: loading
                  ? const NfFruitMorphLoader(
                      key: ValueKey('btn_load'),
                      size: 22,
                      strokeWidth: 2.0,
                      color: Colors.white,
                    )
                  : Row(
                      key: ValueKey(label),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 18, color: Colors.white),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.2,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kartu berbingkai halus konsisten seluruh layar Staff (pengganti kotak polos).
class StaffCard extends StatelessWidget {
  const StaffCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.tintColor,
    this.borderColor,
    this.radius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? tintColor;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tintColor ?? (isDark ? NfColors.cardDark : Colors.white),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ??
              (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}
