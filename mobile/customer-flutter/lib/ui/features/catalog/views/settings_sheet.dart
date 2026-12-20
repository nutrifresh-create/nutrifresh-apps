import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';

/// Modal Pengaturan & Perizinan Aplikasi (bisa diakses Tamu maupun Member — selaras `#catalogSettingsModal` web).
/// Mencakup:
/// - Pilihan Tema (`Natural` / `Gelap`), toggle **Kurangi Gerakan**.
/// - Alamat Utama cepat + Cabang Aktif.
/// - **Pusat Perizinan Aplikasi** (`Notifikasi`, `Lokasi GPS`, `Kamera`, `Galeri Foto`) menggunakan `permission_handler`.
/// - Segarkan katalog, Chat CS WhatsApp, & Lokasi Toko di Google Maps.
class CatalogSettingsSheet extends StatefulWidget {
  const CatalogSettingsSheet({
    super.key,
    required this.shopVm,
    required this.onToggleTheme,
    required this.memberPhone,
    this.onRequestRelogin,
  });

  final ShopViewModel shopVm;
  final VoidCallback onToggleTheme;
  final String memberPhone;
  final VoidCallback? onRequestRelogin;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    required VoidCallback onToggleTheme,
    String memberPhone = '',
    VoidCallback? onRequestRelogin,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => CatalogSettingsSheet(
        shopVm: shopVm,
        onToggleTheme: onToggleTheme,
        memberPhone: memberPhone,
        onRequestRelogin: onRequestRelogin,
      ),
    );
  }

  @override
  State<CatalogSettingsSheet> createState() => _CatalogSettingsSheetState();
}

class _CatalogSettingsSheetState extends State<CatalogSettingsSheet> {
  Map<Permission, PermissionStatus> _statuses = {};
  bool _refreshing = false;

  static const _tracked = <Permission>[
    Permission.notification,
    Permission.locationWhenInUse,
    Permission.camera,
    Permission.photos,
  ];

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    final next = <Permission, PermissionStatus>{};
    for (final p in _tracked) {
      try {
        next[p] = await p.status;
      } catch (_) {}
    }
    if (mounted) setState(() => _statuses = next);
  }

  Future<void> _requestPermission(Permission p) async {
    NfMotion.tap();
    try {
      final res = await p.request();
      if (res.isPermanentlyDenied) {
        await openAppSettings();
      }
      await _loadPermissions();
    } catch (_) {
      await openAppSettings();
    }
  }

  String _permLabel(PermissionStatus? st) {
    if (st == null) return 'Cek...';
    if (st.isGranted || st.isLimited) return 'Aktif';
    if (st.isPermanentlyDenied) return 'Buka Pengaturan';
    return 'Izinkan';
  }

  Color _permColor(PermissionStatus? st) {
    if (st != null && (st.isGranted || st.isLimited)) return NfColors.leaf;
    return NfColors.amber;
  }

  Future<void> _openWa() async {
    final uri = Uri.parse(
      'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent('Halo NutriFresh, saya butuh bantuan dari aplikasi.')}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openMaps() async {
    final br = widget.shopVm.activeBranch;
    final rawUrl = widget.shopVm.settings.gmapsUrl.trim();
    final uri = rawUrl.startsWith('http')
        ? Uri.parse(rawUrl)
        : Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${br.lat},${br.lng}',
          );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final accent = isDark ? NfColors.mint : widget.shopVm.activeMood.accent;

    return Padding(
      padding: EdgeInsets.only(top: 24, bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => ListenableBuilder(
            listenable: widget.shopVm,
            builder: (context, _) {
              final vm = widget.shopVm;
              final addr = vm.selectedAddress;
              return Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
                    child: Row(
                      children: [
                        Icon(Icons.tune_rounded, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Pengaturan & Perizinan',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      controller: scrollCtrl,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                      children: [
                        const _SectionTitle('Tampilan & Animasi'),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            children: [
                              SwitchListTile.adaptive(
                                value: isDark,
                                onChanged: (_) {
                                  NfMotion.tap();
                                  widget.onToggleTheme();
                                },
                                secondary: Icon(
                                  isDark
                                      ? Icons.dark_mode_rounded
                                      : Icons.light_mode_rounded,
                                  color: accent,
                                ),
                                title: const Text(
                                  'Mode Gelap',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: const Text(
                                  'Nyaman di mata saat malam hari',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                              const Divider(height: 1),
                              SwitchListTile.adaptive(
                                value: NfMotion.reducedMotion,
                                onChanged: (v) {
                                  NfMotion.tap();
                                  vm.setReducedMotion(v);
                                },
                                secondary: Icon(
                                  Icons.animation_rounded,
                                  color: accent,
                                ),
                                title: const Text(
                                  'Kurangi Gerakan',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: const Text(
                                  'Sederhanakan transisi untuk hemat baterai',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),
                        const _SectionTitle('Alamat & Gerai'),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: Icon(
                                  Icons.location_on_outlined,
                                  color: accent,
                                ),
                                title: const Text(
                                  'Alamat Utama Pengiriman',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                subtitle: Text(
                                  addr != null
                                      ? '${addr.label}: ${addr.address}'
                                      : 'Belum diatur',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => AddressBookSheet.show(
                                  context,
                                  shopVm: vm,
                                  memberPhone: widget.memberPhone,
                                  onRequestRelogin: widget.onRequestRelogin,
                                ),
                              ),
                              const Divider(height: 1),
                              ListTile(
                                leading: Icon(
                                  Icons.storefront_rounded,
                                  color: accent,
                                ),
                                title: Text(
                                  vm.activeBranch.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                subtitle: Text(
                                  vm.settings.shopHours,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: const Icon(Icons.map_outlined, size: 19),
                                onTap: _openMaps,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),
                        const _SectionTitle('Perizinan Aplikasi'),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            children: [
                              _PermRow(
                                icon: Icons.notifications_active_outlined,
                                title: 'Notifikasi Pesanan',
                                subtitle: 'Info saat buah ditimbang, siap, & diantar',
                                badge: _permLabel(_statuses[Permission.notification]),
                                color: _permColor(_statuses[Permission.notification]),
                                onTap: () => _requestPermission(Permission.notification),
                              ),
                              const Divider(height: 1),
                              _PermRow(
                                icon: Icons.my_location_rounded,
                                title: 'Lokasi GPS',
                                subtitle: 'Deteksi alamat rumah & estimasi ongkir',
                                badge: _permLabel(_statuses[Permission.locationWhenInUse]),
                                color: _permColor(_statuses[Permission.locationWhenInUse]),
                                onTap: () => _requestPermission(Permission.locationWhenInUse),
                              ),
                              const Divider(height: 1),
                              _PermRow(
                                icon: Icons.camera_alt_outlined,
                                title: 'Kamera',
                                subtitle: 'Foto bukti transfer & chat kasir',
                                badge: _permLabel(_statuses[Permission.camera]),
                                color: _permColor(_statuses[Permission.camera]),
                                onTap: () => _requestPermission(Permission.camera),
                              ),
                              const Divider(height: 1),
                              _PermRow(
                                icon: Icons.photo_library_outlined,
                                title: 'Galeri Foto',
                                subtitle: 'Pilih tangkapan layar bukti bayar QRIS',
                                badge: _permLabel(_statuses[Permission.photos]),
                                color: _permColor(_statuses[Permission.photos]),
                                onTap: () => _requestPermission(Permission.photos),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),
                        const _SectionTitle('Bantuan & Data'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _openWa,
                                icon: const Icon(Icons.chat_rounded, size: 17),
                                label: const Text('Chat WA Toko'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: NfPrimaryButton(
                                label: 'Segarkan Data',
                                height: 42,
                                accentColor: vm.activeMood.accent,
                                isLoading: _refreshing,
                                onPressed: () async {
                                  final messenger = ScaffoldMessenger.of(context);
                                  setState(() => _refreshing = true);
                                  await vm.refreshCatalog();
                                  if (mounted) {
                                    setState(() => _refreshing = false);
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text('Katalog berhasil disegarkan.'),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: Text(
                            'NutriFresh Customer • v2.0.0',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
    );
  }
}

class _PermRow extends StatelessWidget {
  const _PermRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.2)),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          badge,
          style: TextStyle(
            color: color,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
