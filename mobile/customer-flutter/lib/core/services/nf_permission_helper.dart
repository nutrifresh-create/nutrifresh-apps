import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';
import '../widgets/nf_glass.dart';

/// Jenis izin perangkat NutriFresh Customer.
enum NfPermKind {
  notification,
  location,
  locationService,
  camera,
  photos,
}

/// Hasil pembukaan layar pengaturan langsung Android/iOS.
enum NfDirectSettingResult {
  directToggle,
  directPermissions,
  appDetails,
  fallback,
}

/// Sistem Pre-Permission ramah + Direct Settings Jump + Recovery Anti-Buntu:
/// - Menampilkan layar penjelasan manfaat SEBELUM dialog OS muncul (jatah OS tidak hangus bila user klik "Nanti Saja")
/// - Tombol "Nanti Saja" jelas & seukuran tombol utama (Outlined vs Filled, anti dark-pattern)
/// - Jika user klik "Nanti Saja", tunda 3 hari (auto) atau tawarkan lagi di momen penting (setelah kirim pesanan)
/// - Jika izin sebelumnya ditolak permanen di OS (`permanentlyDenied` / `deniedForever`),
///   langsung lompat ke saklar Pengaturan HP yang tepat (`ACTION_APP_NOTIFICATION_SETTINGS`,
///   `ACTION_LOCATION_SOURCE_SETTINGS`, Xiaomi `APP_PERM_EDITOR`, atau sorotan baris "Izin" Android).
class NfPermissionHelper {
  NfPermissionHelper._();

  static const MethodChannel _settingsChannel =
      MethodChannel('id.my.nutrifresh/settings');

  static const String _prefNotifDismissAt = 'nf_perm_notif_dismiss_at';
  static const String _prefNotifDismissCount = 'nf_perm_notif_dismiss_count';
  static const String _prefNotifCtxDismissAt = 'nf_perm_notif_ctx_dismiss_at';
  static const Duration autoNotifCooldown = Duration(days: 3);
  static const Duration contextualNotifCooldown = Duration(hours: 6);
  static const int maxAutoNotifPrompts = 3;

  static bool _sheetOpen = false;

  static bool get _isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Evaluasi murni (teruji unit test) apakah prompt notifikasi otomatis boleh tampil.
  static bool shouldShowAutoNotificationPrompt({
    required bool isGranted,
    required int dismissCount,
    required int lastDismissMs,
    required int nowMs,
    bool contextual = false,
    int lastContextualDismissMs = 0,
  }) {
    if (isGranted) return false;
    if (contextual) {
      if (lastContextualDismissMs <= 0) return true;
      return (nowMs - lastContextualDismissMs) >=
          contextualNotifCooldown.inMilliseconds;
    }
    if (dismissCount >= maxAutoNotifPrompts) return false;
    if (lastDismissMs <= 0) return true;
    return (nowMs - lastDismissMs) >= autoNotifCooldown.inMilliseconds;
  }

  /// Target string untuk native Kotlin `MainActivity.openDirectSetting(target)`.
  static String targetKeyForPermission(Permission p) {
    if (p == Permission.notification) return 'notification';
    if (p == Permission.location ||
        p == Permission.locationWhenInUse ||
        p == Permission.locationAlways) {
      return 'location';
    }
    if (p == Permission.camera) return 'camera';
    if (p == Permission.photos || p == Permission.storage) return 'photos';
    return 'app_details';
  }

  /// Buka layar pengaturan HP paling dekat dengan saklar izin yang dibutuhkan.
  static Future<NfDirectSettingResult> openDirectSetting(String target) async {
    if (!_isMobileNative) return NfDirectSettingResult.fallback;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _settingsChannel.invokeMethod<String>(
          'openDirectSetting',
          {'target': target},
        );
        switch (raw) {
          case 'direct_toggle':
            return NfDirectSettingResult.directToggle;
          case 'direct_permissions':
            return NfDirectSettingResult.directPermissions;
          case 'app_details':
            return NfDirectSettingResult.appDetails;
        }
      } catch (_) {}
    }
    await openAppSettings();
    return NfDirectSettingResult.fallback;
  }

  /// Cek cepat apakah izin notifikasi aktif.
  static Future<bool> isNotificationGranted() async {
    if (!_isMobileNative) return true;
    try {
      final st = await Permission.notification.status;
      return st.isGranted || st.isLimited;
    } catch (_) {
      return true;
    }
  }

  /// Pre-permission notifikasi ramah & anti-spam (dipanggil otomatis di Beranda / pasca-checkout).
  /// Mengembalikan `true` jika izin aktif setelah dialog.
  static Future<bool> maybePromptNotification(
    BuildContext context, {
    bool contextual = false,
    String? title,
    String? subtitle,
  }) async {
    if (!_isMobileNative || _sheetOpen || !context.mounted) return true;
    final st = await Permission.notification.status;
    final granted = st.isGranted || st.isLimited;
    final prefs = await SharedPreferences.getInstance();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final allow = shouldShowAutoNotificationPrompt(
      isGranted: granted,
      dismissCount: prefs.getInt(_prefNotifDismissCount) ?? 0,
      lastDismissMs: prefs.getInt(_prefNotifDismissAt) ?? 0,
      nowMs: nowMs,
      contextual: contextual,
      lastContextualDismissMs: prefs.getInt(_prefNotifCtxDismissAt) ?? 0,
    );
    if (!allow || !context.mounted) return granted;

    final result = await ensureNotification(
      context,
      title: title,
      subtitle: subtitle,
      recordDismiss: true,
      contextual: contextual,
    );
    return result;
  }

  /// Minta izin notifikasi secara eksplisit dengan layar penjelasan ramah atau lompat langsung ke saklar.
  static Future<bool> ensureNotification(
    BuildContext context, {
    String? title,
    String? subtitle,
    bool recordDismiss = false,
    bool contextual = false,
  }) async {
    if (!_isMobileNative || !context.mounted) return true;
    var st = await Permission.notification.status;
    if (st.isGranted || st.isLimited) return true;

    final permanent = st.isPermanentlyDenied;
    final proceed = await _showPermissionSheet(
      context,
      kind: NfPermKind.notification,
      permanentlyDenied: permanent,
      title: title ??
          (permanent
              ? 'Aktifkan Notifikasi di Pengaturan HP'
              : 'Aktifkan Notifikasi Pesanan?'),
      subtitle: subtitle ??
          (permanent
              ? 'Izin notifikasi sebelumnya dimatikan di HP Anda. Kami akan membuka saklar Notifikasi secara langsung — Anda tinggal geser ON.'
              : 'Dapatkan kabar instan tanpa perlu cek aplikasi berulang kali:'),
      bullets: permanent
          ? const []
          : const [
              'Kabar langsung saat buah selesai ditimbang & QRIS siap bayar',
              'Update real-time saat kurir mulai mengantar ke rumah Anda',
              'Info promo buah segar & voucher eksklusif member',
            ],
      directPathHint: permanent
          ? 'Langsung menuju saklar "Izinkan notifikasi" → geser ON lalu kembali'
          : null,
      primaryLabel:
          permanent ? 'Buka Saklar Notifikasi' : 'Aktifkan Notifikasi',
    );

    if (!proceed) {
      if (recordDismiss) {
        await _saveNotifDismiss(contextual: contextual);
      }
      return false;
    }

    if (permanent) {
      await openDirectSetting('notification');
      return false;
    }

    st = await Permission.notification.request();
    if (st.isGranted || st.isLimited) return true;

    if (st.isPermanentlyDenied && context.mounted) {
      final goSettings = await _showPermissionSheet(
        context,
        kind: NfPermKind.notification,
        permanentlyDenied: true,
        title: 'Nyalakan Lewat Saklar HP',
        subtitle:
            'Android mengunci popup izin karena sebelumnya ditolak. Ketuk tombol di bawah untuk langsung menuju saklar Notifikasi NutriFresh.',
        bullets: const [],
        directPathHint:
            'Langsung menuju saklar "Izinkan notifikasi" → geser ON',
        primaryLabel: 'Buka Saklar Notifikasi',
      );
      if (goSettings) {
        await openDirectSetting('notification');
      } else if (recordDismiss) {
        await _saveNotifDismiss(contextual: contextual);
      }
    } else if (recordDismiss) {
      await _saveNotifDismiss(contextual: contextual);
    }
    return false;
  }

  /// Pastikan GPS aktif & izin Lokasi disetujui — jika mati/ditolak permanen langsung lompat ke saklar.
  static Future<bool> ensureLocation(
    BuildContext context, {
    String? subtitle,
  }) async {
    if (!_isMobileNative) return true;
    final serviceOn = await Geolocator.isLocationServiceEnabled();
    if (!serviceOn) {
      if (!context.mounted) return false;
      final go = await _showPermissionSheet(
        context,
        kind: NfPermKind.locationService,
        permanentlyDenied: true,
        title: 'Aktifkan GPS HP Anda',
        subtitle: subtitle ??
            'Saklar Lokasi (GPS) HP sedang mati. Aktifkan sebentar agar titik rumah & estimasi ongkir langsung akurat.',
        bullets: const [],
        directPathHint: 'Langsung menuju saklar Lokasi HP → geser ON',
        primaryLabel: 'Buka Saklar Lokasi',
      );
      if (go) {
        await openDirectSetting('location_service');
      }
      return false;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse) {
      return true;
    }

    if (perm == LocationPermission.deniedForever) {
      if (!context.mounted) return false;
      final go = await _showPermissionSheet(
        context,
        kind: NfPermKind.location,
        permanentlyDenied: true,
        title: 'Izin Lokasi Perlu Diaktifkan',
        subtitle:
            'Izin lokasi sebelumnya ditolak di HP Anda, sehingga popup sistem tidak bisa muncul lagi. Aktifkan 1x di halaman izin agar GPS langsung bekerja.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Lokasi" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Lokasi',
      );
      if (go) {
        await openDirectSetting('location');
      }
      return false;
    }

    // Pertama kali / belum permanentlyDenied: tampilkan penjelasan ramah dulu
    if (!context.mounted) return false;
    final proceed = await _showPermissionSheet(
      context,
      kind: NfPermKind.location,
      permanentlyDenied: false,
      title: 'Izinkan Akses Lokasi?',
      subtitle: subtitle ??
          'Lokasi hanya dipakai saat Anda mengetuk tombol GPS untuk menaruh pin alamat & menghitung ongkir otomatis.',
      bullets: const [
        'Pin peta otomatis tepat di rumah atau kantor Anda',
        'Estimasi jarak & ongkir cabang terdekat langsung akurat',
      ],
      primaryLabel: 'Izinkan Lokasi',
    );
    if (!proceed) return false;

    perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse) {
      return true;
    }
    if (perm == LocationPermission.deniedForever && context.mounted) {
      final go = await _showPermissionSheet(
        context,
        kind: NfPermKind.location,
        permanentlyDenied: true,
        title: 'Aktifkan Izin Lokasi di HP',
        subtitle:
            'Popup sistem terkunci karena sebelumnya ditolak. Buka halaman izin lalu aktifkan Lokasi agar fitur GPS kembali bekerja.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Lokasi" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Lokasi',
      );
      if (go) {
        await openDirectSetting('location');
      }
    }
    return false;
  }

  /// Pastikan izin Kamera aktif sebelum memotret bukti bayar / foto chat.
  static Future<bool> ensureCamera(
    BuildContext context, {
    String? subtitle,
  }) async {
    if (!_isMobileNative) return true;
    var st = await Permission.camera.status;
    if (st.isGranted || st.isLimited) return true;

    if (st.isPermanentlyDenied) {
      if (!context.mounted) return false;
      final go = await _showPermissionSheet(
        context,
        kind: NfPermKind.camera,
        permanentlyDenied: true,
        title: 'Izin Kamera Perlu Diaktifkan',
        subtitle:
            'Akses kamera sebelumnya ditolak di HP Anda. Aktifkan sebentar di halaman izin untuk memotret bukti bayar atau foto pesanan.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Kamera" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Kamera',
      );
      if (go) {
        await openDirectSetting('camera');
      }
      return false;
    }

    if (!context.mounted) return false;
    final proceed = await _showPermissionSheet(
      context,
      kind: NfPermKind.camera,
      permanentlyDenied: false,
      title: 'Izinkan Akses Kamera?',
      subtitle: subtitle ??
          'Kamera dipakai khusus saat Anda ingin memotret bukti transfer atau mengirim foto ke kasir.',
      bullets: const [
        'Ambil foto struk transfer langsung dari kamera',
        'Kirim foto kondisi pesanan jika ada kendala',
      ],
      primaryLabel: 'Izinkan Kamera',
    );
    if (!proceed) return false;

    st = await Permission.camera.request();
    if (st.isGranted || st.isLimited) return true;

    if (st.isPermanentlyDenied && context.mounted) {
      final go = await _showPermissionSheet(
        context,
        kind: NfPermKind.camera,
        permanentlyDenied: true,
        title: 'Aktifkan Izin Kamera di HP',
        subtitle:
            'Popup izin terkunci karena sebelumnya ditolak. Buka halaman izin agar kamera dapat digunakan kembali.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Kamera" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Kamera',
      );
      if (go) {
        await openDirectSetting('camera');
      }
    }
    return false;
  }

  /// Pemulihan bila akses Galeri/Foto ditolak di perangkat.
  static Future<void> showPhotosRecovery(BuildContext context) async {
    if (!_isMobileNative || !context.mounted) return;
    final go = await _showPermissionSheet(
      context,
      kind: NfPermKind.photos,
      permanentlyDenied: true,
      title: 'Izin Galeri Foto Perlu Diaktifkan',
      subtitle:
          'Akses galeri foto sedang dibatasi di HP Anda. Aktifkan sebentar agar Anda bisa memilih screenshot bukti pembayaran.',
      bullets: const [],
      directPathHint: 'Ketuk "Izin" → "Foto & Video" → pilih "Izinkan semua"',
      primaryLabel: 'Buka Izin Galeri',
    );
    if (go) {
      await openDirectSetting('photos');
    }
  }

  /// Dipakai di halaman Pengaturan -> Izin Perangkat:
  /// langsung buka saklar/halaman izin tanpa buang klik bila `permanentlyDenied`.
  static Future<PermissionStatus?> requestOrOpenDirect(
    BuildContext context,
    Permission permission,
  ) async {
    if (!_isMobileNative) return null;
    NfMotion.tap();
    try {
      final target = targetKeyForPermission(permission);
      var st = await permission.status;
      if (st.isPermanentlyDenied) {
        await openDirectSetting(target);
        return await permission.status;
      }
      st = await permission.request();
      if (st.isPermanentlyDenied) {
        await openDirectSetting(target);
      }
      return await permission.status;
    } catch (_) {
      await openDirectSetting(targetKeyForPermission(permission));
      return null;
    }
  }

  static Future<void> _saveNotifDismiss({required bool contextual}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (contextual) {
        await prefs.setInt(_prefNotifCtxDismissAt, nowMs);
      } else {
        await prefs.setInt(_prefNotifDismissAt, nowMs);
        final prev = prefs.getInt(_prefNotifDismissCount) ?? 0;
        await prefs.setInt(_prefNotifDismissCount, prev + 1);
      }
    } catch (_) {}
  }

  static Future<bool> _showPermissionSheet(
    BuildContext context, {
    required NfPermKind kind,
    required bool permanentlyDenied,
    required String title,
    required String subtitle,
    required List<String> bullets,
    required String primaryLabel,
    String? directPathHint,
  }) async {
    if (_sheetOpen || !context.mounted) return false;
    _sheetOpen = true;
    try {
      final res = await NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (ctx) => _NfPermissionSheetBody(
          kind: kind,
          permanentlyDenied: permanentlyDenied,
          title: title,
          subtitle: subtitle,
          bullets: bullets,
          primaryLabel: primaryLabel,
          directPathHint: directPathHint,
        ),
      );
      return res == true;
    } finally {
      _sheetOpen = false;
    }
  }
}

class _NfPermissionSheetBody extends StatelessWidget {
  const _NfPermissionSheetBody({
    required this.kind,
    required this.permanentlyDenied,
    required this.title,
    required this.subtitle,
    required this.bullets,
    required this.primaryLabel,
    this.directPathHint,
  });

  final NfPermKind kind;
  final bool permanentlyDenied;
  final String title;
  final String subtitle;
  final List<String> bullets;
  final String primaryLabel;
  final String? directPathHint;

  IconData get _icon {
    switch (kind) {
      case NfPermKind.notification:
        return Icons.notifications_active_rounded;
      case NfPermKind.location:
      case NfPermKind.locationService:
        return Icons.location_on_rounded;
      case NfPermKind.camera:
        return Icons.camera_alt_rounded;
      case NfPermKind.photos:
        return Icons.photo_library_rounded;
    }
  }

  Color get _accent {
    switch (kind) {
      case NfPermKind.notification:
        return NfColors.emerald;
      case NfPermKind.location:
      case NfPermKind.locationService:
        return const Color(0xFF0284C7);
      case NfPermKind.camera:
        return const Color(0xFFD97706);
      case NfPermKind.photos:
        return const Color(0xFF7C3AED);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = _accent;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? NfColors.surfaceDark : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: isDark ? 0.32 : 0.16),
                    ),
                    child: Icon(_icon, size: 30, color: accent),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  height: 1.22,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.2,
                  height: 1.45,
                  color: muted,
                ),
              ),
              if (bullets.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: isDark
                        ? NfColors.elevatedDark
                        : const Color(0xFFF6F8F5),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight,
                    ),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < bullets.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: accent,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                bullets[i],
                                style: const TextStyle(
                                  fontSize: 12.4,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (directPathHint != null && directPathHint!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.18 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.touch_app_rounded, size: 18, color: accent),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          directPathHint!,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: isDark ? Colors.white : accent,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              // 1 Tombol Filled Utama + 1 Tombol Outlined Seukuran (SlavaUX Ep. 13 & 19)
              NfPrimaryButton(
                label: primaryLabel,
                height: 48,
                accentColor: accent,
                onPressed: () {
                  NfMotion.tap();
                  Navigator.of(context).pop(true);
                },
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor:
                        isDark ? Colors.white70 : const Color(0xFF334155),
                    side: BorderSide(
                      color: isDark
                          ? NfColors.hairlineDark
                          : const Color(0xFFCBD5E1),
                      width: 1.2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () {
                    NfMotion.tap();
                    Navigator.of(context).pop(false);
                  },
                  child: const Text(
                    'Nanti Saja',
                    style: TextStyle(
                      fontSize: 14.2,
                      fontWeight: FontWeight.w800,
                    ),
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
