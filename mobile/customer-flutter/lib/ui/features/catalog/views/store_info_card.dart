import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../view_models/shop_view_model.dart';

/// Kartu informasi toko & media sosial (dipindahkan dari footer Beranda
/// ke Tab Member & Pengaturan agar tampilan katalog lebih bersih seperti aplikasi modern).
class NfStoreInfoCard extends StatelessWidget {
  const NfStoreInfoCard({
    super.key,
    required this.shopVm,
    this.compact = false,
  });

  final ShopViewModel shopVm;
  final bool compact;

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
    final addrText = br.address.isNotEmpty
        ? br.address
        : shopVm.settings.shopAddress;
    final mapsUrl = shopVm.settings.gmapsUrl.isNotEmpty
        ? shopVm.settings.gmapsUrl
        : 'https://www.google.com/maps/search/?api=1&query=${br.lat},${br.lng}';
    final waDigits = shopVm.settings.cleanWaDigits;

    return Container(
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: compact ? 42 : 48,
                height: compact ? 42 : 48,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: NfColors.hairlineLight),
                ),
                padding: const EdgeInsets.all(5),
                child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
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
                            ),
                          ),
                        ),
                        if (br.shortName.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: NfColors.leaf.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              br.shortName,
                              style: TextStyle(
                                fontSize: 9.8,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Buah segar, jus alami & parsel pilihan setiap hari.',
                      style: TextStyle(
                        fontSize: 11.4,
                        height: 1.32,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _InfoTile(
            icon: Icons.location_on_rounded,
            iconColor: NfColors.forest,
            title: 'Lokasi Toko • Buka Maps',
            subtitle: addrText,
            isDark: isDark,
            onTap: () {
              NfMotion.tap();
              launchUrl(
                Uri.parse(mapsUrl),
                mode: LaunchMode.externalApplication,
              );
            },
          ),
          const Divider(height: 16),
          _InfoTile(
            icon: Icons.schedule_rounded,
            iconColor: const Color(0xFFB45309),
            title: 'Jam Buka Operasional',
            subtitle: shopVm.settings.shopHours,
            isDark: isDark,
          ),
          if (!compact && waDigits.isNotEmpty) ...[
            const Divider(height: 16),
            _InfoTile(
              icon: Icons.chat_rounded,
              iconColor: const Color(0xFF15803D),
              title: 'WhatsApp Toko',
              subtitle: 'Tanya stok, buah musiman, atau bantuan pesanan',
              isDark: isDark,
              onTap: () {
                NfMotion.tap();
                launchUrl(
                  Uri.parse(
                    'https://wa.me/$waDigits?text=${Uri.encodeComponent('Halo NutriFresh, saya ingin bertanya seputar buah & pesanan.')}',
                  ),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'IKUTI KAMI',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: muted,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SocialButton(
                  icon: Icons.camera_alt_outlined,
                  iconColor: const Color(0xFFE1306C),
                  label: 'Instagram',
                  handle: '@nutrifresh.id',
                  isDark: isDark,
                  onTap: () {
                    NfMotion.tap();
                    launchUrl(
                      Uri.parse('https://instagram.com/nutrifresh.id'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SocialButton(
                  icon: Icons.music_note_rounded,
                  iconColor: isDark ? NfColors.mint : NfColors.forest,
                  label: 'TikTok',
                  handle: '@nutri.fresh.id',
                  isDark: isDark,
                  onTap: () {
                    NfMotion.tap();
                    launchUrl(
                      Uri.parse('https://www.tiktok.com/@nutri.fresh.id'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.isDark,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: isDark ? 0.22 : 0.11),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 16.5,
            color: isDark ? Color.lerp(iconColor, Colors.white, 0.35) : iconColor,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.2,
                  height: 1.35,
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                ),
              ),
            ],
          ),
        ),
        if (onTap != null)
          Icon(
            Icons.open_in_new_rounded,
            size: 15,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
      ],
    );

    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      ),
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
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
        ? NfColors.surfaceDark
        : const Color(0xFFF6F8F5);
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: iconColor),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.8,
                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
