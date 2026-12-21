import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../data/services/push_notification_service.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'notification_inbox_sheet.dart';
import 'store_info_card.dart';

/// Pengaturan Aplikasi rapi ala web NutriFresh (`Natural | Dark`, `Kurangi Gerakan`,
/// Alamat Utama dropdown + `Kelola`, Inbox Notifikasi, Sub-halaman Perizinan, & Cek Update APK).
class CatalogSettingsSheet extends StatefulWidget {
  const CatalogSettingsSheet({
    super.key,
    required this.shopVm,
    required this.onToggleTheme,
    required this.memberPhone,
    this.onRequestRelogin,
    this.onOpenOrderCode,
  });

  final ShopViewModel shopVm;
  final VoidCallback onToggleTheme;
  final String memberPhone;
  final VoidCallback? onRequestRelogin;
  final ValueChanged<String>? onOpenOrderCode;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    required VoidCallback onToggleTheme,
    String memberPhone = '',
    VoidCallback? onRequestRelogin,
    ValueChanged<String>? onOpenOrderCode,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => CatalogSettingsSheet(
        shopVm: shopVm,
        onToggleTheme: onToggleTheme,
        memberPhone: memberPhone,
        onRequestRelogin: onRequestRelogin,
        onOpenOrderCode: onOpenOrderCode,
      ),
    );
  }

  @override
  State<CatalogSettingsSheet> createState() => _CatalogSettingsSheetState();
}

class _CatalogSettingsSheetState extends State<CatalogSettingsSheet>
    with WidgetsBindingObserver {
  static const String _currentAppVersion = '2.6.0';
  static const int _currentBuildNumber = 20000001;

  Map<Permission, PermissionStatus> _statuses = {};
  bool _showPermissionsPage = false;
  bool _refreshing = false;
  bool _retryingPush = false;
  bool _testingNotif = false;
  bool _checkingUpdate = false;

  static const _tracked = <Permission>[
    Permission.notification,
    Permission.locationWhenInUse,
    Permission.camera,
    Permission.photos,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadPermissions();
    }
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
    if (st.isPermanentlyDenied) return 'Pengaturan HP';
    return 'Izinkan';
  }

  Color _permColor(PermissionStatus? st) {
    if (st != null && (st.isGranted || st.isLimited)) return NfColors.leaf;
    return NfColors.amber;
  }

  int get _grantedCount => _statuses.values
      .where((st) => st.isGranted || st.isLimited)
      .length;

  Future<void> _openWa() async {
    await nfOpenExternalUrl(
      context,
      'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent('Halo NutriFresh, saya butuh bantuan dari aplikasi.')}',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  int _compareSemver(String a, String b) {
    final pa = a.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    final pb = b.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    for (var i = 0; i < 3; i++) {
      final na = i < pa.length ? int.tryParse(pa[i].replaceAll(RegExp(r'\D'), '')) ?? 0 : 0;
      final nb = i < pb.length ? int.tryParse(pb[i].replaceAll(RegExp(r'\D'), '')) ?? 0 : 0;
      if (na != nb) return na.compareTo(nb);
    }
    return 0;
  }

  Future<void> _showUpdateInfo() async {
    if (_checkingUpdate) return;
    NfMotion.tap();
    setState(() => _checkingUpdate = true);
    Map<String, dynamic>? rel;
    try {
      rel = await widget.shopVm.checkAppUpdate();
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
    if (!mounted) return;
    final remoteCode = rel?['versionCode'] is num
        ? (rel!['versionCode'] as num).round()
        : int.tryParse('${rel?['versionCode'] ?? 0}') ?? 0;
    final remoteVerName = '${rel?['versionName'] ?? ''}'.trim();
    final remoteNotes = '${rel?['notes'] ?? ''}'.trim();
    final directApkUrl = '${rel?['apkUrl'] ?? ''}'.trim();

    final tag = remoteVerName.isNotEmpty
        ? 'v$remoteVerName'
        : '${rel?['tag_name'] ?? ''}'.trim();
    final htmlUrl = '${rel?['html_url'] ?? ''}'.trim();
    String apkUrl = directApkUrl;
    if (apkUrl.isEmpty && rel?['assets'] is List) {
      for (final a in (rel!['assets'] as List).whereType<Map>()) {
        final name = '${a['name'] ?? ''}'.toLowerCase();
        if (name.endsWith('.apk') && (name.contains('nutrifresh') || name.contains('customer') || apkUrl.isEmpty)) {
          apkUrl = '${a['browser_download_url'] ?? ''}'.trim();
        }
      }
    }
    final hasNewer = remoteCode > 0
        ? remoteCode > _currentBuildNumber
        : (tag.isNotEmpty && _compareSemver(tag, _currentAppVersion) > 0);
    final downloadLink = apkUrl.isNotEmpty
        ? apkUrl
        : (htmlUrl.isNotEmpty
            ? htmlUrl
            : 'https://nutrifresh.my.id/download');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          hasNewer ? 'Pembaruan Tersedia ($tag)' : 'Aplikasi Sudah Terbaru',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          hasNewer
              ? 'Versi terpasang: v$_currentAppVersion.\n'
                'Versi terbaru di server: $tag${remoteNotes.isNotEmpty ? '\n\nCatatan: $remoteNotes' : ''}\n\n'
                'Unduh dan pasang langsung untuk memperbarui tanpa menghapus data login atau keranjang.'
              : 'Versi terpasang: NutriFresh v$_currentAppVersion (Resmi).\n\n'
                'Aplikasi ini menggunakan tanda tangan permanen sehingga pembaruan mendatang langsung menimpa aplikasi tanpa perlu uninstall.',
          style: const TextStyle(fontSize: 12.8, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tutup'),
          ),
          if (hasNewer && downloadLink.isNotEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: NfColors.forest,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                nfOpenExternalUrl(context, downloadLink);
              },
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Unduh APK'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5);
    final cardBg = isDark ? NfColors.elevatedDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;

    return PopScope(
      canPop: !_showPermissionsPage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showPermissionsPage) {
          NfMotion.tap();
          setState(() => _showPermissionsPage = false);
        }
      },
      child: Padding(
        padding: EdgeInsets.only(
          top: 24,
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.84,
            minChildSize: 0.52,
            maxChildSize: 0.95,
            builder: (_, scrollCtrl) => ListenableBuilder(
              listenable: widget.shopVm,
              builder: (context, _) {
                final vm = widget.shopVm;
                final addrs = vm.addresses;
                final selAddr = vm.selectedAddress;
                final unread = vm.unreadNotificationCount;

                return Column(
                  children: [
                    // Header lembut natural
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? NfColors.elevatedDark
                            : const Color(0xFFEDF7EF),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color: (isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              if (_showPermissionsPage)
                                IconButton(
                                  onPressed: () => setState(
                                    () => _showPermissionsPage = false,
                                  ),
                                  icon: const Icon(Icons.arrow_back_rounded),
                                )
                              else
                                const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _showPermissionsPage
                                          ? 'Perizinan & Notifikasi'
                                          : 'Pengaturan Aplikasi',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    Text(
                                      _showPermissionsPage
                                          ? 'Aktifkan agar GPS, kamera & notif berjalan lancar'
                                          : 'Tema tampilan, alamat utama & perangkat',
                                      style: TextStyle(
                                        fontSize: 11.2,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: NfMotion.d(const Duration(milliseconds: 260)),
                        switchInCurve: NfMotion.glide,
                        switchOutCurve: NfMotion.exit,
                        child: _showPermissionsPage
                            ? ListView(
                                key: const ValueKey('settings_perms'),
                                controller: scrollCtrl,
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: hairline),
                                    ),
                                    child: Column(
                                      children: [
                                        _PermRow(
                                          icon: Icons.notifications_active_outlined,
                                          title: 'Notifikasi Pesanan',
                                          subtitle:
                                              'Info saat buah ditimbang, siap & diantar',
                                          badge: _permLabel(
                                            _statuses[Permission.notification],
                                          ),
                                          color: _permColor(
                                            _statuses[Permission.notification],
                                          ),
                                          onTap: () => _requestPermission(
                                            Permission.notification,
                                          ),
                                        ),
                                        const Divider(height: 1, indent: 64, endIndent: 16),
                                        _PermRow(
                                          icon: Icons.my_location_rounded,
                                          title: 'Lokasi GPS',
                                          subtitle:
                                              'Titik antar akurat & estimasi ongkir',
                                          badge: _permLabel(
                                            _statuses[Permission.locationWhenInUse],
                                          ),
                                          color: _permColor(
                                            _statuses[Permission.locationWhenInUse],
                                          ),
                                          onTap: () => _requestPermission(
                                            Permission.locationWhenInUse,
                                          ),
                                        ),
                                        const Divider(height: 1, indent: 64, endIndent: 16),
                                        _PermRow(
                                          icon: Icons.camera_alt_outlined,
                                          title: 'Kamera',
                                          subtitle:
                                              'Foto bukti transfer & kirim di chat kasir',
                                          badge: _permLabel(
                                            _statuses[Permission.camera],
                                          ),
                                          color: _permColor(
                                            _statuses[Permission.camera],
                                          ),
                                          onTap: () => _requestPermission(
                                            Permission.camera,
                                          ),
                                        ),
                                        const Divider(height: 1, indent: 64, endIndent: 16),
                                        _PermRow(
                                          icon: Icons.photo_library_outlined,
                                          title: 'Galeri Foto',
                                          subtitle:
                                              'Pilih tangkapan layar bukti bayar QRIS',
                                          badge: _permLabel(
                                            _statuses[Permission.photos],
                                          ),
                                          color: _permColor(
                                            _statuses[Permission.photos],
                                          ),
                                          onTap: () => _requestPermission(
                                            Permission.photos,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  const _SectionTitle('STATUS PUSH SERVER (FCM)'),
                                  const SizedBox(height: 8),
                                  ValueListenableBuilder<PushDiagnostics>(
                                    valueListenable:
                                        PushNotificationService.instance.diagnostics,
                                    builder: (_, diag, __) {
                                      final ok = diag.isHealthy;
                                      final stColor =
                                          ok ? NfColors.leaf : NfColors.amber;
                                      return Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: cardBg,
                                          borderRadius: BorderRadius.circular(20),
                                          border: Border.all(color: hairline),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                _IconPill(
                                                  icon: ok
                                                      ? Icons.cloud_done_rounded
                                                      : Icons.cloud_sync_rounded,
                                                  color: stColor,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        ok
                                                            ? 'Terhubung ke Server Push ✓'
                                                            : 'Push Perlu Sinkronisasi',
                                                        style: const TextStyle(
                                                          fontSize: 13.2,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                      Text(
                                                        ok
                                                            ? 'WA: ${diag.syncedPhone.isNotEmpty ? diag.syncedPhone : 'Mode Tamu'} • ID ${diag.tokenPreview}'
                                                            : (diag.lastError.isNotEmpty
                                                                ? diag.lastError
                                                                : 'Menunggu pendaftaran token perangkat...'),
                                                        style: TextStyle(
                                                          fontSize: 11.2,
                                                          height: 1.32,
                                                          color: isDark
                                                              ? NfColors.mutedDark
                                                              : NfColors.mutedLight,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    style: OutlinedButton.styleFrom(
                                                      minimumSize:
                                                          const Size.fromHeight(38),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(12),
                                                      ),
                                                    ),
                                                    onPressed: _retryingPush
                                                        ? null
                                                        : () async {
                                                            setState(() =>
                                                                _retryingPush = true);
                                                            var synced = false;
                                                            try {
                                                              await Permission
                                                                  .notification
                                                                  .request();
                                                              await _loadPermissions();
                                                              synced =
                                                                  await PushNotificationService
                                                                      .instance
                                                                      .syncPhoneToken(
                                                                (tok) => vm
                                                                    .registerPushDevice(
                                                                  token: tok,
                                                                  customerPhone:
                                                                      widget.memberPhone,
                                                                ),
                                                                phoneLabel:
                                                                    widget.memberPhone,
                                                                forceRefreshToken: true,
                                                              );
                                                            } finally {
                                                              if (mounted) {
                                                                setState(() =>
                                                                    _retryingPush = false);
                                                              }
                                                            }
                                                            if (!mounted) return;
                                                            NfToast.show(
                                                              context,
                                                              synced
                                                                  ? 'Perangkat berhasil terhubung ke Push Server!'
                                                                  : 'Belum terhubung: ${PushNotificationService.instance.diagnostics.value.lastError}',
                                                              isSuccess: synced,
                                                              isError: !synced,
                                                            );
                                                          },
                                                    icon: const Icon(
                                                      Icons.sync_rounded,
                                                      size: 16,
                                                    ),
                                                    label: Text(
                                                      _retryingPush
                                                          ? 'Menyambung...'
                                                          : 'Hubungkan Ulang',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: FilledButton.tonalIcon(
                                                    style: FilledButton.styleFrom(
                                                      minimumSize:
                                                          const Size.fromHeight(38),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(12),
                                                      ),
                                                    ),
                                                    onPressed: _testingNotif
                                                        ? null
                                                        : () async {
                                                            NfMotion.tap();
                                                            setState(() =>
                                                                _testingNotif = true);
                                                            var sent = false;
                                                            try {
                                                              await Permission
                                                                  .notification
                                                                  .request();
                                                              await _loadPermissions();
                                                              sent =
                                                                  await PushNotificationService
                                                                      .instance
                                                                      .showTestLocalNotification();
                                                            } finally {
                                                              if (mounted) {
                                                                setState(() =>
                                                                    _testingNotif = false);
                                                              }
                                                            }
                                                            if (!mounted) return;
                                                            NfToast.show(
                                                              context,
                                                              sent
                                                                  ? 'Notifikasi uji dikirim! Cek bilah atas HP Anda.'
                                                                  : 'Saluran notifikasi lokal hanya aktif di Android.',
                                                              isSuccess: sent,
                                                            );
                                                          },
                                                    icon: const Icon(
                                                      Icons.notifications_active_outlined,
                                                      size: 16,
                                                    ),
                                                    label: const Text(
                                                      'Tes Notif',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: NfColors.leaf.withValues(
                                        alpha: isDark ? 0.16 : 0.08,
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: NfColors.leaf.withValues(alpha: 0.28),
                                      ),
                                    ),
                                    child: Text(
                                      'Tips HP Xiaomi / OPPO / Vivo / Samsung: bila notifikasi telat saat aplikasi ditutup, buka Pengaturan Sistem HP → Baterai → pilih "Tidak dibatasi" & aktifkan Mulai Otomatis (Autostart) untuk NutriFresh.',
                                      style: TextStyle(
                                        fontSize: 11.2,
                                        height: 1.38,
                                        color: isDark
                                            ? NfColors.inkDark
                                            : NfColors.inkLight,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  TextButton.icon(
                                    onPressed: openAppSettings,
                                    icon: const Icon(Icons.settings_outlined, size: 17),
                                    label: const Text('Buka Pengaturan Sistem HP'),
                                  ),
                                ],
                              )
                            : ListView(
                                key: const ValueKey('settings_main'),
                                controller: scrollCtrl,
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                                children: [
                                  const _SectionTitle('TAMPILAN & TEMA'),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: hairline),
                                    ),
                                    child: Column(
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: _ThemeChoiceCard(
                                                title: 'Natural',
                                                subtitle: 'Terang & segar',
                                                icon: Icons.eco_rounded,
                                                selected: !isDark,
                                                isDark: isDark,
                                                onTap: () {
                                                  if (isDark) {
                                                    NfMotion.tap();
                                                    widget.onToggleTheme();
                                                  }
                                                },
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _ThemeChoiceCard(
                                                title: 'Dark',
                                                subtitle: 'Gelap nyaman malam',
                                                icon: Icons.dark_mode_rounded,
                                                selected: isDark,
                                                isDark: isDark,
                                                onTap: () {
                                                  if (!isDark) {
                                                    NfMotion.tap();
                                                    widget.onToggleTheme();
                                                  }
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Divider(height: 22),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'Kurangi Gerakan',
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                  Text(
                                                    NfMotion.reducedMotion
                                                        ? 'Aktif (Gerakan minimalis)'
                                                        : 'Nonaktif (Animasi penuh halus)',
                                                    style: TextStyle(
                                                      fontSize: 11.2,
                                                      color: isDark
                                                          ? NfColors.mutedDark
                                                          : NfColors.mutedLight,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Switch.adaptive(
                                              value: NfMotion.reducedMotion,
                                              activeTrackColor: NfColors.leaf,
                                              onChanged: (v) {
                                                NfMotion.tap();
                                                vm.setReducedMotion(v);
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  const _SectionTitle('ALAMAT UTAMA PENGIRIMAN'),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: hairline),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                color: NfColors.leaf
                                                    .withValues(alpha: 0.14),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                Icons.star_rounded,
                                                size: 19,
                                                color: isDark
                                                    ? NfColors.mint
                                                    : NfColors.forest,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    selAddr != null
                                                        ? '${selAddr.label}${selAddr.hasPin ? ' • Pin Aktif' : ''}'
                                                        : 'Belum ada alamat utama',
                                                    style: const TextStyle(
                                                      fontSize: 13.2,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                  Text(
                                                    selAddr?.address ??
                                                        'Ketuk Kelola untuk tambah alamat ber-pin.',
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.4,
                                                      color: isDark
                                                          ? NfColors.mutedDark
                                                          : NfColors.mutedLight,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            FilledButton.tonal(
                                              style: FilledButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 6,
                                                ),
                                                minimumSize: Size.zero,
                                              ),
                                              onPressed: () =>
                                                  AddressBookSheet.show(
                                                context,
                                                shopVm: vm,
                                                memberPhone: widget.memberPhone,
                                                onRequestRelogin:
                                                    widget.onRequestRelogin,
                                              ),
                                              child: const Text(
                                                'Kelola',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (addrs.length > 1) ...[
                                          const SizedBox(height: 12),
                                          Text(
                                            'Pilih Alamat Utama Default:',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? NfColors.mutedDark
                                                  : NfColors.mutedLight,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          DropdownButtonFormField<String>(
                                            key: ValueKey(
                                              'primary_addr_${selAddr?.id}_${addrs.length}',
                                            ),
                                            initialValue: addrs.any(
                                              (a) => a.id == selAddr?.id,
                                            )
                                                ? selAddr!.id
                                                : addrs.first.id,
                                            isExpanded: true,
                                            decoration: InputDecoration(
                                              isDense: true,
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 10,
                                              ),
                                              border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            items: [
                                              for (final a in addrs)
                                                DropdownMenuItem(
                                                  value: a.id,
                                                  child: Text(
                                                    '${a.label} — ${a.address}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12.2,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                            onChanged: (val) {
                                              if (val != null) {
                                                NfMotion.tap();
                                                vm.setPrimaryAddress(
                                                  val,
                                                  phone: widget.memberPhone,
                                                );
                                              }
                                            },
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  const _SectionTitle('NOTIFIKASI & PERANGKAT'),
                                  const SizedBox(height: 8),
                                  Container(
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: hairline),
                                    ),
                                    child: Column(
                                      children: [
                                        ListTile(
                                          leading: const _IconPill(
                                            icon: Icons.notifications_rounded,
                                            color: NfColors.forest,
                                          ),
                                          title: const Text(
                                            'Inbox Notifikasi',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          subtitle: Text(
                                            unread > 0
                                                ? '$unread pembaruan belum dibaca'
                                                : 'Riwayat status pesanan & promo toko',
                                            style: const TextStyle(fontSize: 11.4),
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (unread > 0)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: NfColors.danger,
                                                    borderRadius:
                                                        BorderRadius.circular(99),
                                                  ),
                                                  child: Text(
                                                    '$unread',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                              ),
                                            ],
                                          ),
                                          onTap: () => NotificationInboxSheet.show(
                                            context,
                                            shopVm: vm,
                                            onTapOrder: widget.onOpenOrderCode,
                                          ),
                                        ),
                                        const Divider(height: 1, indent: 68, endIndent: 16),
                                        ListTile(
                                          leading: const _IconPill(
                                            icon: Icons.verified_user_outlined,
                                            color: Color(0xFF2563EB),
                                          ),
                                          title: const Text(
                                            'Perizinan & Notifikasi',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          subtitle: Text(
                                            '$_grantedCount/4 izin aktif • Status Push, GPS & Kamera',
                                            style: const TextStyle(fontSize: 11.4),
                                          ),
                                          trailing:
                                              const Icon(Icons.chevron_right_rounded),
                                          onTap: () {
                                            NfMotion.tap();
                                            setState(
                                              () => _showPermissionsPage = true,
                                            );
                                          },
                                        ),
                                        const Divider(height: 1, indent: 68, endIndent: 16),
                                        ListTile(
                                          leading: const _IconPill(
                                            icon: Icons.cloud_download_outlined,
                                            color: NfColors.leaf,
                                          ),
                                          title: const Text(
                                            'Update Aplikasi (APK)',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          subtitle: Text(
                                            _checkingUpdate
                                                ? 'Memeriksa rilis terbaru...'
                                                : 'Versi saat ini v$_currentAppVersion (build $_currentBuildNumber)',
                                            style: const TextStyle(fontSize: 11.4),
                                          ),
                                          trailing:
                                              const Icon(Icons.chevron_right_rounded),
                                          onTap: _showUpdateInfo,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            minimumSize:
                                                const Size.fromHeight(42),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          onPressed: _openWa,
                                          icon: const Icon(
                                            Icons.chat_rounded,
                                            size: 17,
                                          ),
                                          label: const Text('Chat CS WA'),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: NfPrimaryButton(
                                          label: 'Segarkan Data',
                                          height: 42,
                                          accentColor: NfColors.forest,
                                          isLoading: _refreshing,
                                          onPressed: _refreshing
                                              ? null
                                              : () async {
                                                  setState(() => _refreshing = true);
                                                  try {
                                                    await vm.refreshCatalog();
                                                    if (mounted) {
                                                      NfToast.show(
                                                        context,
                                                        'Katalog berhasil disegarkan.',
                                                        isSuccess: true,
                                                      );
                                                    }
                                                  } finally {
                                                    if (mounted) {
                                                      setState(() => _refreshing = false);
                                                    }
                                                  }
                                                },
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),
                                  const _SectionTitle('TENTANG TOKO & IKUTI KAMI'),
                                  const SizedBox(height: 8),
                                  NfStoreInfoCard(shopVm: vm, compact: true),
                                  const SizedBox(height: 14),
                                  Center(
                                    child: Text(
                                      'NutriFresh Customer • v$_currentAppVersion',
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
      ),
    );
  }
}

class _ThemeChoiceCard extends StatelessWidget {
  const _ThemeChoiceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.fast,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? (isDark
                  ? NfColors.forest.withValues(alpha: 0.45)
                  : const Color(0xFFF1F9F2))
              : (isDark ? NfColors.surfaceDark : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            width: selected ? 1.8 : 1,
            color: selected
                ? (isDark ? NfColors.mint : NfColors.forest)
                : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: title == 'Natural'
                        ? NfColors.leaf.withValues(alpha: 0.16)
                        : const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: title == 'Natural'
                        ? NfColors.forest
                        : const Color(0xFFFACC15),
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: isDark ? NfColors.mint : NfColors.forest,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 10.8,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconPill extends StatelessWidget {
  const _IconPill({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 19, color: color),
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
        style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.2)),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          badge,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
