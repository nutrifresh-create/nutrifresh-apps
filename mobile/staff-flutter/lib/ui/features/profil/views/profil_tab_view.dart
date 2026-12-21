import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/staff_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../data/services/staff_native_bridges.dart';
import '../../../../data/services/staff_storage_service.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Tab 6: Profil & Pengaturan Staff
/// (Kartu Identitas, Tema Natural/Dark + Kurangi Gerakan, Pengingat Dzikir & Shift AlarmManager,
/// Pengaman Kuota Gratis Google Maps, Perizinan HP & Anti-Delay Baterai, Update APK In-App, & Logout).
class ProfilTabView extends StatefulWidget {
  const ProfilTabView({
    super.key,
    required this.vm,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final StaffViewModel vm;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  @override
  State<ProfilTabView> createState() => _ProfilTabViewState();
}

class _ProfilTabViewState extends State<ProfilTabView> {
  final _storage = StaffStorageService();
  bool _checkingUpd = false;
  bool _batteryOk = true;
  Map<Permission, PermissionStatus> _perms = {};

  @override
  void initState() {
    super.initState();
    _loadPerms();
  }

  Future<void> _loadPerms() async {
    if (kIsWeb) return;
    final map = <Permission, PermissionStatus>{};
    for (final p in const [
      Permission.notification,
      Permission.locationWhenInUse,
      Permission.camera,
    ]) {
      try {
        map[p] = await p.status;
      } catch (_) {}
    }
    final bat = await StaffUpdateService.instance.isBatteryOptimizationIgnored();
    if (mounted) {
      setState(() {
        _perms = map;
        _batteryOk = bat;
      });
    }
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpd) return;
    NfMotion.tap();
    setState(() => _checkingUpd = true);
    try {
      final info = await StaffUpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (!info.hasUpdate) {
        NfToast.show(context, 'NutriFresh Staff sudah versi terbaru (${info.displayLocalVersion})!');
        return;
      }
      await StaffUpdateDialog.show(context, info: info);
    } finally {
      if (mounted) setState(() => _checkingUpd = false);
    }
  }

  void _openReminderSheet() {
    NfMotion.tap();
    var prefs = widget.vm.reminderPrefs;
    final pagiCtrl = TextEditingController(text: prefs.pagi);
    final petangCtrl = TextEditingController(text: prefs.petang);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setS) => Container(
            padding: EdgeInsets.fromLTRB(
              18,
              14,
              18,
              18 + MediaQuery.viewInsetsOf(ctx).bottom + MediaQuery.paddingOf(ctx).bottom,
            ),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Pengingat Dzikir & Shift', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Aktifkan Pengingat Otomatis', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: const Text('Alarm HP tetap berbunyi meski aplikasi ditutup', style: TextStyle(fontSize: 11.2)),
                  value: prefs.enabled,
                  onChanged: (v) => setS(() => prefs = prefs.copyWith(enabled: v)),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pagiCtrl,
                        decoration: InputDecoration(
                          labelText: 'Dzikir Pagi (HH:mm)',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: petangCtrl,
                        decoration: InputDecoration(
                          labelText: 'Dzikir Petang (HH:mm)',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: prefs.shiftLeadMin,
                  decoration: InputDecoration(
                    labelText: 'Ingatkan Shift Sebelum Berangkat',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 menit sebelum shift')),
                    DropdownMenuItem(value: 45, child: Text('45 menit sebelum shift')),
                    DropdownMenuItem(value: 60, child: Text('60 menit sebelum shift')),
                  ],
                  onChanged: (v) {
                    if (v != null) setS(() => prefs = prefs.copyWith(shiftLeadMin: v));
                  },
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () async {
                    final next = prefs.copyWith(
                      pagi: pagiCtrl.text.trim().isEmpty ? '06:00' : pagiCtrl.text.trim(),
                      petang: petangCtrl.text.trim().isEmpty ? '16:30' : petangCtrl.text.trim(),
                    );
                    await widget.vm.saveReminderPrefs(next);
                    await StaffReminderBridge.instance.sendTestReminder();
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (mounted) NfToast.show(context, 'Pengingat Dzikir & Shift disimpan & diuji!');
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                  icon: const Icon(Icons.alarm_on_rounded),
                  label: const Text('Simpan & Tes Pengingat', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openQuotaSheet() {
    NfMotion.tap();
    var cap = widget.vm.gmapsMonthlyCap.toDouble();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setS) => Container(
            padding: EdgeInsets.fromLTRB(
              18,
              14,
              18,
              20 + MediaQuery.paddingOf(ctx).bottom,
            ),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Pengaman Kuota Gratis Peta', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(
                  'Terpakai bulan ini di HP ini: ${widget.vm.gmapsUsedThisMonth} / ${cap.round()} muatan Google Maps.\n'
                  'Rute jalan raya & belokan sudah 100% GRATIS lewat OSRM (\$0). Jika batas tercapai, peta otomatis beralih ke OpenStreetMap gratis agar tagihan Google Cloud tetap \$0.',
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 10),
                Slider(
                  value: cap.clamp(100, 5000),
                  min: 100,
                  max: 5000,
                  divisions: 49,
                  label: '${cap.round()}/bln',
                  onChanged: (v) => setS(() => cap = v),
                ),
                FilledButton(
                  onPressed: () async {
                    await widget.vm.setGoogleMapMonthlyCap(cap.round());
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (mounted) NfToast.show(context, 'Batas hemat Google Maps diatur ke ${cap.round()}/bulan.');
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Simpan Batas Hemat', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final p = vm.profile;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 118),
      children: [
        // 1. Kartu Identitas Botanical Gradient (selaras Kartu Member Customer Flutter!)
        NfStaggeredEntrance(
          index: 0,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0E3B28), Color(0xFF0F766E), Color(0xFF15803D)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.28),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: Colors.white,
                            backgroundImage: (p?.avatarUrl.isNotEmpty == true)
                                ? NetworkImage(p!.avatarUrl)
                                : null,
                            child: (p?.avatarUrl.isEmpty != false)
                                ? Text(
                                    (p?.name.isNotEmpty == true ? p!.name[0] : 'S').toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF0F766E),
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p?.name ?? 'Karyawan',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    p?.formattedRole ?? 'Staff NutriFresh',
                                    style: const TextStyle(
                                      color: Color(0xFFD1FAE5),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '📧 ${p?.email ?? '-'}\n🏪 ${vm.myBranchName}${vm.empRecord?.joinDate.isNotEmpty == true ? '\n📅 Mulai Kerja: ${vm.empRecord!.joinDate}' : ''}',
                          style: const TextStyle(color: Colors.white, fontSize: 11.6, height: 1.55, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: NfBotanicalLineArtPainter(phase: 0.35, opacity: 0.16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. Menu Pengaturan Grab-Style (Squircle Ikon Warna-Warni!)
        NfStaggeredEntrance(
          index: 1,
          child: StaffCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  secondary: const StaffSquircleIcon(
                    icon: Icons.dark_mode_rounded,
                    color: Color(0xFF4F46E5),
                  ),
                  title: const Text('Mode Gelap (Dark Obsidian)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(isDark ? 'Tema Dark aktif' : 'Tema Natural aktif', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: isDark,
                  onChanged: (_) => widget.onToggleTheme(),
                ),
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const StaffSquircleIcon(
                    icon: Icons.motion_photos_off_rounded,
                    color: Color(0xFF0284C7),
                  ),
                  title: const Text('Kurangi Gerakan (Hemat Baterai)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('Mempersingkat transisi & animasi layar', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: NfMotion.reducedMotion,
                  onChanged: (v) async {
                    setState(() => NfMotion.reducedMotion = v);
                    await _storage.saveReducedMotion(v);
                  },
                ),
                const Divider(height: 1, indent: 68),
                ListTile(
                  leading: const StaffSquircleIcon(
                    icon: Icons.alarm_rounded,
                    color: Color(0xFFD97706),
                  ),
                  title: const Text('Pengingat Dzikir & Shift', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    vm.reminderPrefs.enabled
                        ? 'Aktif • Pagi ${vm.reminderPrefs.pagi}, Petang ${vm.reminderPrefs.petang}, Shift -${vm.reminderPrefs.shiftLeadMin}m'
                        : 'Nonaktif',
                    style: TextStyle(fontSize: 11.2, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _openReminderSheet,
                ),
                const Divider(height: 1, indent: 68),
                ListTile(
                  leading: const StaffSquircleIcon(
                    icon: Icons.map_rounded,
                    color: Color(0xFF16A34A),
                  ),
                  title: const Text('Pengaman Kuota Gratis Peta', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    'Terpakai ${vm.gmapsUsedThisMonth} / ${vm.gmapsMonthlyCap} bln ini • Rute OSRM Rp 0',
                    style: TextStyle(fontSize: 11.2, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _openQuotaSheet,
                ),
                if (!kIsWeb) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const StaffSquircleIcon(
                      icon: Icons.cloud_download_rounded,
                      color: Color(0xFF0D9488),
                    ),
                    title: const Text('Update Aplikasi Staff (APK)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      _checkingUpd
                          ? 'Memeriksa rilis terbaru...'
                          : 'Versi v${StaffConfig.appVersion} (build ${StaffConfig.buildNumber})',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _checkUpdate,
                  ),
                ],
              ],
            ),
          ),
        ),

        if (!kIsWeb) ...[
          const SizedBox(height: 16),
          const NfStaggeredEntrance(
            index: 2,
            child: Padding(
              padding: EdgeInsets.only(left: 2, bottom: 8),
              child: StaffSectionHeader(
                title: 'Perizinan HP & Anti-Delay',
                color: Color(0xFF0284C7),
              ),
            ),
          ),
          NfStaggeredEntrance(
            index: 3,
            child: StaffCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  _PermTile(
                    icon: Icons.notifications_active_rounded,
                    title: 'Notifikasi Pesanan & Shift',
                    granted: _perms[Permission.notification]?.isGranted == true,
                    onTap: () async {
                      await Permission.notification.request();
                      await _loadPerms();
                    },
                  ),
                  const Divider(height: 1, indent: 68),
                  _PermTile(
                    icon: Icons.battery_charging_full_rounded,
                    title: 'Baterai Tanpa Batas (Live GPS Kurir)',
                    granted: _batteryOk,
                    onTap: () async {
                      await StaffUpdateService.instance.requestIgnoreBatteryOptimizations();
                      await _loadPerms();
                    },
                  ),
                  const Divider(height: 1, indent: 68),
                  _PermTile(
                    icon: Icons.my_location_rounded,
                    title: 'Lokasi GPS Presisi',
                    granted: _perms[Permission.locationWhenInUse]?.isGranted == true,
                    onTap: () async {
                      await Permission.locationWhenInUse.request();
                      await _loadPerms();
                    },
                  ),
                  const Divider(height: 1, indent: 68),
                  _PermTile(
                    icon: Icons.camera_alt_rounded,
                    title: 'Kamera Selfie & Bukti Antar',
                    granted: _perms[Permission.camera]?.isGranted == true,
                    onTap: () async {
                      await Permission.camera.request();
                      await _loadPerms();
                    },
                  ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: () {
            NfMotion.tap();
            widget.onLogout();
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: NfColors.danger,
            side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Keluar dari Akun Staff', style: TextStyle(fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 10),
        Text(
          'NutriFresh Staff Native • v${StaffConfig.appVersion}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }
}

class _PermTile extends StatelessWidget {
  const _PermTile({
    required this.icon,
    required this.title,
    required this.granted,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool granted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = granted ? const Color(0xFF15803D) : const Color(0xFFD97706);
    return ListTile(
      dense: true,
      leading: StaffSquircleIcon(
        icon: icon,
        color: tone,
        size: 36,
        iconSize: 18,
        radius: 11,
      ),
      title: Text(title, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          granted ? 'Aktif' : 'Izinkan',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w900,
            color: granted ? const Color(0xFF15803D) : const Color(0xFFB45309),
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// Dialog Auto-Update APK Staff In-App (streaming progress bar + pasang langsung tanpa uninstall).
class StaffUpdateDialog extends StatefulWidget {
  const StaffUpdateDialog({super.key, required this.info});
  final StaffUpdateInfo info;

  static Future<void> show(
    BuildContext context, {
    required StaffUpdateInfo info,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !info.force,
      builder: (_) => StaffUpdateDialog(info: info),
    );
  }

  @override
  State<StaffUpdateDialog> createState() => _StaffUpdateDialogState();
}

class _StaffUpdateDialogState extends State<StaffUpdateDialog> {
  bool _downloading = false;
  bool _cancelled = false;
  double _progress = 0;
  String _status = '';
  String _error = '';

  Future<void> _start() async {
    setState(() {
      _downloading = true;
      _cancelled = false;
      _error = '';
      _status = 'Menyiapkan unduhan...';
    });
    try {
      final okPerm = await StaffUpdateService.instance.canRequestPackageInstalls();
      if (!okPerm) {
        await StaffUpdateService.instance.openUnknownSourcesSettings();
        if (mounted) {
          setState(() {
            _downloading = false;
            _error = 'Izinkan "Instal aplikasi tidak dikenal" lalu tekan Perbarui lagi.';
          });
        }
        return;
      }
      final path = await StaffUpdateService.instance.downloadApk(
        apkUrl: widget.info.apkUrl,
        versionName: widget.info.remoteVersionName,
        isCancelled: () => _cancelled,
        onProgress: (rx, total) {
          if (!mounted) return;
          setState(() {
            _progress = total > 0 ? (rx / total).clamp(0.0, 1.0) : 0;
            final mb = (rx / (1024 * 1024)).toStringAsFixed(1);
            _status = total > 0
                ? 'Mengunduh $mb MB (${(_progress * 100).round()}%)...'
                : 'Mengunduh $mb MB...';
          });
        },
      );
      if (mounted) setState(() => _status = 'Membuka pemasang Android...');
      await StaffUpdateService.instance.installApk(path);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(
        'Pembaruan ${widget.info.displayRemoteVersion} Tersedia!',
        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.info.notes.isNotEmpty)
            Text(widget.info.notes, style: const TextStyle(fontSize: 12.5, height: 1.4)),
          if (_downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            const SizedBox(height: 6),
            Text(_status, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_error, style: const TextStyle(color: NfColors.danger, fontSize: 11.8, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
      actions: [
        if (!widget.info.force)
          TextButton(
            onPressed: () {
              _cancelled = true;
              StaffUpdateService.instance.markDismissed(widget.info.remoteVersionCode);
              Navigator.of(context).pop();
            },
            child: const Text('Nanti'),
          ),
        FilledButton(
          onPressed: _downloading ? null : _start,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
          child: const Text('Perbarui Sekarang', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
