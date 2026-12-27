import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../motion/nf_motion.dart';
import '../theme/nutrifresh_theme.dart';

/// Jenis izin perangkat NutriFresh POS Kasir.
enum PosPermKind {
  notification,
  location,
  locationService,
  camera,
  bluetooth,
}

/// Pre-Permission ramah + Direct Settings Jump Android (`id.my.nutrifresh/settings`)
/// untuk NutriFresh POS (Notifikasi Pesanan Masuk, Kamera Scanner, GPS Cabang, Bluetooth Printer).
class PosPermissionHelper {
  PosPermissionHelper._();

  static const MethodChannel _settingsChannel =
      MethodChannel('id.my.nutrifresh/settings');

  static const String _prefNotifDismissAt = 'nf_pos_perm_notif_dismiss_at';
  static const String _prefNotifDismissCount = 'nf_pos_perm_notif_dismiss_cnt';
  static const Duration autoNotifCooldown = Duration(days: 3);
  static const int maxAutoNotifPrompts = 3;

  static bool _sheetOpen = false;

  static bool get _isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static bool shouldShowAutoNotificationPrompt({
    required bool isGranted,
    required int dismissCount,
    required int lastDismissMs,
    required int nowMs,
  }) {
    if (isGranted) return false;
    if (dismissCount >= maxAutoNotifPrompts) return false;
    if (lastDismissMs <= 0) return true;
    return (nowMs - lastDismissMs) >= autoNotifCooldown.inMilliseconds;
  }

  static String targetKeyForPermission(Permission p) {
    if (p == Permission.notification) return 'notification';
    if (p == Permission.location ||
        p == Permission.locationWhenInUse ||
        p == Permission.locationAlways) {
      return 'location';
    }
    if (p == Permission.camera) return 'camera';
    if (p == Permission.bluetooth ||
        p == Permission.bluetoothConnect ||
        p == Permission.bluetoothScan) {
      return 'bluetooth';
    }
    return 'app_details';
  }

  static Future<void> openDirectSetting(String target) async {
    if (!_isMobileNative) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _settingsChannel.invokeMethod<String>(
          'openDirectSetting',
          {'target': target},
        );
        return;
      } catch (_) {}
    }
    await openAppSettings();
  }

  static Future<bool> maybePromptNotification(BuildContext context) async {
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
    );
    if (!allow || !context.mounted) return granted;
    return ensureNotification(context, recordDismiss: true);
  }

  static Future<bool> ensureNotification(
    BuildContext context, {
    bool recordDismiss = false,
  }) async {
    if (!_isMobileNative || !context.mounted) return true;
    var st = await Permission.notification.status;
    if (st.isGranted || st.isLimited) return true;

    final permanent = st.isPermanentlyDenied;
    final proceed = await _showSheet(
      context,
      kind: PosPermKind.notification,
      title: permanent
          ? 'Aktifkan Notifikasi Kasir di HP'
          : 'Aktifkan Notifikasi Pesanan Kasir?',
      subtitle: permanent
          ? 'Izin notifikasi sebelumnya dimatikan di perangkat ini. Kami akan membuka saklar Notifikasi langsung — tinggal geser ON.'
          : 'Agar alarm pesanan online & pengingat shift langsung masuk tanpa terlewat:',
      bullets: permanent
          ? const []
          : const [
              'Bunyi alarm seketika saat ada pesanan online & bukti bayar masuk',
              'Pengingat otomatis PO Parsel & status stok menipis',
              'Peringatan tutup shift & sinkronisasi transaksi cabang',
            ],
      directPathHint: permanent
          ? 'Langsung menuju saklar "Izinkan notifikasi" → geser ON lalu kembali'
          : null,
      primaryLabel:
          permanent ? 'Buka Saklar Notifikasi' : 'Aktifkan Notifikasi',
    );
    if (!proceed) {
      if (recordDismiss) await _saveDismiss();
      return false;
    }
    if (permanent) {
      await openDirectSetting('notification');
      return false;
    }
    st = await Permission.notification.request();
    if (st.isGranted || st.isLimited) return true;
    if (st.isPermanentlyDenied && context.mounted) {
      final go = await _showSheet(
        context,
        kind: PosPermKind.notification,
        title: 'Nyalakan Lewat Saklar HP',
        subtitle:
            'Android mengunci popup izin karena sebelumnya ditolak. Buka saklar Notifikasi NutriFresh POS langsung lalu geser ON.',
        bullets: const [],
        directPathHint: 'Langsung menuju saklar "Izinkan notifikasi" → geser ON',
        primaryLabel: 'Buka Saklar Notifikasi',
      );
      if (go) {
        await openDirectSetting('notification');
      } else if (recordDismiss) {
        await _saveDismiss();
      }
    } else if (recordDismiss) {
      await _saveDismiss();
    }
    return false;
  }

  static Future<bool> ensureLocation(
    BuildContext context, {
    String? subtitle,
  }) async {
    if (!_isMobileNative) return true;
    final serviceOn = await Geolocator.isLocationServiceEnabled();
    if (!serviceOn) {
      if (!context.mounted) return false;
      final go = await _showSheet(
        context,
        kind: PosPermKind.locationService,
        title: 'Aktifkan GPS Perangkat',
        subtitle: subtitle ??
            'Saklar Lokasi (GPS) sedang mati. Nyalakan GPS untuk mengambil titik koordinat gerai dengan akurat.',
        bullets: const [],
        directPathHint: 'Langsung menuju saklar Lokasi HP → geser ON',
        primaryLabel: 'Buka Saklar Lokasi',
      );
      if (go) await openDirectSetting('location_service');
      return false;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse) {
      return true;
    }

    if (perm == LocationPermission.deniedForever) {
      if (!context.mounted) return false;
      final go = await _showSheet(
        context,
        kind: PosPermKind.location,
        title: 'Izin Lokasi Perlu Diaktifkan',
        subtitle:
            'Izin lokasi sebelumnya ditolak permanen. Buka halaman izin agar koordinat GPS cabang dapat ditangkap.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Lokasi" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Lokasi',
      );
      if (go) await openDirectSetting('location');
      return false;
    }

    if (!context.mounted) return false;
    final proceed = await _showSheet(
      context,
      kind: PosPermKind.location,
      title: 'Izinkan Akses Lokasi GPS?',
      subtitle: subtitle ??
          'GPS dipakai khusus saat Anda menyimpan titik koordinat gerai cabang untuk radius absen & hitung ongkir.',
      bullets: const [
        'Titik koordinat cabang presisi otomatis dari GPS perangkat',
        'Radius absensi staf & perhitungan jarak ongkir lebih akurat',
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
      final go = await _showSheet(
        context,
        kind: PosPermKind.location,
        title: 'Aktifkan Izin Lokasi di HP',
        subtitle:
            'Popup izin terkunci karena sebelumnya ditolak. Buka halaman izin lalu aktifkan Lokasi.',
        bullets: const [],
        directPathHint:
            'Ketuk "Izin" → "Lokasi" → pilih "Izinkan saat aplikasi digunakan"',
        primaryLabel: 'Buka Izin Lokasi',
      );
      if (go) await openDirectSetting('location');
    }
    return false;
  }

  static Future<void> requestOrOpenDirect(Permission permission) async {
    if (!_isMobileNative) return;
    NfMotion.tap();
    final target = targetKeyForPermission(permission);
    try {
      var st = await permission.status;
      if (st.isPermanentlyDenied) {
        await openDirectSetting(target);
        return;
      }
      st = await permission.request();
      if (st.isPermanentlyDenied) {
        await openDirectSetting(target);
      }
    } catch (_) {
      await openDirectSetting(target);
    }
  }

  static Future<void> _saveDismiss() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _prefNotifDismissAt,
        DateTime.now().millisecondsSinceEpoch,
      );
      final prev = prefs.getInt(_prefNotifDismissCount) ?? 0;
      await prefs.setInt(_prefNotifDismissCount, prev + 1);
    } catch (_) {}
  }

  static Future<bool> _showSheet(
    BuildContext context, {
    required PosPermKind kind,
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
        maxWidth: MediaQuery.sizeOf(context).width >= 760 ? 520 : null,
        builder: (ctx) => _PosPermSheet(
          kind: kind,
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

class _PosPermSheet extends StatelessWidget {
  const _PosPermSheet({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.bullets,
    required this.primaryLabel,
    this.directPathHint,
  });

  final PosPermKind kind;
  final String title;
  final String subtitle;
  final List<String> bullets;
  final String primaryLabel;
  final String? directPathHint;

  IconData get _icon {
    switch (kind) {
      case PosPermKind.notification:
        return Icons.notifications_active_rounded;
      case PosPermKind.location:
      case PosPermKind.locationService:
        return Icons.my_location_rounded;
      case PosPermKind.camera:
        return Icons.camera_alt_rounded;
      case PosPermKind.bluetooth:
        return Icons.bluetooth_connected_rounded;
    }
  }

  Color get _accent {
    switch (kind) {
      case PosPermKind.notification:
        return NfColors.emerald;
      case PosPermKind.location:
      case PosPermKind.locationService:
        return const Color(0xFF0284C7);
      case PosPermKind.camera:
        return const Color(0xFFD97706);
      case PosPermKind.bluetooth:
        return const Color(0xFF4F46E5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = _accent;

    return SafeArea(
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
            const SizedBox(height: 18),
            Center(
              child: Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: isDark ? 0.32 : 0.16),
                  ),
                  child: Icon(_icon, size: 28, color: accent),
                ),
              ),
            ),
            const SizedBox(height: 15),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18.5,
                fontWeight: FontWeight.w900,
                height: 1.22,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.45, color: muted),
            ),
            if (bullets.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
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
                          Icon(Icons.check_circle_rounded,
                              size: 16, color: accent),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              bullets[i],
                              style: const TextStyle(
                                fontSize: 12.2,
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.18 : 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.touch_app_rounded, size: 18, color: accent),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        directPathHint!,
                        style: TextStyle(
                          fontSize: 12,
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
            SizedBox(
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () {
                  NfMotion.tap();
                  Navigator.of(context).pop(true);
                },
                child: Text(
                  primaryLabel,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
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
    );
  }
}
