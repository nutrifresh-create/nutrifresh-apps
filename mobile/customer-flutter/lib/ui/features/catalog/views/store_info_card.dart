import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../view_models/shop_view_model.dart';

/// Kartu profil toko & media sosial bergaya **Kartu Member** (gradien botani
/// pekat, teks putih kontras tinggi, panel info frosted, dan chip sosmed) agar
/// langsung menonjol di halaman Member maupun Pengaturan Aplikasi.
class NfStoreInfoCard extends StatelessWidget {
  const NfStoreInfoCard({
    super.key,
    required this.shopVm,
    this.compact = false,
    this.accentColor,
  });

  final ShopViewModel shopVm;
  final bool compact;
  final Color? accentColor;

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
    final solidAccent = accentColor ?? NfColors.emerald;
    final gradEnd = Color.lerp(solidAccent, NfColors.obsidian, 0.46)!;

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

    return AnimatedContainer(
      duration: NfMotion.d(const Duration(milliseconds: 900)),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [solidAccent, gradEnd],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: solidAccent.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Kilau lembut di sudut kanan atas (senada Kartu Member)
            Positioned(
              top: -36,
              right: -28,
              child: IgnorePointer(
                child: Container(
                  width: 132,
                  height: 132,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 14 : 16,
                compact ? 13 : 15,
                compact ? 14 : 16,
                compact ? 13 : 15,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Baris Header Toko (Logo, Nama, Status Buka, Nama Gerai)
                  Row(
                    children: [
                      Container(
                        width: compact ? 44 : 48,
                        height: compact ? 44 : 48,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(5),
                        child: Image.asset(
                          'assets/images/logo.png',
                          fit: BoxFit.contain,
                        ),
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
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                if (isOpen != null) ...[
                                  const SizedBox(width: 7),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isOpen
                                          ? const Color(0xFFBEF264)
                                          : const Color(0xFFFBBF24),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 5.5,
                                          height: 5.5,
                                          decoration: BoxDecoration(
                                            color: isOpen
                                                ? const Color(0xFF14532D)
                                                : const Color(0xFF78350F),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          isOpen ? 'BUKA' : 'TUTUP',
                                          style: TextStyle(
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.3,
                                            color: isOpen
                                                ? const Color(0xFF14532D)
                                                : const Color(0xFF3B2A00),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2.5),
                            Text(
                              br.shortName.isNotEmpty
                                  ? br.shortName
                                  : 'Buah segar, jus alami & parsel harian',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withValues(alpha: 0.86),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Panel frosted berisi Lokasi, Jam Operasional & WA (senada panel poin Kartu Member)
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Column(
                        children: [
                          _StoreGlassRow(
                            icon: Icons.location_on_rounded,
                            iconTint: const Color(0xFFBEF264),
                            title: 'Lokasi & Petunjuk Arah',
                            subtitle: addrText,
                            compact: compact,
                            maxSubtitleLines: 2,
                            onTap: () {
                              NfMotion.tap();
                              nfOpenExternalUrl(context, mapsUrl);
                            },
                          ),
                          Divider(
                            height: 1,
                            indent: compact ? 54 : 58,
                            endIndent: 12,
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                          _StoreGlassRow(
                            icon: Icons.schedule_rounded,
                            iconTint: const Color(0xFFFDE047),
                            title: 'Jam Operasional',
                            subtitle: shopVm.settings.shopHours,
                            compact: compact,
                          ),
                          if (!compact && waDigits.isNotEmpty) ...[
                            Divider(
                              height: 1,
                              indent: 58,
                              endIndent: 12,
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                            _StoreGlassRow(
                              icon: Icons.chat_rounded,
                              iconTint: const Color(0xFF86EFAC),
                              title: 'WhatsApp Toko',
                              subtitle:
                                  'Tanya stok buah musiman atau bantuan pesanan',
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
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 11),
                  Text(
                    'IKUTI KAMI',
                    style: TextStyle(
                      fontSize: 9.8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: _SocialGlassChip(
                          icon: Icons.camera_alt_rounded,
                          badgeColor: const Color(0xFFF472B6),
                          label: 'Instagram',
                          handle: '@nutrifresh.id',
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
                        child: _SocialGlassChip(
                          icon: Icons.music_note_rounded,
                          badgeColor: const Color(0xFF67E8F9),
                          label: 'TikTok',
                          handle: '@nutri.fresh.id',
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

class _StoreGlassRow extends StatelessWidget {
  const _StoreGlassRow({
    required this.icon,
    required this.iconTint,
    required this.title,
    required this.subtitle,
    required this.compact,
    this.maxSubtitleLines = 1,
    this.onTap,
  });

  final IconData icon;
  final Color iconTint;
  final String title;
  final String subtitle;
  final bool compact;
  final int maxSubtitleLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 34.0 : 38.0;
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 11 : 12,
        vertical: compact ? 9 : 10.5,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(compact ? 11 : 12),
            ),
            child: Icon(icon, size: compact ? 18 : 19, color: iconTint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 12.6 : 13.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  maxLines: maxSubtitleLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.80),
                    fontSize: compact ? 11.0 : 11.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: Colors.white.withValues(alpha: 0.78),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return row;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.white.withValues(alpha: 0.12),
        highlightColor: Colors.white.withValues(alpha: 0.08),
        child: row,
      ),
    );
  }
}

class _SocialGlassChip extends StatelessWidget {
  const _SocialGlassChip({
    required this.icon,
    required this.badgeColor,
    required this.label,
    required this.handle,
    required this.onTap,
  });

  final IconData icon;
  final Color badgeColor;
  final String label;
  final String handle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.13),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: Colors.white.withValues(alpha: 0.14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 15, color: badgeColor),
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
                        color: Colors.white,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 9.8,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.north_east_rounded,
                size: 13,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
