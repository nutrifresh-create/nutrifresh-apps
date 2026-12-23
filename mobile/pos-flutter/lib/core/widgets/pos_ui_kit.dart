import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../services/nf_file_share.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_animations.dart';
import 'nf_fruit_loader.dart';

/// Squircle ikon berwarna pastel ala Grab / NutriFresh Customer & Staff.
class PosSquircleIcon extends StatelessWidget {
  const PosSquircleIcon({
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

/// Pill lembut tanpa border hitam kaku — pengganti total ChoiceChip/FilterChip Material.
class PosPillChip extends StatelessWidget {
  const PosPillChip({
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
                size: compact ? 14 : 16,
                color: selected
                    ? Colors.white
                    : (isDark ? Color.lerp(color, Colors.white, 0.28)! : color),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: compact ? 11.8 : 12.6,
                fontWeight: FontWeight.w800,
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
                      : color.withValues(alpha: isDark ? 0.24 : 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: selected
                        ? Colors.white
                        : (isDark ? Color.lerp(color, Colors.white, 0.30)! : color),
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

/// Kartu KPI Grab-Style dengan squircle ikon berwarna + odometer angka.
class PosKpiTile extends StatelessWidget {
  const PosKpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.priceAmount,
    this.subtitle,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final int? priceAmount;
  final String? subtitle;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? Color.lerp(NfColors.cardDark, color, 0.12)!
        : Color.lerp(Colors.white, color, 0.05)!;
    final border = color.withValues(alpha: isDark ? 0.28 : 0.18);
    final accentFg = isDark ? Color.lerp(color, Colors.white, 0.38)! : color;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    final card = Container(
      padding: EdgeInsets.all(compact ? 11 : 13),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: isDark ? 0.14 : 0.07),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (compact) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                PosSquircleIcon(
                  icon: icon,
                  color: color,
                  size: 30,
                  iconSize: 15,
                  radius: 10,
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: priceAmount != null
                        ? NfRollingPrice(
                            amount: priceAmount!,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: accentFg,
                            ),
                          )
                        : NfRollingText(
                            text: value,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: accentFg,
                            ),
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.8,
                fontWeight: FontWeight.w900,
              ),
            ),
          ] else ...[
            Row(
              children: [
                PosSquircleIcon(
                  icon: icon,
                  color: color,
                  size: 32,
                  iconSize: 16,
                  radius: 10,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (priceAmount != null)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: NfRollingPrice(
                  amount: priceAmount!,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: accentFg,
                  ),
                ),
              )
            else
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: NfRollingText(
                  text: value,
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w900,
                    color: accentFg,
                  ),
                ),
              ),
          ],
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.3, color: muted, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return card;
    return NfPressScale(onTap: onTap, child: card);
  }
}

/// Header seksi rapi dengan bar aksen vertikal.
class PosSectionHeader extends StatelessWidget {
  const PosSectionHeader({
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
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final fg = isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Row(
      children: [
        Container(
          width: 4,
          height: subtitle != null ? 30 : 18,
          decoration: BoxDecoration(
            color: fg,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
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
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: isDark ? 0.24 : 0.13),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        badge!,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Empty state hangat dengan ikon mengapung halus.
class PosEmptyCard extends StatefulWidget {
  const PosEmptyCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color = NfColors.forest,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color color;
  final Widget? action;

  @override
  State<PosEmptyCard> createState() => _PosEmptyCardState();
}

class _PosEmptyCardState extends State<PosEmptyCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (!NfMotion.reducedMotion) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bg = isDark ? NfColors.cardDark : Colors.white;
    final border = widget.color.withValues(alpha: isDark ? 0.22 : 0.14);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: widget.color.withValues(alpha: isDark ? 0.10 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _ctrl,
            builder: (_, child) {
              final dy = NfMotion.reducedMotion
                  ? 0.0
                  : math.sin(_ctrl.value * math.pi) * -5.0;
              return Transform.translate(offset: Offset(0, dy), child: child);
            },
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    widget.color.withValues(alpha: isDark ? 0.28 : 0.16),
                    widget.color.withValues(alpha: isDark ? 0.14 : 0.07),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                widget.icon,
                size: 30,
                color: isDark
                    ? Color.lerp(widget.color, Colors.white, 0.35)!
                    : widget.color,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
          ),
          if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: muted, height: 1.4),
            ),
          ],
          if (widget.action != null) ...[
            const SizedBox(height: 14),
            widget.action!,
          ],
        ],
      ),
    );
  }
}

/// Tombol utama bergradien cerah dengan NfPressScale + NfFruitMorphLoader.
class PosGradientButton extends StatelessWidget {
  const PosGradientButton({
    super.key,
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.loading = false,
    this.disabled = false,
    this.height = 50,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final off = disabled || loading || onTap == null;
    final mainColor = colors.first;
    return NfPressScale(
      onTap: off ? null : onTap,
      scale: 0.97,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: off
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
          color: off
              ? (isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE5EAE6))
              : null,
          borderRadius: BorderRadius.circular(16),
          boxShadow: off
              ? null
              : [
                  BoxShadow(
                    color: mainColor.withValues(alpha: isDark ? 0.34 : 0.28),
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
                    key: ValueKey('pos_btn_load'),
                    size: 22,
                    strokeWidth: 2.0,
                    color: Colors.white,
                  )
                : Row(
                    key: ValueKey('pos_btn_lbl_$label'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: off
                            ? (isDark ? NfColors.mutedDark : NfColors.mutedLight)
                            : Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: off
                                ? (isDark ? NfColors.mutedDark : NfColors.mutedLight)
                                : Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Kartu bersih dengan bayangan lembut (pengganti kotak border keras).
class PosCard extends StatelessWidget {
  const PosCard({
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
    final bg = tintColor ?? (isDark ? NfColors.cardDark : Colors.white);
    final bdr = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.055));
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: bdr),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Lencana status pastel rapi.
class PosStatusBadge extends StatelessWidget {
  const PosStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.compact = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(color, Colors.white, 0.36)! : color;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 2.5 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 11 : 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 9.8 : 11,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Toast mengambang modern NutriFresh POS — selalu tampil di atas modal bottom sheet (`rootOverlay: true`).
class PosToast {
  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    bool isWarning = false,
  }) {
    NfToast.show(
      context,
      message,
      isError: isError,
      isWarning: isWarning,
      isSuccess: !isError && !isWarning,
      duration: Duration(milliseconds: isError ? 3800 : 2500),
    );
  }
}

/// Keypad numerik taktil untuk PIN Terminal Kasir & PIN Owner.
class PosNumericKeypad extends StatelessWidget {
  const PosNumericKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    this.accentColor = const Color(0xFF0F766E),
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : accentColor.withValues(alpha: 0.07);
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['C', '0', '⌫'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: NfPressScale(
                      scale: 0.92,
                      onTap: () {
                        NfMotion.tap();
                        final k = row[i];
                        if (k == 'C') {
                          onClear();
                        } else if (k == '⌫') {
                          onBackspace();
                        } else {
                          onDigit(k);
                        }
                      },
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          color: row[i] == 'C'
                              ? NfColors.danger.withValues(alpha: isDark ? 0.18 : 0.10)
                              : keyBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Center(
                          child: row[i] == '⌫'
                              ? Icon(
                                  Icons.backspace_outlined,
                                  size: 20,
                                  color: isDark ? NfColors.inkDark : NfColors.inkLight,
                                )
                              : Text(
                                  row[i],
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                    color: row[i] == 'C'
                                        ? NfColors.danger
                                        : (isDark ? NfColors.inkDark : NfColors.inkLight),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Sheet konfirmasi modern seragam (pengganti AlertDialog kaku di seluruh aplikasi POS).
Future<bool> showPosConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Ya, Lanjutkan',
  String cancelLabel = 'Batal',
  IconData icon = Icons.help_outline_rounded,
  Color color = NfColors.danger,
}) async {
  final res = await NfMotion.showSmoothSheet<bool>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: PosSquircleIcon(
                icon: icon,
                color: color,
                size: 52,
                iconSize: 26,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.8, color: muted, height: 1.45),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(cancelLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: PosGradientButton(
                    label: confirmLabel,
                    icon: icon,
                    colors: [color, Color.lerp(color, Colors.black, 0.14)!],
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return res == true;
}

/// Sheet input 1 baris / alasan modern (pengganti AlertDialog input kaku).
Future<String?> showPosInputSheet(
  BuildContext context, {
  required String title,
  String subtitle = '',
  required String labelText,
  String hintText = '',
  String initialValue = '',
  String confirmLabel = 'Simpan',
  IconData icon = Icons.edit_note_rounded,
  Color color = const Color(0xFF0F766E),
  int maxLines = 1,
  bool requiredValue = false,
}) async {
  final ctrl = TextEditingController(text: initialValue);
  final res = await NfMotion.showSmoothSheet<String?>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                PosSquircleIcon(icon: icon, color: color, size: 42, iconSize: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontSize: 16.2, fontWeight: FontWeight.w900),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 11.8, color: muted, height: 1.35),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: maxLines,
              textInputAction: maxLines == 1 ? TextInputAction.done : TextInputAction.newline,
              onSubmitted: maxLines == 1
                  ? (v) {
                      if (requiredValue && v.trim().isEmpty) {
                        PosToast.show(ctx, 'Isian ini wajib diisi.', isWarning: true);
                        return;
                      }
                      Navigator.of(ctx).pop(v.trim());
                    }
                  : null,
              decoration: InputDecoration(
                labelText: labelText,
                hintText: hintText,
              ),
            ),
            const SizedBox(height: 16),
            PosGradientButton(
              label: confirmLabel,
              icon: Icons.check_rounded,
              colors: [color, Color.lerp(color, Colors.black, 0.14)!],
              onTap: () {
                if (requiredValue && ctrl.text.trim().isEmpty) {
                  PosToast.show(ctx, 'Isian ini wajib diisi.', isWarning: true);
                  return;
                }
                Navigator.of(ctx).pop(ctrl.text.trim());
              },
            ),
          ],
        ),
      );
    },
  );
  ctrl.dispose();
  return res;
}

/// Sheet konfirmasi setelah berkas berhasil diunduh langsung ke folder `Download/NutriFresh`
/// dengan tombol cepat **Buka File** dan **Bagikan** (opsional ke WA / Drive / Gmail).
Future<void> showPosDownloadSuccessSheet(
  BuildContext context, {
  required NfDownloadedFile file,
  required Uint8List bytes,
  required String shareText,
  String title = 'File Berhasil Diunduh!',
}) async {
  await NfMotion.showSmoothSheet<void>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
      final canOpen = file.savedDirectly && file.nativeUri.isNotEmpty;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Center(
              child: PosSquircleIcon(
                icon: Icons.download_done_rounded,
                color: Color(0xFF15803D),
                size: 54,
                iconSize: 28,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17.2, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              file.savedDirectly
                  ? 'Tersimpan permanen di penyimpanan HP Anda (bisa dilihat lewat File Manager → Download).'
                  : 'Berkas siap dibuka atau dibagikan ke aplikasi lain.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            PosCard(
              padding: const EdgeInsets.all(12),
              radius: 16,
              tintColor: const Color(0xFF15803D).withValues(alpha: isDark ? 0.16 : 0.07),
              borderColor: const Color(0xFF15803D).withValues(alpha: 0.28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.insert_drive_file_rounded, size: 18, color: Color(0xFF15803D)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          file.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                        ),
                      ),
                      const SizedBox(width: 6),
                      PosStatusBadge(
                        label: file.formattedSize,
                        color: const Color(0xFF0F766E),
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.folder_rounded, size: 14, color: muted),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          file.displayPath,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await nfShareDocumentBytes(
                        bytes,
                        fileName: file.fileName,
                        mimeType: file.mimeType,
                        text: shareText,
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: const Color(0xFF0F766E),
                      side: BorderSide(color: const Color(0xFF0F766E).withValues(alpha: 0.45)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Bagikan', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: PosGradientButton(
                    label: canOpen ? 'Buka File' : 'Selesai',
                    icon: canOpen ? Icons.open_in_new_rounded : Icons.check_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 48,
                    onTap: () async {
                      if (!canOpen) {
                        Navigator.of(ctx).pop();
                        return;
                      }
                      final opened = await nfOpenDownloadedFile(file);
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                      }
                      if (!opened && context.mounted) {
                        PosToast.show(
                          context,
                          'Tersimpan di ${file.displayPath}. Pasang Excel/Google Sheets untuk membuka atau ketuk Bagikan.',
                          isWarning: true,
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
