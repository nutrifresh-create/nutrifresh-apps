import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/pos_permission_helper.dart';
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
import 'pos_kelola_advanced_sheets.dart';
import 'pos_kelola_crm_sheets.dart';
import 'pos_kelola_settings_sheets.dart';

/// Tab 5: Kelola Modern (Pelanggan & Promosi Visual Grid, Pengaturan Toko,
/// Printer Thermal, Keamanan Owner, Tampilan, Perizinan & Update APK).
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

class _PosKelolaTabViewState extends State<PosKelolaTabView>
    with WidgetsBindingObserver {
  final _storage = PosStorageService.instance;
  Map<Permission, PermissionStatus> _perms = {};
  bool _batteryOk = true;
  bool _checkingUpd = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPerms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadPerms();
    }
  }

  Future<void> _loadPerms() async {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile) return;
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
    final activeSlides = vm.settings.promoSlides.where((e) => e['active'] != false).length;
    final activeVouchers = vm.promoCodes.where((e) => e.active).length;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 124),
      children: [
        // Banner Pengingat Backup 7 Hari (Khusus Strict Owner)
        if (vm.needsBackupReminder) ...[
          PosCard(
            padding: const EdgeInsets.all(13),
            radius: 18,
            tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.2 : 0.1),
            borderColor: const Color(0xFFD97706).withValues(alpha: 0.4),
            child: Row(
              children: [
                const PosSquircleIcon(icon: Icons.backup_rounded, color: Color(0xFFD97706), size: 38, iconSize: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Waktunya Backup Data Mingguan!',
                        style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900, color: Color(0xFFB45309)),
                      ),
                      Text(
                        vm.daysSinceLastBackup < 0
                            ? 'Belum pernah unduh backup JSON di perangkat ini.'
                            : 'Terakhir backup ${vm.daysSinceLastBackup} hari yang lalu.',
                        style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PosPillChip(
                  label: 'Backup',
                  icon: Icons.download_rounded,
                  selected: true,
                  color: const Color(0xFFD97706),
                  compact: true,
                  onTap: () => PosOwnerMaintenanceSheet.show(context, vm: vm),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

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
                            radius: 26,
                            backgroundColor: Colors.white,
                            child: Text(
                              (vm.profile?.name.isNotEmpty == true ? vm.profile!.name[0] : 'P')
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF0F766E),
                                fontSize: 21,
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
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.20),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        vm.profile?.role ?? 'Staff',
                                        style: const TextStyle(
                                          color: Color(0xFFD1FAE5),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (vm.isStrictOwner)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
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
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_rounded,
                                    color: Colors.white,
                                    size: 17,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    vm.isStrictOwner ? 'Kunci' : 'PIN',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.storefront_rounded, color: Color(0xFFD1FAE5), size: 18),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vm.activeBranch.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.6,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    'Akses Modal/HPP: ${vm.canSeeHpp ? 'Terbuka (Strict Owner)' : 'Disembunyikan Otomatis'}',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: NfBotanicalLineArtPainter(phase: 0.4, opacity: 0.14),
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
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    PosSquircleIcon(
                      icon: Icons.point_of_sale_rounded,
                      color: liveShift.isOpen ? const Color(0xFF15803D) : const Color(0xFFD97706),
                      size: 38,
                      iconSize: 19,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Laci Kas & Shift Kasir',
                        style: TextStyle(fontSize: 14.8, fontWeight: FontWeight.w900),
                      ),
                    ),
                    PosStatusBadge(
                      label: liveShift.isOpen ? 'SHIFT BUKA' : 'SHIFT TUTUP',
                      color: liveShift.isOpen ? const Color(0xFF15803D) : const Color(0xFFD97706),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (liveShift.isOpen) ...[
                  NfRollingPrice(
                    amount: liveShift.expectedCash,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _MiniStatPill(label: 'Modal', value: formatShortRupiah(liveShift.initialCash), color: const Color(0xFF0284C7)),
                      const SizedBox(width: 6),
                      _MiniStatPill(label: 'Tunai', value: '+${formatShortRupiah(liveShift.cashSales)}', color: const Color(0xFF15803D)),
                      const SizedBox(width: 6),
                      _MiniStatPill(label: 'Keluar', value: '-${formatShortRupiah(liveShift.cashExpenses)}', color: NfColors.danger),
                    ],
                  ),
                  const SizedBox(height: 14),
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
                    'Buka shift terlebih dahulu agar kasir dapat memproses transaksi tunai maupun non-tunai.',
                    style: TextStyle(fontSize: 12.2, color: muted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  PosGradientButton(
                    label: 'Buka Shift Kasir',
                    icon: Icons.play_arrow_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 46,
                    onTap: () => PosShiftModals.showOpenShift(context, vm),
                  ),
                ],
                if (vm.shiftLogs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final lastShift = vm.shiftLogs.first;
                        try {
                          await vm.printShiftReceipt(lastShift);
                          if (context.mounted) {
                            PosToast.show(context, 'Laporan shift terakhir (${lastShift.cashier}) dicetak!');
                          }
                        } catch (e) {
                          if (context.mounted) {
                            PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
                          }
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(40),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 16),
                      label: Text(
                        'Cetak Ulang Shift Terakhir (${formatShortDateId(vm.shiftLogs.first.closedAt)})',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 18),
        // 3. Kelompok Visual Grid: Pelanggan, Member & Promosi
        const PosSectionHeader(
          title: 'Pelanggan & Promosi',
          subtitle: 'Ketuk kartu untuk kelola member, promo & tampilan katalog',
          color: Color(0xFFD97706),
        ),
        const SizedBox(height: 10),
        NfStaggeredEntrance(
          index: 2,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _KelolaHeroTile(
                      icon: Icons.card_membership_rounded,
                      color: const Color(0xFF0F766E),
                      title: 'Member CRM',
                      metric: '${vm.members.length}',
                      metricUnit: 'Kontak',
                      subtitle: 'Poin, tier & reset PIN',
                      onTap: () => PosMembersSheet.show(context, vm: vm),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _KelolaHeroTile(
                      icon: Icons.confirmation_number_rounded,
                      color: const Color(0xFFDB2777),
                      title: 'Voucher & Poin',
                      metric: '$activeVouchers',
                      metricUnit: 'Aktif • ${vm.pointRewards.length} Hadiah',
                      subtitle: 'Kode promo & tukar poin',
                      onTap: () => PosPromoVouchersSheet.show(context, vm: vm),
                    ),
                  ),
                ],
              ),
              if (vm.canStoreMgmt) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _KelolaHeroTile(
                        icon: Icons.photo_size_select_actual_rounded,
                        color: const Color(0xFFEA580C),
                        title: 'Banner Studio',
                        metric: '$activeSlides',
                        metricUnit: 'Slide Aktif',
                        subtitle: 'Banner, jadwal & ticker',
                        onTap: () => PosBannerStudioSheet.show(context, vm: vm),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _KelolaHeroTile(
                        icon: Icons.notifications_active_rounded,
                        color: const Color(0xFF0284C7),
                        title: 'Push Notif APK',
                        metric: 'Gratis',
                        metricUnit: '+ WA Relay',
                        subtitle: 'Notif promo ke HP Customer',
                        onTap: () => PosPushBroadcastSheet.show(context, vm: vm),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _KelolaActionCard(
                  icon: Icons.campaign_rounded,
                  color: const Color(0xFF15803D),
                  title: 'WA Broadcast Auto-Sender PC',
                  subtitle: 'Antrekan pesan massal WA dengan variabel {nama}/{poin}',
                  badge: vm.pendingWaBroadcastCount > 0
                      ? '${vm.pendingWaBroadcastCount} Antre'
                      : '20–100/sesi',
                  onTap: () => PosWaBroadcastSheet.show(context, vm: vm),
                ),
              ],
              const SizedBox(height: 10),
              _KelolaActionCard(
                icon: Icons.storefront_rounded,
                color: const Color(0xFF7C3AED),
                title: 'Mitra Reseller',
                subtitle: 'Daftar agen & lapak langganan (otomatis dapat harga Reseller di Kasir)',
                badge: '${vm.resellers.length} Mitra',
                onTap: () => PosResellersSheet.show(context, vm: vm),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),
        // 4. Kelompok: Toko, Printer & Keamanan
        const PosSectionHeader(
          title: 'Toko, Printer & Pengaturan',
          subtitle: 'Konfigurasi struk, QRIS, peta & perangkat kasir',
          color: Color(0xFF0F766E),
        ),
        const SizedBox(height: 10),
        NfStaggeredEntrance(
          index: 3,
          child: Column(
            children: [
              if (vm.canStoreMgmt)
                _KelolaActionCard(
                  icon: Icons.store_rounded,
                  color: const Color(0xFF0F766E),
                  title: 'Profil Toko, QRIS, Struk & Poin',
                  subtitle: '${vm.settings.storeName} • Atur struk, bank & poin',
                  badge: 'QRIS ${vm.settings.qrisActiveBank.toUpperCase()}',
                  onTap: () => PosStoreSettingsSheet.show(context, vm: vm),
                ),
              _KelolaActionCard(
                icon: Icons.print_rounded,
                color: const Color(0xFF0284C7),
                title: 'Printer Thermal Bluetooth & Suara',
                subtitle: vm.savedPrinter != null
                    ? '${vm.savedPrinter!.name} • Kertas ${vm.thermalWidth} • ${vm.autoPrint ? 'Auto-Print' : 'Manual'}'
                    : 'Hubungkan printer kasir 58mm / 80mm',
                badge: vm.printerConnected ? 'Terhubung' : 'Atur',
                badgeColor: vm.printerConnected ? const Color(0xFF15803D) : const Color(0xFFD97706),
                onTap: () => PosPrinterSheet.show(context, vm),
              ),
              if (vm.isStrictOwner) ...[
                _KelolaActionCard(
                  icon: Icons.location_on_rounded,
                  color: const Color(0xFF059669),
                  title: 'Profil Cabang, Pin GPS & 6 Tarif Ongkir',
                  subtitle: '${vm.activeBranch.name} • Dasar ${formatShortRupiah(vm.activeBranch.shippingBaseFee)} + ${formatShortRupiah(vm.activeBranch.shippingPerKmFee)}/km',
                  badge: vm.activeBranch.lat != null ? 'GPS Aktif' : 'Atur GPS',
                  badgeColor: vm.activeBranch.lat != null ? const Color(0xFF15803D) : const Color(0xFFD97706),
                  onTap: () => PosBranchShippingSheet.show(context, vm: vm),
                ),
                _KelolaActionCard(
                  icon: Icons.travel_explore_rounded,
                  color: const Color(0xFF059669),
                  title: 'Pencarian Peta TomTom & GMaps',
                  subtitle: 'Akurasi cari alamat, kantor & ruko di aplikasi Pelanggan',
                  badge: vm.settings.tomtomApiKey.isNotEmpty ? 'TomTom Aktif' : 'Pasang API',
                  badgeColor: vm.settings.tomtomApiKey.isNotEmpty
                      ? const Color(0xFF15803D)
                      : const Color(0xFFD97706),
                  onTap: () => _openMapApiKeysSheet(context, vm),
                ),
                if (vm.settings.branches.length > 1)
                  _KelolaActionCard(
                    icon: Icons.swap_horiz_rounded,
                    color: const Color(0xFFD97706),
                    title: 'Ganti Cabang Aktif',
                    subtitle: vm.activeBranch.name,
                    badge: '${vm.settings.branches.length} Gerai',
                    onTap: () => _pickBranch(context, vm),
                  ),
                _KelolaActionCard(
                  icon: Icons.badge_rounded,
                  color: const Color(0xFF0F766E),
                  title: 'Daftar Karyawan & GPS Absen Shift',
                  subtitle: '${vm.employees.length} staf aktif • Cek status PIN kasir & radius GPS toko',
                  badge: '${vm.employees.length} Staf',
                  onTap: () => PosEmployeesShiftSheet.show(context, vm: vm),
                ),
                _KelolaActionCard(
                  icon: Icons.admin_panel_settings_rounded,
                  color: const Color(0xFF4F46E5),
                  title: 'PIN Owner, Bersihkan Storage & Backup',
                  subtitle: 'Ubah PIN keamanan, hapus foto lama & unduh backup JSON',
                  badge: 'Owner',
                  onTap: () => PosOwnerMaintenanceSheet.show(context, vm: vm),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 18),
        // 5. Tampilan, Update & Perizinan
        const PosSectionHeader(
          title: 'Tampilan & Perangkat',
          color: Color(0xFF4F46E5),
        ),
        const SizedBox(height: 10),
        NfStaggeredEntrance(
          index: 4,
          child: PosCard(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(icon: Icons.tablet_android_rounded, color: Color(0xFF0F766E)),
                  title: const Text('Mode Perangkat Toko (PIN Kasir)', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    vm.storeTerminalMode
                        ? 'Aktif — Kasir bergantian masuk pakai PIN 4 digit di tablet ini'
                        : 'Nonaktif — 1 akun Google pribadi di HP ini',
                    style: TextStyle(fontSize: 11.4, color: muted),
                  ),
                  value: vm.storeTerminalMode,
                  onChanged: (v) async {
                    await vm.setStoreTerminalMode(v);
                    if (context.mounted) {
                      PosToast.show(
                        context,
                        v
                            ? 'Mode Perangkat Toko (PIN Kasir) diaktifkan!'
                            : 'Mode Perangkat Toko dinonaktifkan.',
                      );
                    }
                  },
                ),
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(icon: Icons.dark_mode_rounded, color: Color(0xFF4F46E5)),
                  title: const Text('Mode Gelap (Dark Obsidian)', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w800)),
                  subtitle: Text(isDark ? 'Tema Dark aktif' : 'Tema Natural aktif', style: TextStyle(fontSize: 11.4, color: muted)),
                  value: isDark,
                  onChanged: (_) => widget.onToggleTheme(),
                ),
                const Divider(height: 1, indent: 68),
                SwitchListTile.adaptive(
                  secondary: const PosSquircleIcon(icon: Icons.motion_photos_off_rounded, color: Color(0xFF0284C7)),
                  title: const Text('Kurangi Gerakan (Hemat Baterai)', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w800)),
                  subtitle: Text('Mempersingkat animasi layar untuk tablet lama', style: TextStyle(fontSize: 11.4, color: muted)),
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
                    title: const Text('Update Aplikasi POS (APK)', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      _checkingUpd
                          ? 'Memeriksa rilis terbaru...'
                          : 'Versi v${PosConfig.appVersion} • Perbarui langsung di dalam app',
                      style: TextStyle(fontSize: 11.4, color: muted),
                    ),
                    trailing: const PosStatusBadge(label: 'Cek', color: Color(0xFF15803D), compact: true),
                    onTap: _checkUpdate,
                  ),
                ],
              ],
            ),
          ),
        ),

        if (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS)) ...[
          const SizedBox(height: 16),
          const PosSectionHeader(title: 'Perizinan Perangkat Kasir', color: Color(0xFF0284C7)),
          const SizedBox(height: 8),
          PosCard(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              children: [
                _permRow(
                  icon: Icons.notifications_active_rounded,
                  title: 'Notifikasi Pesanan Masuk',
                  subtitle: 'Agar alarm & pop-up order online masuk seketika',
                  ok: _perms[Permission.notification]?.isGranted == true,
                  onTap: () async {
                    await PosPermissionHelper.requestOrOpenDirect(
                      Permission.notification,
                    );
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.camera_alt_rounded,
                  title: 'Kamera Scanner Barcode & Bukti Bayar',
                  subtitle: 'Untuk scan barcode timbangan & foto struk',
                  ok: _perms[Permission.camera]?.isGranted == true,
                  onTap: () async {
                    await PosPermissionHelper.requestOrOpenDirect(
                      Permission.camera,
                    );
                    await _loadPerms();
                  },
                ),
                const Divider(height: 1, indent: 64),
                _permRow(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Baterai Tanpa Batas (Anti-Delay)',
                  subtitle: 'Mencegah Android menidurkan koneksi kasir',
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

        const SizedBox(height: 18),
        NfPressScale(
          onTap: widget.onLogout,
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              color: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: NfColors.danger.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.logout_rounded, color: NfColors.danger, size: 20),
                const SizedBox(width: 8),
                Text(
                  vm.storeTerminalMode ? 'Kunci Layar & Ganti Kasir (PIN)' : 'Keluar dari Akun POS',
                  style: const TextStyle(
                    color: NfColors.danger,
                    fontSize: 13.6,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'NutriFresh POS Native • v${PosConfig.appVersion} (Build ${PosConfig.buildNumber})',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _permRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool ok,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final tone = ok ? const Color(0xFF15803D) : const Color(0xFFD97706);
    return ListTile(
      leading: PosSquircleIcon(icon: icon, color: tone, size: 38, iconSize: 19, radius: 12),
      title: Text(title, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 11, color: muted)),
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
            padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + bottomPad + 24),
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
                    const PosSquircleIcon(icon: Icons.travel_explore_rounded, color: Color(0xFF059669)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Pengaturan Pencarian Peta', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                          Text('Sinkron langsung ke Katalog Pelanggan', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: isDark ? 0.20 : 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.30)),
                  ),
                  child: Text(
                    'TomTom Search API 100% gratis 2.500 pencarian/hari tanpa kartu kredit & tanpa deposit! Daftar di developer.tomtom.com lalu tempel API Key di bawah agar pencarian kantor, bank & ruko di aplikasi Customer jauh lebih akurat.',
                    style: TextStyle(fontSize: 11.8, height: 1.45, color: muted),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ttCtrl,
                  obscureText: !showTt,
                  decoration: InputDecoration(
                    labelText: 'TomTom Search API Key (Gratis Rp 0)',
                    hintText: 'Tempel API Key dari developer.tomtom.com',
                    prefixIcon: const Icon(Icons.vpn_key_rounded, size: 19),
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
                    prefixIcon: const Icon(Icons.map_rounded, size: 19),
                    suffixIcon: IconButton(
                      icon: Icon(showGm ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setS(() => showGm = !showGm),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                PosGradientButton(
                  label: saving ? 'Menyimpan...' : 'Simpan & Sinkronkan ke Katalog',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 48,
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
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.paddingOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pilih Cabang Aktif POS', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final b in vm.settings.branches)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: NfPressScale(
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await vm.switchActiveBranch(b.id);
                    if (context.mounted) PosToast.show(context, 'Cabang beralih ke ${b.name}.');
                  },
                  child: PosCard(
                    padding: const EdgeInsets.all(13),
                    radius: 18,
                    tintColor: b.id == vm.activeBranchId
                        ? (Theme.of(ctx).brightness == Brightness.dark
                            ? Color.lerp(NfColors.cardDark, const Color(0xFF15803D), 0.16)
                            : Color.lerp(Colors.white, const Color(0xFF15803D), 0.08))
                        : null,
                    borderColor: b.id == vm.activeBranchId
                        ? const Color(0xFF15803D).withValues(alpha: 0.45)
                        : null,
                    child: Row(
                      children: [
                        PosSquircleIcon(
                          icon: Icons.storefront_rounded,
                          color: b.id == vm.activeBranchId
                              ? const Color(0xFF15803D)
                              : const Color(0xFF0284C7),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(b.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                        ),
                        if (b.id == vm.activeBranchId)
                          const PosStatusBadge(label: 'Aktif', color: Color(0xFF15803D), compact: true),
                      ],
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

class _MiniStatPill extends StatelessWidget {
  const _MiniStatPill({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
            ),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _KelolaHeroTile extends StatelessWidget {
  const _KelolaHeroTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.metric,
    required this.metricUnit,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String metric;
  final String metricUnit;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      scale: 0.97,
      onTap: onTap,
      child: PosCard(
        padding: const EdgeInsets.all(14),
        radius: 22,
        tintColor: isDark
            ? Color.lerp(NfColors.cardDark, color, 0.16)
            : Color.lerp(Colors.white, color, 0.07),
        borderColor: color.withValues(alpha: isDark ? 0.34 : 0.22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PosSquircleIcon(icon: icon, color: color, size: 42, iconSize: 21, radius: 14),
                const Spacer(),
                Icon(Icons.arrow_forward_ios_rounded, size: 14, color: color.withValues(alpha: 0.7)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  metric,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: color, height: 1.0),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    metricUnit,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w800, color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _KelolaActionCard extends StatelessWidget {
  const _KelolaActionCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.badgeColor,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: NfPressScale(
        scale: 0.985,
        onTap: onTap,
        child: PosCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          radius: 20,
          child: Row(
            children: [
              PosSquircleIcon(icon: icon, color: color, size: 44, iconSize: 22, radius: 14),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (badge != null && badge!.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          PosStatusBadge(
                            label: badge!,
                            color: badgeColor ?? color,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.6, color: muted, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, size: 22, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
