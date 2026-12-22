import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../data/services/pos_storage_service.dart';
import '../../printer/views/pos_printer_sheet.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../shift/views/shift_modals.dart';
import '../../tabs/views/pos_update_dialog.dart';
import 'pos_kelola_crm_sheets.dart';
import 'pos_kelola_settings_sheets.dart';

/// Tab 5: Kelola Penuh (Gelombang 5)
/// - Identitas & Laci Kas Shift Live
/// - Kelompok 1: Pelanggan & Promosi (Member CRM, Reseller, Voucher & Hadiah Poin, WA Broadcast, Banner Studio)
/// - Kelompok 2: Pengaturan Toko & Perangkat (Profil/QRIS/Poin, Printer BT, Peta TomTom/GMaps, Multi-Cabang, PIN/Backup/Storage)
/// - Kelompok 3: Tampilan, Perizinan HP & Update APK In-App
class PosKelolaTabView extends StatefulWidget {
  const PosKelolaTabView({
    super.key,
    required this.vm,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final PosViewModel vm;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  @override
  State<PosKelolaTabView> createState() => _PosKelolaTabViewState();
}

class _PosKelolaTabViewState extends State<PosKelolaTabView> {
  final _storage = PosStorageService.instance;
  Map<Permission, PermissionStatus> _perms = {};
  bool _batteryOk = true;
  bool _checkingUpd = false;

  @override
  void initState() {
    super.initState();
    _loadPerms();
  }

  Future<void> _loadPerms() async {
    if (kIsWeb) return;
    try {
      final res = <Permission, PermissionStatus>{
        Permission.notification: await Permission.notification.status,
        Permission.camera: await Permission.camera.status,
      };
      final bat = await PosUpdateService.instance.isIgnoringBatteryOptimizations();
      if (mounted) {
        setState(() {
          _perms = res;
          _batteryOk = bat;
        });
      }
    } catch (_) {}
  }

  Future<void> _checkUpdate() async {
    setState(() => _checkingUpd = true);
    final info = await PosUpdateService.instance.checkForUpdate(respectSnooze: false);
    if (!mounted) return;
    setState(() => _checkingUpd = false);
    if (info != null && info.hasUpdate) {
      await PosUpdateDialog.show(context, info: info);
    } else {
      await PosUpdateDialog.showUpToDate(
        context,
        localVersionName: info?.localVersionName ?? PosConfig.appVersion,
        localVersionCode: info?.localVersionCode ?? PosConfig.buildNumber,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final liveShift = vm.liveShiftComputed;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
      children: [
        // 1. Kartu Identitas Kasir / Owner Botanical Gradient
        NfStaggeredEntrance(
          index: 0,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0B3F3B), Color(0xFF0F766E), Color(0xFF15803D)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 25,
                            backgroundColor: Colors.white,
                            child: Text(
                              (vm.profile?.name.isNotEmpty == true ? vm.profile!.name[0] : 'P')
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF0F766E),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  vm.profile?.name ?? 'Kasir POS',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.20),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        vm.profile?.role ?? 'Staff',
                                        style: const TextStyle(
                                          color: Color(0xFFD1FAE5),
                                          fontSize: 10.8,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (vm.isStrictOwner)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF59E0B),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: const Text(
                                          'OWNER TERBUKA',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          NfPressScale(
                            onTap: () => PosShiftModals.showOwnerPinDialog(context, vm),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'Gerai: ${vm.activeBranch.name}\nAkses Modal/HPP: ${vm.canSeeHpp ? 'Terbuka (Strict Owner)' : 'Disembunyikan Otomatis'}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.6,
                            height: 1.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: NfBotanicalLineArtPainter(phase: 0.4, opacity: 0.15),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),
        // 2. Kartu Shift Kasir & Laci Kas
        NfStaggeredEntrance(
          index: 1,
          child: PosCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Laci Kas & Shift Kasir',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                    ),
                    PosStatusBadge(
                      label: liveShift.isOpen ? 'SHIFT BUKA' : 'SHIFT TUTUP',
                      color: liveShift.isOpen ? const Color(0xFF15803D) : const Color(0xFFD97706),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (liveShift.isOpen) ...[
                  NfRollingPrice(
                    amount: liveShift.expectedCash,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                  Text(
                    'Modal ${formatShortRupiah(liveShift.initialCash)} • Tunai +${formatShortRupiah(liveShift.cashSales)} • Keluar -${formatShortRupiah(liveShift.cashExpenses)}',
                    style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PosGradientButton(
                          label: 'Kas Laci',
                          icon: Icons.swap_vert_rounded,
                          colors: const [Color(0xFF0284C7), Color(0xFF0EA5E9)],
                          height: 44,
                          onTap: () => PosShiftModals.showCashMovement(context, vm),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PosGradientButton(
                          label: 'Tutup Kasir',
                          icon: Icons.lock_clock_rounded,
                          colors: const [Color(0xFFDC2626), Color(0xFFEA580C)],
                          height: 44,
                          onTap: () => PosShiftModals.showCloseShift(context, vm),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    'Buka shift terlebih dahulu agar kasir dapat memproses transaksi.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 10),
                  PosGradientButton(
                    label: 'Buka Shift Kasir',
                    icon: Icons.play_arrow_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 46,
                    onTap: () => PosShiftModals.showOpenShift(context, vm),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),
        // 3. Kelompok: Pelanggan, Voucher & Promosi (Gelombang 5!)
        const PosSectionHeader(
          title: 'Pelanggan, Member & Promosi',
          color: Color(0xFFD97706),
        ),
        const SizedBox(height: 8),
        NfStaggeredEntrance(
          index: 2,
          child: PosCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const PosSquircleIcon(icon: Icons.card_membership_rounded, color: Color(0xFF0F766E)),
                  title: const Text('Member CRM & Reset PIN', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('${vm.members.length} pelanggan terdaftar • Poin & riwayat', style: TextStyle(fontSize: 11.2, color: muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => PosMembersSheet.show(context, vm: vm),
                ),
                const Divider(height: 1, indent: 68),
                ListTile(
                  leading: const PosSquircleIcon(icon: Icons.storefront_rounded, color: Color(0xFF7C3AED)),
                  title: const Text('Mitra Reseller', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('${vm.resellers.length} reseller aktif • Harga khusus kasir', style: TextStyle(fontSize: 11.2, color: muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => PosResellersSheet.show(context, vm: vm),
                ),
                const Divider(height: 1, indent: 68),
                ListTile(
                  leading: const PosSquircleIcon(icon: Icons.confirmation_number_rounded, color: Color(0xFFDB2777)),
                  title: const Text('Voucher Promo & Hadiah Poin', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('${vm.promoCodes.length} kode voucher • ${vm.pointRewards.length} hadiah poin', style: TextStyle(fontSize: 11.2, color: muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => PosPromoVouchersSheet.show(context, vm: vm),
                ),
                if (vm.canStoreMgmt) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.campaign_rounded, color: Color(0xFF15803D)),
                    title: const Text('WA Broadcast Auto-Sender', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      vm.pendingWaBroadcastCount > 0
                          ? '${vm.pendingWaBroadcastCount} pesan dalam antrean kirim PC'
                          : 'Kirim promo 20 / 50 / 100 kontak aman per sesi',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => PosWaBroadcastSheet.show(context, vm: vm),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.photo_size_select_actual_rounded, color: Color(0xFFEA580C)),
                    title: const Text('Banner Studio Katalog Customer', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text('${vm.settings.promoSlides.length} slide promo aktif • Ukuran ${vm.settings.bannerSize}', style: TextStyle(fontSize: 11.2, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => PosBannerStudioSheet.show(context, vm: vm),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),
        // 4. Kelompok: Pengaturan Toko, Perangkat & Keamanan
        const PosSectionHeader(
          title: 'Toko, Printer & Pengaturan',
          color: Color(0xFF0F766E),
        ),
        const SizedBox(height: 8),
        NfStaggeredEntrance(
          index: 3,
          child: PosCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                if (vm.canStoreMgmt) ...[
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.store_rounded, color: Color(0xFF0F766E)),
                    title: const Text('Profil Toko, QRIS, Struk & Poin', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text('QRIS ${vm.settings.qrisActiveBank.toUpperCase()} • ${vm.settings.storeName}', style: TextStyle(fontSize: 11.2, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => PosStoreSettingsSheet.show(context, vm: vm),
                  ),
                  const Divider(height: 1, indent: 68),
                ],
                ListTile(
                  leading: const PosSquircleIcon(icon: Icons.print_rounded, color: Color(0xFF0284C7)),
                  title: const Text('Printer Thermal Bluetooth & Suara', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    vm.savedPrinter != null
                        ? (vm.printerConnected
                            ? 'Terhubung: ${vm.savedPrinter!.name} • ${vm.thermalWidth} • ${vm.autoPrint ? 'Auto-Print' : 'Manual'}'
                            : 'Tersimpan: ${vm.savedPrinter!.name} (Belum terhubung)')
                        : 'Belum ada printer • Ketuk untuk hubungkan',
                    style: TextStyle(fontSize: 11.2, color: muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => PosPrinterSheet.show(context, vm),
                ),
                if (vm.isStrictOwner) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.travel_explore_rounded, color: Color(0xFF059669)),
                    title: const Text('Pencarian Peta TomTom & GMaps (Owner)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      vm.settings.tomtomApiKey.isNotEmpty
                          ? 'TomTom Search Aktif (2.500 cari/hari gratis)'
                          : 'Pasang TomTom API Key gratis (tanpa kartu)',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _openMapApiKeysSheet(context, vm),
                  ),
                  if (vm.settings.branches.length > 1) ...[
                    const Divider(height: 1, indent: 68),
                    ListTile(
                      leading: const PosSquircleIcon(icon: Icons.swap_horiz_rounded, color: Color(0xFFD97706)),
                      title: const Text('Ganti Cabang Aktif (Owner)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      subtitle: Text(vm.activeBranch.name, style: TextStyle(fontSize: 11.2, color: muted)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _pickBranch(context, vm),
                    ),
                  ],
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.admin_panel_settings_rounded, color: Color(0xFF4F46E5)),
                    title: const Text('PIN Owner, Bersihkan Storage & Backup', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text('Ubah PIN keamanan, hapus foto lama & backup JSON', style: TextStyle(fontSize: 11.2, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => PosOwnerMaintenanceSheet.show(context, vm: vm),
                  ),
                ],
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(icon: Icons.dark_mode_rounded, color: Color(0xFF4F46E5)),
                  title: const Text('Mode Gelap (Dark Obsidian)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text(isDark ? 'Tema Dark aktif' : 'Tema Natural aktif', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: isDark,
                  onChanged: (_) => widget.onToggleTheme(),
                ),
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(icon: Icons.motion_photos_off_rounded, color: Color(0xFF0284C7)),
                  title: const Text('Kurangi Gerakan (Hemat Baterai)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  subtitle: Text('Mempersingkat transisi & animasi layar', style: TextStyle(fontSize: 11.2, color: muted)),
                  value: NfMotion.reducedMotion,
                  onChanged: (v) async {
                    setState(() => NfMotion.reducedMotion = v);
                    await _storage.saveReducedMotion(v);
                  },
                ),
                if (!kIsWeb) ...[
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const PosSquircleIcon(icon: Icons.cloud_download_rounded, color: Color(0xFF15803D)),
                    title: const Text('Update Aplikasi POS (APK)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      _checkingUpd
                          ? 'Memeriksa rilis terbaru...'
                          : 'Versi v${PosConfig.appVersion} (build ${PosConfig.buildNumber})',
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
          const PosSectionHeader(title: 'Perizinan Perangkat Kasir', color: Color(0xFF0284C7)),
          const SizedBox(height: 8),
          PosCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _permRow(
                  icon: Icons.notifications_active_rounded,
                  title: 'Notifikasi Pesanan Masuk',
                  ok: _perms[Permission.notification]?.isGranted == true,
                  onTap: () async {
                    await Permission.notification.request();
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.camera_alt_rounded,
                  title: 'Kamera Scanner Barcode & Bukti Bayar',
                  ok: _perms[Permission.camera]?.isGranted == true,
                  onTap: () async {
                    await Permission.camera.request();
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Baterai Tanpa Batas (Anti-Delay)',
                  ok: _batteryOk,
                  onTap: () async {
                    await PosUpdateService.instance.requestIgnoreBatteryOptimizations();
                    await _loadPerms();
                  },
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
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
          label: Text(
            vm.storeTerminalMode ? 'Kunci Layar & Ganti Kasir (PIN)' : 'Keluar dari Akun POS',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'NutriFresh POS Native • v${PosConfig.appVersion} (Penuh Gelombang 1–5)',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }

  Widget _permRow({
    required IconData icon,
    required String title,
    required bool ok,
    required VoidCallback onTap,
  }) {
    final tone = ok ? const Color(0xFF15803D) : const Color(0xFFD97706);
    return ListTile(
      dense: true,
      leading: PosSquircleIcon(icon: icon, color: tone, size: 36, iconSize: 18, radius: 11),
      title: Text(title, style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800)),
      trailing: PosStatusBadge(label: ok ? 'Aktif' : 'Izinkan', color: tone, compact: true),
      onTap: onTap,
    );
  }

  Future<void> _openMapApiKeysSheet(BuildContext context, PosViewModel vm) async {
    final ttCtrl = TextEditingController(text: vm.settings.tomtomApiKey);
    final gmCtrl = TextEditingController(text: vm.settings.googleMapsApiKey);
    var showTt = false;
    var showGm = false;
    var saving = false;
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 16, 18, bottomInset + bottomPad + 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Pengaturan Pencarian Peta (Owner)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: isDark ? 0.20 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.30)),
                  ),
                  child: Text(
                    'TomTom Search API 100% gratis 2.500 pencarian/hari tanpa kartu kredit & tanpa deposit! Daftar di developer.tomtom.com -> salin API Key lalu tempel di bawah agar pencarian kantor, bank & ruko di aplikasi Customer jauh lebih akurat.',
                    style: TextStyle(fontSize: 11.4, height: 1.42, color: muted),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ttCtrl,
                  obscureText: !showTt,
                  decoration: InputDecoration(
                    labelText: 'TomTom Search API Key (Gratis Rp 0)',
                    hintText: 'Tempel API Key dari developer.tomtom.com',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(showTt ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setS(() => showTt = !showTt),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: gmCtrl,
                  obscureText: !showGm,
                  decoration: InputDecoration(
                    labelText: 'Google Maps API Key (Opsional)',
                    hintText: 'Kosongkan untuk pakai OpenFreeMap Vektor Rp 0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(showGm ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setS(() => showGm = !showGm),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                PosGradientButton(
                  label: saving ? 'Menyimpan...' : 'Simpan & Sinkronkan ke Katalog',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 46,
                  onTap: saving
                      ? null
                      : () async {
                          setS(() => saving = true);
                          try {
                            await vm.saveMapApiKeys(
                              tomtomApiKey: ttCtrl.text,
                              googleMapsApiKey: gmCtrl.text,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (context.mounted) {
                              PosToast.show(context, 'Pengaturan API Key Peta tersimpan!');
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setS(() => saving = false);
                              PosToast.show(context, 'Gagal simpan: $e', isError: true);
                            }
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
    ttCtrl.dispose();
    gmCtrl.dispose();
  }

  Future<void> _pickBranch(BuildContext context, PosViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pilih Cabang Aktif POS', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final b in vm.settings.branches)
              ListTile(
                leading: PosSquircleIcon(
                  icon: Icons.storefront_rounded,
                  color: b.id == vm.activeBranchId ? const Color(0xFF15803D) : const Color(0xFF0284C7),
                ),
                title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                trailing: b.id == vm.activeBranchId
                    ? const PosStatusBadge(label: 'Aktif', color: Color(0xFF15803D), compact: true)
                    : null,
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await vm.switchActiveBranch(b.id);
                  if (context.mounted) PosToast.show(context, 'Cabang beralih ke ${b.name}.');
                },
              ),
          ],
        ),
      ),
    );
  }
}
