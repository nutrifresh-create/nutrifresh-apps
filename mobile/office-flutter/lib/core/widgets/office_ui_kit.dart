import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../motion/nf_motion.dart';
import '../services/nf_file_share.dart';
import '../theme/nutrifresh_theme.dart';
import 'nf_fruit_loader.dart';

/// Squircle ikon berwarna pastel seragam Customer / Staff / POS / Office.
class OfficeSquircleIcon extends StatelessWidget {
  const OfficeSquircleIcon({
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
        color: color.withValues(alpha: isDark ? 0.24 : 0.13),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: isDark ? Color.lerp(color, Colors.white, 0.32) : color,
      ),
    );
  }
}

/// Kartu modern dengan bayangan lembut (tanpa kotak border kaku).
class OfficeCard extends StatelessWidget {
  const OfficeCard({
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

/// Header seksi dengan bilah aksen vertikal, subjudul, dan badge opsional.
class OfficeSectionHeader extends StatelessWidget {
  const OfficeSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.badge,
    this.color = const Color(0xFF0F766E),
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
    return Row(
      children: [
        Container(
          width: 4,
          height: subtitle != null ? 30 : 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(width: 10),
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
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                  ),
                  if (badge != null && badge!.isNotEmpty) ...[
                    const SizedBox(width: 7),
                    OfficeStatusBadge(label: badge!, color: color, compact: true),
                  ],
                ],
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.4, color: muted, height: 1.3),
                ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Chip pil interaktif bertaktil spring.
class OfficePillChip extends StatelessWidget {
  const OfficePillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color = const Color(0xFF0F766E),
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? color
        : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white);
    final fg = selected
        ? Colors.white
        : (isDark ? NfColors.inkDark : NfColors.inkLight);
    return NfPressScale(
      scale: 0.94,
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(const Duration(milliseconds: 220)),
        curve: NfMotion.glide,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 11 : 14,
          vertical: compact ? 6.5 : 8.5,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? color
                : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.07)),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.28),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 13.5 : 15, color: fg),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: compact ? 11.4 : 12.2,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lencana status pastel rapi.
class OfficeStatusBadge extends StatelessWidget {
  const OfficeStatusBadge({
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

/// Tombol gradien primer dengan loader buah (bukan CircularProgressIndicator).
class OfficeGradientButton extends StatelessWidget {
  const OfficeGradientButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.colors = const [Color(0xFF0F766E), Color(0xFF15803D)],
    this.loading = false,
    this.disabled = false,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final List<Color> colors;
  final bool loading;
  final bool disabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final off = disabled || loading || onTap == null;
    return NfPressScale(
      onTap: off ? null : onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(const Duration(milliseconds: 220)),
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
              ? (isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08))
              : null,
          borderRadius: BorderRadius.circular(16),
          boxShadow: off
              ? null
              : [
                  BoxShadow(
                    color: colors.first.withValues(alpha: 0.30),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Center(
          child: loading
              ? const NfFruitMorphLoader(size: 22, color: Colors.white)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: 18,
                        color: off
                            ? (isDark ? NfColors.mutedDark : NfColors.mutedLight)
                            : Colors.white,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: off
                              ? (isDark ? NfColors.mutedDark : NfColors.mutedLight)
                              : Colors.white,
                          fontSize: 13.4,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Bilah rasio / visual mini-bar modern untuk komposisi Omset, Beban, Susut & Cabang.
class OfficeRatioBar extends StatelessWidget {
  const OfficeRatioBar({
    super.key,
    required this.segments,
    this.height = 9,
  });

  final List<({double weight, Color color})> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = segments.fold<double>(0, (s, e) => s + (e.weight > 0 ? e.weight : 0));
    if (total <= 0) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(99),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final seg in segments)
              if (seg.weight > 0)
                Expanded(
                  flex: (seg.weight / total * 1000).round().clamp(1, 1000),
                  child: Container(color: seg.color),
                ),
          ],
        ),
      ),
    );
  }
}

/// Kartu kosong ramah.
class OfficeEmptyCard extends StatelessWidget {
  const OfficeEmptyCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.color = const Color(0xFF0F766E),
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return OfficeCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OfficeSquircleIcon(icon: icon, color: color, size: 52, iconSize: 26, radius: 16),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: muted, height: 1.4),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            OfficePillChip(label: actionLabel!, selected: true, color: color, onTap: onAction!),
          ],
        ],
      ),
    );
  }
}

/// Toast mengambang modern NutriFresh Office.
class OfficeToast {
  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    bool isWarning = false,
    bool? isSuccess,
  }) {
    NfToast.show(
      context,
      message,
      isError: isError,
      isWarning: isWarning,
      isSuccess: isSuccess ?? (!isError && !isWarning),
      duration: Duration(milliseconds: isError ? 3800 : 2600),
    );
  }
}

/// Sheet konfirmasi modern seragam (tanpa dialog kaku).
Future<bool> showOfficeConfirmSheet(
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
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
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
            Center(child: OfficeSquircleIcon(icon: icon, color: color, size: 52, iconSize: 26)),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.6, color: muted, height: 1.45)),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(cancelLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: OfficeGradientButton(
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

/// Sheet input 1 baris / alasan wajib (mis. alasan VOID Buku Kas / Aset).
Future<String?> showOfficeInputSheet(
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
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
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
                OfficeSquircleIcon(icon: icon, color: color, size: 42, iconSize: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 16.2, fontWeight: FontWeight.w900)),
                      if (subtitle.isNotEmpty)
                        Text(subtitle, style: TextStyle(fontSize: 11.8, color: muted, height: 1.35)),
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
              decoration: InputDecoration(labelText: labelText, hintText: hintText),
            ),
            const SizedBox(height: 16),
            OfficeGradientButton(
              label: confirmLabel,
              icon: Icons.check_rounded,
              colors: [color, Color.lerp(color, Colors.black, 0.14)!],
              onTap: () {
                if (requiredValue && ctrl.text.trim().isEmpty) {
                  OfficeToast.show(ctx, 'Isian ini wajib diisi.', isWarning: true);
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

/// Sheet konfirmasi unduhan langsung ke folder `Download/NutriFresh` + tombol Buka File & Bagikan.
Future<void> showOfficeDownloadSuccessSheet(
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
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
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
              child: OfficeSquircleIcon(
                icon: Icons.download_done_rounded,
                color: Color(0xFF15803D),
                size: 54,
                iconSize: 28,
              ),
            ),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17.2, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
              file.savedDirectly
                  ? 'Tersimpan permanen di penyimpanan perangkat Anda (File Manager → Download).'
                  : 'Berkas siap dibuka atau dibagikan ke aplikasi lain.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            OfficeCard(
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
                      OfficeStatusBadge(label: file.formattedSize, color: const Color(0xFF0F766E), compact: true),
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
                  child: OfficeGradientButton(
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
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (!opened && context.mounted) {
                        OfficeToast.show(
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
