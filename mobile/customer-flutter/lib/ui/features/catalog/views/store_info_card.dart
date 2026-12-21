import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../view_models/shop_view_model.dart';

/// Kartu profil toko & media sosial bergaya grouped menu modern (seragam dengan
/// menu Pengaturan Akun & Aplikasi: header lembut, ikon rounded-14, divider tipis menjorok, chevron).
class NfStoreInfoCard extends StatelessWidget {
  const NfStoreInfoCard({
    super.key,
    required this.shopVm,
    this.compact = false,
  });

  final ShopViewModel shopVm;
  final bool compact;

  bool? _computeIsOpenNow(String hoursText) {
    final m = RegExp(r'(\d{1,2})[.:](\d{2})\s*[-–]\s*(\d{1,2})[.:](\d{2})')
        .firstMatch(hoursText);
    if (m == null) return null;
    final openMin = (int.tryParse(m.group(1)!) ?? 0) * 60 +
        (int.tryParse(m.group(2)!) ?? 0);
    final closeMin = (int.tryParse(m.group(3)!) ?? 0) * 60 +
        (int.tryParse(m.group(4)!) ?? 0);
    final now = DateTime.now();
    final curMin = now.hour * 60 + now.minute;
    if (closeMin <= openMin) return curMin >= openMin || curMin < closeMin;
    return curMin >= openMin && curMin < closeMin;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark
        ? (compact ? NfColors.elevatedDark : NfColors.surfaceDark)
        : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    final br = shopVm.activeBranch;
    final addrText =
        br.address.isNotEmpty ? br.address : shopVm.settings.shopAddress;
    final isMainBr = br.id.toLowerCase() == 'cabang-1';
    final mapsUrl = (isMainBr && shopVm.settings.gmapsUrl.isNotEmpty)
        ? shopVm.settings.gmapsUrl
        : 'https://www.google.com/maps/search/?api=1&query=${br.lat},${br.lng}';
    final rawBranchWa = br.waNumber.replaceAll(RegExp(r'\D'), '');
    final waDigits = rawBranchWa.isNotEmpty
        ? (rawBranchWa.startsWith('0')
            ? '62${rawBranchWa.substring(1)}'
            : (rawBranchWa.startsWith('8') ? '62$rawBranchWa' : rawBranchWa))
        : shopVm.settings.cleanWaDigits;
    final isOpen = _computeIsOpenNow(shopVm.settings.shopHours);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: NfColors.forest.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: hairline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header strip lembut bernuansa botanical (senada dengan kartu profil akun).
          Container(
            padding: EdgeInsets.fromLTRB(
              compact ? 14 : 16,
              compact ? 12 : 14,
              compact ? 14 : 16,
              compact ? 12 : 14,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        NfColors.forest.withValues(alpha: 0.42),
                        cardBg,
                      ]
                    : [
                        const Color(0xFFEDF7EF),
                        Colors.white,
                      ],
              ),
              border: Border(bottom: BorderSide(color: hairline)),
            ),
            child: Row(
              children: [
                Container(
                  width: compact ? 42 : 46,
                  height: compact ? 42 : 46,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark ? Colors.white12 : NfColors.hairlineLight,
                    ),
                  ),
                  padding: const EdgeInsets.all(5),
                  child:
                      Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Flexible(
                            child: Text(
                              'NutriFresh',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          if (isOpen != null) ...[
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (isOpen
                                        ? const Color(0xFF16A34A)
                                        : NfColors.amber)
                                    .withValues(alpha: isDark ? 0.24 : 0.13),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: isOpen
                                          ? const Color(0xFF16A34A)
                                          : NfColors.amber,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isOpen ? 'Buka' : 'Tutup',
                                    style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w800,
                                      color: isOpen
                                          ? (isDark
                                              ? const Color(0xFF86EFAC)
                                              : const Color(0xFF15803D))
                                          : (isDark
                                              ? const Color(0xFFFCD34D)
                                              : const Color(0xFFB45309)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        br.shortName.isNotEmpty
                            ? br.shortName
                            : 'Buah segar, jus alami & parsel harian',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.6,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Daftar info toko bergaya grouped menu (seragam dengan Member -> Pengaturan).
          _StoreMenuTile(
            icon: Icons.location_on_rounded,
            iconColor: const Color(0xFF16A34A),
            title: 'Lokasi & Petunjuk Arah',
            subtitle: addrText,
            isDark: isDark,
            compact: compact,
            maxSubtitleLines: 2,
            onTap: () {
              NfMotion.tap();
              nfOpenExternalUrl(context, mapsUrl);
            },
          ),
          Divider(
            height: 1,
            indent: compact ? 64 : 70,
            endIndent: compact ? 14 : 16,
            color: hairline,
          ),
          _StoreMenuTile(
            icon: Icons.schedule_rounded,
            iconColor: const Color(0xFFD97706),
            title: 'Jam Operasional',
            subtitle: shopVm.settings.shopHours,
            isDark: isDark,
            compact: compact,
          ),
          if (!compact && waDigits.isNotEmpty) ...[
            Divider(height: 1, indent: 70, endIndent: 16, color: hairline),
            _StoreMenuTile(
              icon: Icons.chat_rounded,
              iconColor: const Color(0xFF0D9488),
              title: 'WhatsApp Toko',
              subtitle: 'Tanya stok buah musiman atau bantuan pesanan',
              isDark: isDark,
              compact: compact,
              onTap: () {
                NfMotion.tap();
                nfOpenExternalUrl(
                  context,
                  'https://wa.me/$waDigits?text=${Uri.encodeComponent('Halo NutriFresh (${br.shortName}), saya ingin bertanya seputar buah & pesanan.')}',
                );
              },
            ),
          ],
          Divider(height: 1, color: hairline),

          // Baris media sosial ringkas di bagian bawah kartu.
          Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 14 : 16,
              compact ? 10 : 12,
              compact ? 14 : 16,
              compact ? 12 : 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'IKUTI KAMI',
                  style: TextStyle(
                    fontSize: 10.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _SocialChipTile(
                        icon: Icons.camera_alt_rounded,
                        iconColor: const Color(0xFFE1306C),
                        label: 'Instagram',
                        handle: '@nutrifresh.id',
                        isDark: isDark,
                        onTap: () {
                          NfMotion.tap();
                          nfOpenExternalUrl(
                            context,
                            'https://instagram.com/nutrifresh.id',
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SocialChipTile(
                        icon: Icons.music_note_rounded,
                        iconColor: isDark ? NfColors.mint : NfColors.inkLight,
                        label: 'TikTok',
                        handle: '@nutri.fresh.id',
                        isDark: isDark,
                        onTap: () {
                          NfMotion.tap();
                          nfOpenExternalUrl(
                            context,
                            'https://www.tiktok.com/@nutri.fresh.id',
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _StoreMenuTile extends StatelessWidget {
  const _StoreMenuTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.isDark,
    required this.compact,
    this.maxSubtitleLines = 1,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool isDark;
  final bool compact;
  final int maxSubtitleLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 38.0 : 42.0;
    final fg = isDark ? Color.lerp(iconColor, Colors.white, 0.25) : iconColor;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    final tile = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 16,
        vertical: compact ? 10 : 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: isDark ? 0.20 : 0.11),
              borderRadius: BorderRadius.circular(compact ? 12 : 14),
            ),
            child: Icon(icon, size: compact ? 19 : 21, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: compact ? 13.0 : 13.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: maxSubtitleLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11.2 : 11.8,
                    height: 1.32,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: muted),
          ],
        ],
      ),
    );

    if (onTap == null) return tile;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: tile),
    );
  }
}

class _SocialChipTile extends StatelessWidget {
  const _SocialChipTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.handle,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String handle;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF4F8F4);
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: hairline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.0, color: muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.north_east_rounded, size: 13, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
