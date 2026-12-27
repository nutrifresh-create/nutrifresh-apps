import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/office_permission_helper.dart';
import '../../../../core/services/office_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/office_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../data/services/office_native_bridges.dart';
import '../../../../data/services/office_storage_service.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';
import '../../shell/views/office_update_dialog.dart';

/// Pilar 5 — Pengaturan Pusat Office (5 Menu Rapi, Master-Detail di Tablet/PC & Pill-Switch di HP):
/// 1. Profil Toko & Cabang (Owner)
/// 2. Lokasi GPS & Jam Shift (Owner & HR)
/// 3. Jabatan POS & Matriks 11 Hak Akses Office (Owner & HR; Matriks Strict Owner)
/// 4. Keamanan Owner, API Key, Backup JSON, Perawatan Storage & Log Error (Strict Owner)
/// 5. Tampilan, Izin Perangkat, Update OTA & Portal (Semua Peran)
class OfficePengaturanTabView extends StatefulWidget {
  const OfficePengaturanTabView({
    super.key,
    required this.vm,
    required this.darkMode,
    required this.onToggleTheme,
    required this.onLogout,
    this.mobilePaneNotifier,
  });

  final OfficeViewModel vm;
  final bool darkMode;
  final VoidCallback onToggleTheme;
  final Future<void> Function() onLogout;
  final ValueNotifier<String?>? mobilePaneNotifier;

  @override
  State<OfficePengaturanTabView> createState() => _OfficePengaturanTabViewState();
}

class _OfficePengaturanTabViewState extends State<OfficePengaturanTabView> {
  static const Color _accent = Color(0xFF0F172A);

  String _activePane = 'aplikasi';
  String? _mobileSelectedPane; // null = daftar 5 kartu vertikal di HP
  String _lastSettingsSig = '';
  bool _saving = false;
  bool _checkingUpd = false;
  bool _capturingGps = false;
  bool _loadingStorage = false;
  bool _cleaningProofs = false;
  bool _loadingErrors = false;
  bool _backingUp = false;

  // Controllers Pane 1: Profil Toko & Cabang
  late final TextEditingController _waCtrl;
  late final TextEditingController _hoursCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _mapsUrlCtrl;
  late final TextEditingController _freeShipCtrl;
  late final TextEditingController _bankCtrl;
  late String _deliveryChannel;
  final _newBrCodeCtrl = TextEditingController();
  final _newBrNameCtrl = TextEditingController();

  // Controllers Pane 2: GPS & Jam Shift
  late final TextEditingController _latCtrl;
  late final TextEditingController _lngCtrl;
  late final TextEditingController _radCtrl;
  late final TextEditingController _s1StartCtrl;
  late final TextEditingController _s1EndCtrl;
  late final TextEditingController _s2StartCtrl;
  late final TextEditingController _s2EndCtrl;
  late final TextEditingController _lateTolCtrl;

  // State Pane 3: Matriks 11 Hak Akses Office
  late Map<String, Set<String>> _matrixDraft;

  // Controllers Pane 4: Keamanan, API Keys, Storage & Error Logs
  late final TextEditingController _ownerEmailCtrl;
  final _ownerPinCtrl = TextEditingController();
  late final TextEditingController _gmapsKeyCtrl;
  late final TextEditingController _tomtomKeyCtrl;
  bool _showGmapsKey = false;
  bool _showTomtomKey = false;
  int _cleanupMonths = 6;
  OfficeStorageStats? _storageStats;
  List<OfficeErrorLog>? _errorLogs;

  // State Pane 5: Izin Perangkat
  bool? _batteryIgnored;

  @override
  void initState() {
    super.initState();
    final vm = widget.vm;
    final s = vm.settings;
    _activePane = vm.isStrictOwner ? 'toko' : (vm.canManageHr ? 'gps' : 'aplikasi');

    _waCtrl = TextEditingController(text: s.waNumber);
    _hoursCtrl = TextEditingController(text: s.shopHours);
    _addrCtrl = TextEditingController(text: s.shopAddress);
    _mapsUrlCtrl = TextEditingController(text: s.gmapsUrl);
    _freeShipCtrl = TextEditingController(text: formatIntThousands(s.freeShippingMinOrder));
    _bankCtrl = TextEditingController(text: s.bankTransferInfo);
    _deliveryChannel = OfficeStoreSettings.normalizeDeliveryChannel(s.defaultDeliveryChannel);

    _latCtrl = TextEditingController(text: s.storeLat.toStringAsFixed(6));
    _lngCtrl = TextEditingController(text: s.storeLng.toStringAsFixed(6));
    _radCtrl = TextEditingController(text: '${s.storeRadiusMeters}');
    _s1StartCtrl = TextEditingController(text: s.shift1Start);
    _s1EndCtrl = TextEditingController(text: s.shift1End);
    _s2StartCtrl = TextEditingController(text: s.shift2Start);
    _s2EndCtrl = TextEditingController(text: s.shift2End);
    _lateTolCtrl = TextEditingController(text: '${s.lateToleranceMinutes}');

    _matrixDraft = {
      'bendahara': Set<String>.from(vm.config.menuAccess['bendahara'] ?? kDefaultOfficeMenuAccess['bendahara']!),
      'hr': Set<String>.from(vm.config.menuAccess['hr'] ?? kDefaultOfficeMenuAccess['hr']!),
    };

    _ownerEmailCtrl = TextEditingController(text: s.ownerEmail.isNotEmpty ? s.ownerEmail : (vm.profile?.email ?? ''));
    _gmapsKeyCtrl = TextEditingController(text: s.googleMapsApiKey);
    _tomtomKeyCtrl = TextEditingController(text: s.tomtomApiKey);
    _lastSettingsSig = _buildSettingsSig(vm);
    vm.addListener(_onVmChanged);
    widget.mobilePaneNotifier?.addListener(_onExternalMobilePaneChanged);

    _checkBatteryStatus();
  }

  void _onExternalMobilePaneChanged() {
    final ext = widget.mobilePaneNotifier?.value;
    if (mounted && ext != _mobileSelectedPane) {
      setState(() => _mobileSelectedPane = ext);
    }
  }

  void _setMobileSelectedPane(String? key) {
    setState(() {
      _mobileSelectedPane = key;
      if (key != null) _activePane = key;
    });
    if (widget.mobilePaneNotifier != null && widget.mobilePaneNotifier!.value != key) {
      widget.mobilePaneNotifier!.value = key;
    }
  }

  String _buildSettingsSig(OfficeViewModel vm) {
    final s = vm.settings;
    final b = (vm.config.menuAccess['bendahara'] ?? const <String>[]).join(',');
    final h = (vm.config.menuAccess['hr'] ?? const <String>[]).join(',');
    return '${s.waNumber}|${s.shopHours}|${s.shopAddress}|${s.gmapsUrl}|${s.freeShippingMinOrder}|${s.bankTransferInfo}|${s.defaultDeliveryChannel}|${s.storeLat}|${s.storeLng}|${s.storeRadiusMeters}|${s.shift1Start}|${s.shift1End}|${s.shift2Start}|${s.shift2End}|${s.lateToleranceMinutes}|${s.ownerEmail}|${s.googleMapsApiKey}|${s.tomtomApiKey}|$b|$h';
  }

  void _onVmChanged() {
    if (!mounted || _saving) return;
    final vm = widget.vm;
    final nextSig = _buildSettingsSig(vm);
    if (nextSig == _lastSettingsSig) return;
    _lastSettingsSig = nextSig;
    final s = vm.settings;
    setState(() {
      _waCtrl.text = s.waNumber;
      _hoursCtrl.text = s.shopHours;
      _addrCtrl.text = s.shopAddress;
      _mapsUrlCtrl.text = s.gmapsUrl;
      _freeShipCtrl.text = formatIntThousands(s.freeShippingMinOrder);
      _bankCtrl.text = s.bankTransferInfo;
      _deliveryChannel = OfficeStoreSettings.normalizeDeliveryChannel(s.defaultDeliveryChannel);
      _latCtrl.text = s.storeLat.toStringAsFixed(6);
      _lngCtrl.text = s.storeLng.toStringAsFixed(6);
      _radCtrl.text = '${s.storeRadiusMeters}';
      _s1StartCtrl.text = s.shift1Start;
      _s1EndCtrl.text = s.shift1End;
      _s2StartCtrl.text = s.shift2Start;
      _s2EndCtrl.text = s.shift2End;
      _lateTolCtrl.text = '${s.lateToleranceMinutes}';
      _matrixDraft = {
        'bendahara': Set<String>.from(vm.config.menuAccess['bendahara'] ?? kDefaultOfficeMenuAccess['bendahara']!),
        'hr': Set<String>.from(vm.config.menuAccess['hr'] ?? kDefaultOfficeMenuAccess['hr']!),
      };
      _ownerEmailCtrl.text = s.ownerEmail.isNotEmpty ? s.ownerEmail : (vm.profile?.email ?? '');
      _gmapsKeyCtrl.text = s.googleMapsApiKey;
      _tomtomKeyCtrl.text = s.tomtomApiKey;
    });
  }

  @override
  void didUpdateWidget(covariant OfficePengaturanTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vm != widget.vm) {
      oldWidget.vm.removeListener(_onVmChanged);
      widget.vm.addListener(_onVmChanged);
      _onVmChanged();
    }
    if (oldWidget.mobilePaneNotifier != widget.mobilePaneNotifier) {
      oldWidget.mobilePaneNotifier?.removeListener(_onExternalMobilePaneChanged);
      widget.mobilePaneNotifier?.addListener(_onExternalMobilePaneChanged);
    }
  }

  static String _humanPosTabLabel(String key) {
    switch (key.trim().toLowerCase()) {
      case 'absensi':
        return 'Absensi';
      case 'kasir':
        return 'Kasir';
      case 'pesanan':
        return 'Pesanan';
      case 'stok':
        return 'Stok';
      case 'laporan':
        return 'Laporan';
      case 'karyawan_absensi':
        return 'Tim & Absensi';
      case 'member_promo':
        return 'Member & Promo';
      case 'pengaturan':
        return 'Pengaturan';
      default:
        return key;
    }
  }

  Future<void> _pickShiftTime(TextEditingController ctrl, String title) async {
    final parts = ctrl.text.trim().split(':');
    final initH = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 7).clamp(0, 23) : 7;
    final initM = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;
    final picked = await showTimePicker(
      context: context,
      helpText: title,
      initialTime: TimeOfDay(hour: initH, minute: initM),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() => ctrl.text = '$hh:$mm');
    }
  }

  Future<void> _checkBatteryStatus() async {
    if (kIsWeb) return;
    final ok = await OfficeNativeBridges.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _batteryIgnored = ok);
  }

  @override
  void dispose() {
    widget.vm.removeListener(_onVmChanged);
    widget.mobilePaneNotifier?.removeListener(_onExternalMobilePaneChanged);
    _waCtrl.dispose();
    _hoursCtrl.dispose();
    _addrCtrl.dispose();
    _mapsUrlCtrl.dispose();
    _freeShipCtrl.dispose();
    _bankCtrl.dispose();
    _newBrCodeCtrl.dispose();
    _newBrNameCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _radCtrl.dispose();
    _s1StartCtrl.dispose();
    _s1EndCtrl.dispose();
    _s2StartCtrl.dispose();
    _s2EndCtrl.dispose();
    _lateTolCtrl.dispose();
    _ownerEmailCtrl.dispose();
    _ownerPinCtrl.dispose();
    _gmapsKeyCtrl.dispose();
    _tomtomKeyCtrl.dispose();
    super.dispose();
  }

  List<({String key, String label, String subtitle, IconData icon, Color color})> _allowedPanes() {
    final vm = widget.vm;
    final list = <({String key, String label, String subtitle, IconData icon, Color color})>[];
    if (vm.isStrictOwner) {
      list.add((
        key: 'toko',
        label: 'Toko & Cabang',
        subtitle: 'Profil WA, alamat, kanal kirim, rekening & daftar cabang',
        icon: Icons.storefront_rounded,
        color: const Color(0xFF0F766E),
      ));
    }
    if (vm.isStrictOwner || vm.canManageHr) {
      list.add((
        key: 'gps',
        label: 'GPS & Jam Shift',
        subtitle: 'Titik koordinat toko, radius absen & jam Shift 1 / Shift 2',
        icon: Icons.my_location_rounded,
        color: const Color(0xFF0284C7),
      ));
      list.add((
        key: 'akses',
        label: 'Jabatan & Hak Akses',
        subtitle: 'Bagian/role POS & matriks 11 hak akses menu Office',
        icon: Icons.admin_panel_settings_rounded,
        color: const Color(0xFF7C3AED),
      ));
    }
    if (vm.isStrictOwner) {
      list.add((
        key: 'keamanan',
        label: 'Keamanan & Sistem',
        subtitle: 'Gmail & PIN Owner, API Key Peta, Backup JSON, Kuota & Log Error',
        icon: Icons.security_rounded,
        color: const Color(0xFFDC2626),
      ));
    }
    list.add((
      key: 'aplikasi',
      label: 'Aplikasi, Tema & Portal',
      subtitle: 'Tema Natural/Gelap, Izin HP, Cek Update, Katalog & Keluar Akun',
      icon: Icons.tune_rounded,
      color: const Color(0xFF0F172A),
    ));
    return list;
  }

  Future<void> _captureCurrentGps() async {
    final allowed = await OfficePermissionHelper.ensureLocation(
      context,
      subtitle: 'Lokasi dipakai untuk mengambil koordinat toko cabang secara otomatis.',
    );
    if (!allowed || !mounted) return;
    setState(() => _capturingGps = true);
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      setState(() {
        _latCtrl.text = pos.latitude.toStringAsFixed(6);
        _lngCtrl.text = pos.longitude.toStringAsFixed(6);
      });
      OfficeToast.show(context, 'Titik GPS saat ini diambil! Ketuk Simpan GPS & Jam Shift.', isSuccess: true);
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal mengambil GPS: $e', isError: true);
    } finally {
      if (mounted) setState(() => _capturingGps = false);
    }
  }

  Future<void> _showCustomRoleSheet({int? editIndex, OfficeCustomRole? editing}) async {
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final pickedTabs = Set<String>.from(
      editing?.tabs ?? const ['absensi', 'kasir', 'pesanan', 'stok', 'laporan', 'pengaturan'],
    );
    final pickedPerms = Set<String>.from(
      editing != null ? editing.permissions : const ['stock_opname_waste', 'manual_discount_cart'],
    );
    bool saving = false;

    const permGroups = <({
      String title,
      Color color,
      List<({String key, String label, String desc})> items,
    })>[
      (
        title: 'Perangkat & Meja Kasir',
        color: Color(0xFF0F766E),
        items: [
          (
            key: 'kasir_on_phone',
            label: 'Tab Kasir & Shift di HP (Mobile)',
            desc: 'Jika MATI: login di HP otomatis tanpa Tab Kasir & Shift agar tidak mengganggu PC Kasir (di PC/Tablet tetap normal)',
          ),
        ],
      ),
      (
        title: 'Harga & Promo',
        color: Color(0xFF15803D),
        items: [
          (key: 'edit_price', label: 'Edit Harga Jual', desc: 'Ubah harga jual satuan, daftar harga cepat & edit massal'),
          (key: 'manage_obral', label: 'Promo Obral & Grade B', desc: 'Turunkan harga obral & pecah stok Grade B'),
        ],
      ),
      (
        title: 'Produk & Stok',
        color: Color(0xFF0284C7),
        items: [
          (key: 'manage_products', label: 'Kelola Master Produk', desc: 'Tambah/edit/hapus produk, arsipkan/aktifkan & hapus supplier'),
          (key: 'opening_stock', label: 'Input Saldo Awal Stok', desc: 'Isi stok fisik riil massal 1 layar (Reset Trial tetap khusus Owner)'),
          (key: 'stock_opname_waste', label: 'Stock Opname & Waste', desc: 'Timbang ulang/opname, catat buah rusak & pemakaian bahan'),
        ],
      ),
      (
        title: 'Transaksi & Kas',
        color: Color(0xFFD97706),
        items: [
          (key: 'void_return', label: 'VOID Nota & Retur', desc: 'Batalkan transaksi, retur pelanggan & VOID kas/waste/produksi'),
          (key: 'manual_discount_cart', label: 'Diskon Manual di Kasir', desc: 'Beri diskon manual langsung pada keranjang transaksi kasir'),
        ],
      ),
      (
        title: 'CRM, Toko & Laporan',
        color: Color(0xFF7C3AED),
        items: [
          (key: 'manage_crm', label: 'Kelola Member, Voucher & Poin', desc: 'Edit member/reseller, reset PIN member, kode promo & hadiah poin'),
          (key: 'manage_store_settings', label: 'Pengaturan Toko & Broadcast', desc: 'Profil cabang, banner katalog customer, QRIS statis & broadcast'),
          (key: 'export_reports', label: 'Ekspor Laporan Excel (.xlsx)', desc: 'Unduh laporan Excel 14-sheet, Durian & keluar-masuk dari POS'),
        ],
      ),
    ];

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
                  child: Column(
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
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              editing == null ? 'Tambah Bagian / Role POS' : 'Edit Bagian: ${editing.name}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nama Jabatan / Bagian',
                            hintText: 'Mis. Admin Marketplace',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '1. Tab Utama POS yang Tampil (Absensi selalu aktif)',
                          style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900, color: muted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            for (final item in const [
                              ('kasir', 'Kasir'),
                              ('pesanan', 'Pesanan'),
                              ('stok', 'Stok'),
                              ('laporan', 'Laporan'),
                              ('pengaturan', 'Kelola / Pengaturan'),
                            ])
                              OfficePillChip(
                                label: item.$2,
                                selected: pickedTabs.contains(item.$1),
                                compact: true,
                                color: const Color(0xFF0F766E),
                                onTap: () => setModal(() {
                                  if (pickedTabs.contains(item.$1)) {
                                    pickedTabs.remove(item.$1);
                                  } else {
                                    pickedTabs.add(item.$1);
                                  }
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '2. Izin Aksi Rinci (${pickedPerms.length}/${kAllPosPermissionKeys.length} aktif)',
                                style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900, color: muted),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setModal(() {
                                if (pickedPerms.length == kAllPosPermissionKeys.length) {
                                  pickedPerms.clear();
                                } else {
                                  pickedPerms.addAll(kAllPosPermissionKeys);
                                }
                              }),
                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                              child: Text(
                                pickedPerms.length == kAllPosPermissionKeys.length
                                    ? 'Kosongkan'
                                    : 'Pilih Semua',
                                style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final grp in permGroups) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 6, bottom: 5),
                            child: Text(
                              grp.title.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10.2,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                                color: grp.color,
                              ),
                            ),
                          ),
                          for (final item in grp.items)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setModal(() {
                                if (pickedPerms.contains(item.key)) {
                                  pickedPerms.remove(item.key);
                                } else {
                                  pickedPerms.add(item.key);
                                }
                              }),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: pickedPerms.contains(item.key)
                                      ? grp.color.withValues(alpha: isDark ? 0.18 : 0.08)
                                      : (isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: pickedPerms.contains(item.key)
                                        ? grp.color.withValues(alpha: 0.45)
                                        : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06)),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      pickedPerms.contains(item.key)
                                          ? Icons.check_box_rounded
                                          : Icons.check_box_outline_blank_rounded,
                                      size: 20,
                                      color: pickedPerms.contains(item.key) ? grp.color : muted,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.label,
                                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                                          ),
                                          Text(
                                            item.desc,
                                            style: TextStyle(fontSize: 10.4, color: muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            '🔒 Pengaman Khusus Owner (tetap terkunci PIN Owner): Lihat/Ubah HPP Modal, Verifikasi & VOID Kulakan, Pelunasan Tempo, VOID Shift, Reset Stok Trial, Audit Trail, & Backup Sistem.',
                            style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    10,
                    20,
                    MediaQuery.viewInsetsOf(ctx).bottom + 18,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                  child: OfficeGradientButton(
                    label: 'Simpan Role & Sinkron ke POS',
                    icon: Icons.check_rounded,
                    colors: const [Color(0xFF0F172A), Color(0xFF0369A1)],
                    loading: saving,
                    onTap: () async {
                      setModal(() => saving = true);
                      try {
                        await widget.vm.saveCustomRole(
                          editIndex: editIndex,
                          name: nameCtrl.text,
                          tabs: pickedTabs.toList(),
                          permissions: pickedPerms.toList(),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          OfficeToast.show(
                            context,
                            'Role POS & izin aksi disimpan — langsung aktif real-time di POS!',
                            isSuccess: true,
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) OfficeToast.show(ctx, '$e', isError: true);
                      } finally {
                        if (ctx.mounted) setModal(() => saving = false);
                      }
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _checkUpdate() async {
    if (kIsWeb) {
      if (mounted) {
        OfficeToast.show(
          context,
          'Versi Web (v${OfficeConfig.appVersion}) selalu otomatis terbaru dari server. Muat ulang browser jika perlu menyegarkan cache.',
          isSuccess: true,
        );
      }
      return;
    }
    setState(() => _checkingUpd = true);
    try {
      final info = await OfficeUpdateService.instance.checkForUpdate(respectSnooze: false);
      if (!mounted) return;
      if (info != null && info.hasUpdate) {
        await OfficeUpdateDialog.show(context, info: info);
      } else {
        await OfficeUpdateDialog.showUpToDate(
          context,
          localVersionName: info?.localVersionName ?? OfficeConfig.appVersion,
          localVersionCode: info?.localVersionCode ?? OfficeConfig.buildNumber,
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal memeriksa update: $e', isError: true);
    } finally {
      if (mounted) setState(() => _checkingUpd = false);
    }
  }

  Future<void> _downloadBackup() async {
    setState(() => _backingUp = true);
    try {
      final res = await widget.vm.downloadFullBackupJson();
      if (!mounted) return;
      await showOfficeDownloadSuccessSheet(
        context,
        file: res.file,
        bytes: res.bytes,
        title: 'Backup JSON (${res.tableCount} tabel • ${res.totalRows} baris) Tersimpan!',
        shareText: 'Backup Penuh NutriFresh (${todayStrWib()} • ${res.tableCount} tabel, ${res.totalRows} baris)',
      );
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final panes = _allowedPanes();
    final activeKey = panes.any((p) => p.key == _activePane) ? _activePane : panes.first.key;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 820;
        if (isWide) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 248,
                  child: OfficeCard(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final p in panes) ...[
                          NfPressScale(
                            scale: 0.97,
                            onTap: () => setState(() => _activePane = p.key),
                            child: AnimatedContainer(
                              duration: NfMotion.d(const Duration(milliseconds: 200)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: BoxDecoration(
                                color: activeKey == p.key ? _accent : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Icon(p.icon, size: 18, color: activeKey == p.key ? Colors.white : p.color),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      p.label,
                                      style: TextStyle(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w800,
                                        color: activeKey == p.key ? Colors.white : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 80),
                    children: [_buildPaneContent(context, activeKey)],
                  ),
                ),
              ],
            ),
          );
        }

        // HP PORTRAIT: Daftar 5 Kartu Vertikal -> Drill-Down Detail + Tombol Kembali (1:1 Web!)
        final mobileKey = (_mobileSelectedPane != null && panes.any((p) => p.key == _mobileSelectedPane))
            ? _mobileSelectedPane
            : null;
        if (mobileKey == null) {
          return ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 116),
            children: [
              OfficeSectionHeader(
                title: 'Pengaturan Pusat Office',
                badge: '${panes.length} menu',
                subtitle: 'Pilih kategori pengaturan di bawah untuk mengelola sistem & aplikasi',
                color: _accent,
              ),
              const SizedBox(height: 12),
              for (final p in panes) ...[
                NfPressScale(
                  scale: 0.98,
                  onTap: () {
                    NfMotion.tap();
                    _setMobileSelectedPane(p.key);
                  },
                  child: OfficeCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        OfficeSquircleIcon(icon: p.icon, color: p.color, size: 42, iconSize: 21),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 2),
                              Text(
                                p.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.4, color: muted, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: muted, size: 22),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          );
        }

        final selectedMeta = panes.firstWhere((p) => p.key == mobileKey);
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 116),
          children: [
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _setMobileSelectedPane(null),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: const Text('Daftar Pengaturan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    selectedMeta.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: selectedMeta.color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildPaneContent(context, mobileKey),
          ],
        );
      },
    );
  }

  Widget _buildPaneContent(BuildContext context, String key) {
    switch (key) {
      case 'toko':
        return _buildTokoPane(context);
      case 'gps':
        return _buildGpsShiftPane(context);
      case 'akses':
        return _buildRolesAndMatrixPane(context);
      case 'keamanan':
        return _buildSecurityAndSystemPane(context);
      default:
        return _buildAppAndUpdatePane(context);
    }
  }

  // =========================================================================
  // PANE 1: PROFIL TOKO & CABANG (OWNER)
  // =========================================================================
  Widget _buildTokoPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'Profil Toko & Pengiriman',
                subtitle: 'Otomatis tersinkron ke Katalog Customer, Bio & Struk POS',
                color: Color(0xFF0F766E),
              ),
              const SizedBox(height: 14),
              TextField(controller: _waCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor WhatsApp Toko (628...)', prefixIcon: Icon(Icons.phone_rounded))),
              const SizedBox(height: 10),
              TextField(controller: _hoursCtrl, decoration: const InputDecoration(labelText: 'Jam Operasional Toko', prefixIcon: Icon(Icons.schedule_rounded))),
              const SizedBox(height: 10),
              TextField(controller: _addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat Lengkap Toko', prefixIcon: Icon(Icons.location_on_outlined))),
              const SizedBox(height: 10),
              TextField(controller: _mapsUrlCtrl, decoration: const InputDecoration(labelText: 'URL Google Maps Toko', prefixIcon: Icon(Icons.map_outlined))),
              const SizedBox(height: 10),
              // 2 opsi Kurir Default: Radio Card full-tappable (SlavaUX Ep. 09 — bukan dropdown 2 opsi!)
              const Text(
                'Kurir Default Pengiriman',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final opt in const [
                    (value: 'ojol', label: 'Ojol / Maxim', sub: 'Pihak Ketiga', icon: Icons.local_taxi_rounded),
                    (value: 'staff', label: 'Kurir Internal', sub: 'Staf Toko', icon: Icons.two_wheeler_rounded),
                  ]) ...[
                    if (opt.value == 'staff') const SizedBox(width: 8),
                    Expanded(
                      child: Builder(
                        builder: (ctx) {
                          final active =
                              OfficeStoreSettings.normalizeDeliveryChannel(_deliveryChannel) ==
                                  opt.value;
                          final isDark = Theme.of(ctx).brightness == Brightness.dark;
                          const c = Color(0xFF0F766E);
                          return NfPressScale(
                            onTap: () => setState(() => _deliveryChannel = opt.value),
                            child: AnimatedContainer(
                              duration: NfMotion.fast,
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                              decoration: BoxDecoration(
                                color: active
                                    ? c.withValues(alpha: isDark ? 0.24 : 0.09)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : const Color(0xFFF6F8F5)),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  width: active ? 1.8 : 1,
                                  color: active
                                      ? c
                                      : (isDark
                                          ? NfColors.hairlineDark
                                          : NfColors.hairlineLight),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    active
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.radio_button_off_rounded,
                                    size: 18,
                                    color: active ? c : null,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          opt.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w800,
                                            color: active ? c : null,
                                          ),
                                        ),
                                        Text(
                                          opt.sub,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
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
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _freeShipCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [NfThousandsInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Min. Gratis Ongkir',
                  prefixText: 'Rp ',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bankCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Info Rekening Transfer', hintText: 'Mis. BCA 123456 a.n. NutriFresh'),
              ),
              const SizedBox(height: 14),
              OfficeGradientButton(
                label: 'Simpan Profil Toko',
                icon: Icons.save_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 46,
                loading: _saving,
                onTap: () async {
                  setState(() => _saving = true);
                  try {
                    await vm.saveStoreProfile(
                      waNumber: _waCtrl.text,
                      shopHours: _hoursCtrl.text,
                      shopAddress: _addrCtrl.text,
                      gmapsUrl: _mapsUrlCtrl.text,
                      defaultDeliveryChannel: _deliveryChannel,
                      freeShippingMinOrder: parseFormattedInt(_freeShipCtrl.text),
                      bankTransferInfo: _bankCtrl.text,
                    );
                    if (mounted) OfficeToast.show(context, 'Profil toko tersimpan & sinkron ke Katalog + POS!', isSuccess: true);
                  } catch (e) {
                    if (mounted) OfficeToast.show(context, '$e', isError: true);
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfficeSectionHeader(
                title: 'Cabang Gerai NutriFresh',
                badge: '${vm.allBranches.length} Cabang',
                subtitle: 'Tambah gerai baru untuk pemisahan stok & laporan per cabang',
                color: const Color(0xFF0284C7),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: vm.allBranches
                    .map((b) => OfficeStatusBadge(label: '${b.id} — ${b.name}', icon: Icons.storefront_rounded, color: const Color(0xFF0F766E)))
                    .toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _newBrCodeCtrl,
                      decoration: const InputDecoration(labelText: 'Kode (cabang-2)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _newBrNameCtrl,
                      decoration: const InputDecoration(labelText: 'Nama Cabang Baru'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text('Contoh kode: cabang-2, nama: Cabang 2 - Kroya', style: TextStyle(fontSize: 10.8, color: muted)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await vm.addStoreBranch(code: _newBrCodeCtrl.text, name: _newBrNameCtrl.text);
                    _newBrCodeCtrl.clear();
                    _newBrNameCtrl.clear();
                    if (mounted) OfficeToast.show(context, 'Cabang baru berhasil ditambahkan!', isSuccess: true);
                  } catch (e) {
                    if (mounted) OfficeToast.show(context, '$e', isError: true);
                  }
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.add_business_rounded, size: 18),
                label: const Text('+ Tambah Cabang Baru', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // PANE 2: LOKASI GPS & JAM SHIFT (OWNER & HR)
  // =========================================================================
  Widget _buildGpsShiftPane(BuildContext context) {
    final vm = widget.vm;
    return OfficeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const OfficeSectionHeader(
            title: 'Geofence GPS Toko & Jam 2 Shift',
            subtitle: 'Acuan radius absensi NutriFresh Staff & deteksi keterlambatan otomatis',
            color: Color(0xFF0284C7),
          ),
          const SizedBox(height: 14),
          OfficeGradientButton(
            label: 'Ambil Koordinat GPS Lokasi Saat Ini',
            icon: Icons.my_location_rounded,
            colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
            height: 44,
            loading: _capturingGps,
            onTap: _captureCurrentGps,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: TextField(controller: _latCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Latitude'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _lngCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Longitude'))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _radCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Radius Absen', suffixText: 'meter'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _lateTolCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Toleransi Telat', suffixText: 'menit'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('Jam Shift 1 (Pagi) — Ketuk untuk Pilih Jam', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _pickShiftTime(_s1StartCtrl, 'Jam Masuk Shift 1'),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Masuk Shift 1', suffixIcon: Icon(Icons.access_time_rounded, size: 18)),
                    child: Text(_s1StartCtrl.text.isEmpty ? '07:00' : _s1StartCtrl.text, style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _pickShiftTime(_s1EndCtrl, 'Jam Pulang Shift 1'),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Pulang Shift 1', suffixIcon: Icon(Icons.access_time_rounded, size: 18)),
                    child: Text(_s1EndCtrl.text.isEmpty ? '14:30' : _s1EndCtrl.text, style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Jam Shift 2 (Sore) — Ketuk untuk Pilih Jam', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _pickShiftTime(_s2StartCtrl, 'Jam Masuk Shift 2'),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Masuk Shift 2', suffixIcon: Icon(Icons.access_time_rounded, size: 18)),
                    child: Text(_s2StartCtrl.text.isEmpty ? '14:00' : _s2StartCtrl.text, style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _pickShiftTime(_s2EndCtrl, 'Jam Pulang Shift 2'),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Pulang Shift 2', suffixIcon: Icon(Icons.access_time_rounded, size: 18)),
                    child: Text(_s2EndCtrl.text.isEmpty ? '21:30' : _s2EndCtrl.text, style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          OfficeGradientButton(
            label: 'Simpan GPS & Jam Shift',
            icon: Icons.save_rounded,
            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
            height: 46,
            loading: _saving,
            onTap: () async {
              setState(() => _saving = true);
              try {
                await vm.saveGpsAndShift(
                  storeLat: double.tryParse(_latCtrl.text.trim()) ?? vm.settings.storeLat,
                  storeLng: double.tryParse(_lngCtrl.text.trim()) ?? vm.settings.storeLng,
                  storeRadiusMeters: int.tryParse(_radCtrl.text.trim()) ?? 50,
                  shift1Start: _s1StartCtrl.text,
                  shift1End: _s1EndCtrl.text,
                  shift2Start: _s2StartCtrl.text,
                  shift2End: _s2EndCtrl.text,
                  lateToleranceMinutes: int.tryParse(_lateTolCtrl.text.trim()) ?? 10,
                );
                if (mounted) OfficeToast.show(context, 'Pengaturan GPS & Jam Shift berhasil disimpan!', isSuccess: true);
              } catch (e) {
                if (mounted) OfficeToast.show(context, '$e', isError: true);
              } finally {
                if (mounted) setState(() => _saving = false);
              }
            },
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // PANE 3: JABATAN POS & MATRIKS 11 HAK AKSES OFFICE
  // =========================================================================
  Widget _buildRolesAndMatrixPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final roles = vm.effectiveCustomRoles;

    const menuLabels = <(String, String)>[
      ('ringkasan', 'Kas & Beban'),
      ('kewajiban', 'Hutang & Piutang'),
      ('aset', 'Aset & Susut'),
      ('hrd', 'Persetujuan HR'),
      ('absensi_foto', 'Absensi & Foto'),
      ('jadwal_shift', 'Jadwal Shift'),
      ('cuti_pinjaman', 'Cuti & Pinjaman'),
      ('pengumuman', 'Pengumuman Tim'),
      ('payroll', 'Payroll & Gaji'),
      ('karyawan', 'Data Karyawan'),
      ('export_excel', 'Unduh Laporan Excel'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfficeSectionHeader(
                title: 'Bagian & Jabatan POS',
                badge: '${roles.length} role',
                subtitle: '7 role bawaan + role kustom beserta izin tab aplikasi POS',
                color: const Color(0xFF0F766E),
                trailing: OfficePillChip(
                  label: '+ Role',
                  icon: Icons.add_rounded,
                  selected: true,
                  compact: true,
                  color: const Color(0xFF0F766E),
                  onTap: () => _showCustomRoleSheet(),
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < roles.length; i++) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(roles[i].name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                            Text(
                              'Tab POS: ${roles[i].tabs.map(_humanPosTabLabel).join(", ")}',
                              style: TextStyle(fontSize: 10.8, color: muted),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              roles[i].permissions.isEmpty
                                  ? 'Izin Aksi: Standar (Mode HP tanpa Kasir)'
                                  : 'Izin Aksi (${roles[i].permissions.length}): ${roles[i].permissions.map((k) => kPosPermissionLabels[k] ?? k).join(", ")}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.6,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _showCustomRoleSheet(editIndex: i, editing: roles[i]),
                        icon: const Icon(Icons.edit_rounded, size: 17, color: Color(0xFF0284C7)),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (i >= 7 && vm.isStrictOwner)
                        IconButton(
                          onPressed: () async {
                            final ok = await showOfficeConfirmSheet(
                              context,
                              title: 'Hapus Role Kustom?',
                              message: 'Hapus jabatan "${roles[i].name}" dari daftar role POS & Office?',
                              confirmLabel: 'Hapus Role',
                              icon: Icons.delete_outline_rounded,
                              color: NfColors.danger,
                            );
                            if (!ok) return;
                            try {
                              await vm.deleteCustomRole(i);
                              if (mounted) OfficeToast.show(context, 'Role "${roles[i].name}" dihapus.', isSuccess: true);
                            } catch (e) {
                              if (mounted) OfficeToast.show(context, '$e', isError: true);
                            }
                          },
                          icon: const Icon(Icons.close_rounded, size: 18, color: NfColors.danger),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (vm.isStrictOwner) ...[
          const SizedBox(height: 14),
          OfficeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const OfficeSectionHeader(
                  title: 'Matriks 11 Hak Akses Menu Office',
                  subtitle: 'Owner selalu memiliki akses penuh. Atur izin menu untuk Bendahara & HR / SDM.',
                  color: Color(0xFF7C3AED),
                ),
                const SizedBox(height: 12),
                for (final roleKey in const ['bendahara', 'hr']) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          roleKey == 'bendahara' ? 'Peran: Bendahara' : 'Peran: HR / SDM',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            for (final item in menuLabels)
                              OfficePillChip(
                                label: item.$2,
                                selected: _matrixDraft[roleKey]!.contains(item.$1),
                                compact: true,
                                color: roleKey == 'bendahara' ? const Color(0xFF1D4ED8) : const Color(0xFFD97706),
                                onTap: () => setState(() {
                                  if (_matrixDraft[roleKey]!.contains(item.$1)) {
                                    _matrixDraft[roleKey]!.remove(item.$1);
                                  } else {
                                    _matrixDraft[roleKey]!.add(item.$1);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                OfficeGradientButton(
                  label: 'Simpan Matriks Hak Akses Office',
                  icon: Icons.verified_user_rounded,
                  colors: const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                  height: 46,
                  loading: _saving,
                  onTap: () async {
                    setState(() => _saving = true);
                    try {
                      await vm.saveOfficeMenuAccess({
                        'bendahara': _matrixDraft['bendahara']!.toList(),
                        'hr': _matrixDraft['hr']!.toList(),
                      });
                      if (mounted) OfficeToast.show(context, 'Hak akses menu Bendahara & HR berhasil disimpan!', isSuccess: true);
                    } catch (e) {
                      if (mounted) OfficeToast.show(context, '$e', isError: true);
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // =========================================================================
  // PANE 4: KEAMANAN OWNER, API KEY, BACKUP, STORAGE & ERROR LOGS (STRICT OWNER)
  // =========================================================================
  Widget _buildSecurityAndSystemPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KEAMANAN OWNER
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'Keamanan Akun Owner',
                subtitle: 'Gmail Owner utama & PIN terenkripsi server (4–8 digit)',
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 12),
              TextField(controller: _ownerEmailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Gmail Owner', prefixIcon: Icon(Icons.admin_panel_settings_outlined))),
              const SizedBox(height: 10),
              TextField(
                controller: _ownerPinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'PIN Owner Baru (kosongkan jika tidak diubah)', counterText: '', prefixIcon: Icon(Icons.pin_outlined)),
              ),
              const SizedBox(height: 12),
              OfficeGradientButton(
                label: 'Simpan Keamanan Owner',
                icon: Icons.shield_rounded,
                colors: const [Color(0xFFDC2626), Color(0xFFB91C1C)],
                height: 44,
                loading: _saving,
                onTap: () async {
                  setState(() => _saving = true);
                  try {
                    await vm.saveOwnerSecurity(ownerEmail: _ownerEmailCtrl.text, newPin: _ownerPinCtrl.text);
                    _ownerPinCtrl.clear();
                    if (mounted) OfficeToast.show(context, 'Gmail Owner & PIN terenkripsi berhasil disimpan!', isSuccess: true);
                  } catch (e) {
                    if (mounted) OfficeToast.show(context, '$e', isError: true);
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // API KEY MAPS & TOMTOM
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'API Key Peta & Pencarian Alamat',
                subtitle: 'Tersinkron otomatis ke aplikasi Customer, Staff & POS',
                color: Color(0xFF0284C7),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _gmapsKeyCtrl,
                obscureText: !_showGmapsKey,
                decoration: InputDecoration(
                  labelText: 'Google Maps API Key (Opsional)',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _showGmapsKey = !_showGmapsKey),
                    icon: Icon(_showGmapsKey ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 19),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await vm.saveGoogleMapsApiKey(_gmapsKeyCtrl.text);
                    setState(() => _showGmapsKey = false);
                    if (mounted) OfficeToast.show(context, 'Google Maps API Key diperbarui!', isSuccess: true);
                  } catch (e) {
                    if (mounted) OfficeToast.show(context, '$e', isError: true);
                  }
                },
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Simpan Google Maps Key', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tomtomKeyCtrl,
                obscureText: !_showTomtomKey,
                decoration: InputDecoration(
                  labelText: 'TomTom Search API Key (Pencarian Alamat Akurat)',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _showTomtomKey = !_showTomtomKey),
                    icon: Icon(_showTomtomKey ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 19),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await vm.saveTomtomApiKey(_tomtomKeyCtrl.text);
                    setState(() => _showTomtomKey = false);
                    if (mounted) OfficeToast.show(context, 'TomTom API Key berhasil disinkronkan!', isSuccess: true);
                  } catch (e) {
                    if (mounted) OfficeToast.show(context, '$e', isError: true);
                  }
                },
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Simpan TomTom Key', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.07),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Checklist Aman API Key Maps & Pencarian:',
                      style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: Color(0xFF0284C7)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '• Google Maps: Aktifkan Maps JavaScript API + Places API, kunci domain (nutrifresh.my.id/* & localhost/*), dan pasang kuota harian ≤ 300/hari agar tetap dalam kuota gratis.\n'
                      '• TomTom Search (Gratis 2.500 req/hari): Daftar gratis di developer.tomtom.com tanpa kartu kredit, lalu tempel API Key di atas untuk pencarian alamat & toko sekitar yang lebih akurat.',
                      style: TextStyle(fontSize: 10.8, color: muted, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // BACKUP DATABASE JSON & PERAWATAN STORAGE
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfficeSectionHeader(
                title: 'Backup Database & Perawatan Storage',
                subtitle: vm.lastBackupAt != null
                    ? 'Backup terakhir: ${formatDateTimeId(vm.lastBackupAt!)}'
                    : 'Disarankan unduh backup JSON minimal 7 hari sekali',
                color: const Color(0xFF0F766E),
              ),
              const SizedBox(height: 12),
              OfficeGradientButton(
                label: 'Unduh Backup Penuh Database (.JSON)',
                icon: Icons.cloud_download_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 46,
                loading: _backingUp,
                onTap: _downloadBackup,
              ),
              const Divider(height: 22),
              Row(
                children: [
                  const Expanded(child: Text('Statistik Kuota & Foto Bukti', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900))),
                  OutlinedButton.icon(
                    onPressed: _loadingStorage
                        ? null
                        : () async {
                            setState(() => _loadingStorage = true);
                            try {
                              final st = await vm.fetchStorageStats();
                              if (mounted) setState(() => _storageStats = st);
                            } catch (e) {
                              if (mounted) OfficeToast.show(context, '$e', isError: true);
                            } finally {
                              if (mounted) setState(() => _loadingStorage = false);
                            }
                          },
                    icon: const Icon(Icons.analytics_outlined, size: 16),
                    label: Text(_loadingStorage ? 'Memuat...' : 'Cek Kuota', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.8)),
                  ),
                ],
              ),
              if (_storageStats != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OfficeStatusBadge(label: 'Transaksi: ${_storageStats!.transactionsTotal}', color: const Color(0xFF0F766E)),
                    OfficeStatusBadge(label: 'Produk: ${_storageStats!.inventoryTotal}', color: const Color(0xFF0284C7)),
                    OfficeStatusBadge(label: 'Total Bukti: ${_storageStats!.proofsTotal} file', color: const Color(0xFF4F46E5)),
                    OfficeStatusBadge(label: '> 6 Bln: ${_storageStats!.proofsOlder6m} file', color: const Color(0xFFD97706)),
                    OfficeStatusBadge(label: '> 12 Bln: ${_storageStats!.proofsOlder12m} file', color: NfColors.danger),
                    OfficeStatusBadge(label: 'Error Log: ${_storageStats!.errorLogsTotal}', color: const Color(0xFF64748B)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OfficePillChip(
                        label: '> 6 Bulan',
                        selected: _cleanupMonths == 6,
                        compact: true,
                        color: const Color(0xFFD97706),
                        onTap: () => setState(() => _cleanupMonths = 6),
                      ),
                      const SizedBox(width: 8),
                      OfficePillChip(
                        label: '> 12 Bulan',
                        selected: _cleanupMonths == 12,
                        compact: true,
                        color: NfColors.danger,
                        onTap: () => setState(() => _cleanupMonths = 12),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    onPressed: _cleaningProofs
                        ? null
                        : () async {
                            final ok = await showOfficeConfirmSheet(
                              context,
                              title: 'Bersihkan Foto Bukti Lama?',
                              message: 'Foto bukti bayar lebih lama dari $_cleanupMonths bulan akan dihapus dari Storage untuk menghemat kuota. Data transaksi & nominal tetap utuh 100%.',
                              confirmLabel: 'Bersihkan Sekarang',
                              icon: Icons.cleaning_services_rounded,
                              color: const Color(0xFFD97706),
                            );
                            if (!ok) return;
                            setState(() => _cleaningProofs = true);
                            try {
                              final res = await vm.cleanupOldProofs(_cleanupMonths);
                              final st = await vm.fetchStorageStats();
                              if (!mounted) return;
                              setState(() => _storageStats = st);
                              OfficeToast.show(
                                context,
                                'Selesai! ${res.cleanedRows} nota dibersihkan, ${res.deletedFiles} file foto dihapus.',
                                isSuccess: true,
                              );
                            } catch (e) {
                              if (mounted) OfficeToast.show(context, '$e', isError: true);
                            } finally {
                              if (mounted) setState(() => _cleaningProofs = false);
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.45)),
                    ),
                    icon: const Icon(Icons.cleaning_services_rounded, size: 15),
                    label: Text(_cleaningProofs ? 'Proses...' : 'Bersihkan', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.8)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // LOG ERROR SISTEM
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfficeSectionHeader(
                title: 'Log Error Sistem (50 Terbaru)',
                subtitle: 'Pantau kendala perangkat Customer / Staff / POS / Office',
                color: const Color(0xFF475569),
                trailing: OutlinedButton.icon(
                  onPressed: _loadingErrors
                      ? null
                      : () async {
                          setState(() => _loadingErrors = true);
                          try {
                            final logs = await vm.fetchErrorLogs();
                            if (mounted) setState(() => _errorLogs = logs);
                          } catch (e) {
                            if (mounted) OfficeToast.show(context, '$e', isError: true);
                          } finally {
                            if (mounted) setState(() => _loadingErrors = false);
                          }
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: Text(_loadingErrors ? 'Memuat...' : 'Muat Log', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ),
              if (_errorLogs != null) ...[
                const SizedBox(height: 10),
                if (_errorLogs!.isEmpty)
                  Text('Bersih! Belum ada catatan error sistem.', style: TextStyle(fontSize: 12.2, color: const Color(0xFF15803D), fontWeight: FontWeight.w800))
                else
                  for (final log in _errorLogs!)
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${log.page} • ${log.context} • ${formatDateTimeStrId(log.createdAt)}', style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(log.message, style: const TextStyle(fontSize: 11.4, color: NfColors.danger, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // PANE 5: TAMPILAN, IZIN PERANGKAT, UPDATE OTA & PORTAL (SEMUA PERAN)
  // =========================================================================
  Widget _buildAppAndUpdatePane(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'Tampilan & Kenyamanan',
                subtitle: 'Tema Natural (Default) atau Mode Gelap + Kurangi Gerakan',
                color: Color(0xFF0F766E),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OfficePillChip(
                      label: 'Natural',
                      icon: Icons.wb_sunny_rounded,
                      selected: !widget.darkMode,
                      color: const Color(0xFF0F766E),
                      onTap: () {
                        if (widget.darkMode) widget.onToggleTheme();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OfficePillChip(
                      label: 'Mode Gelap',
                      icon: Icons.dark_mode_rounded,
                      selected: widget.darkMode,
                      color: const Color(0xFF1E293B),
                      onTap: () {
                        if (!widget.darkMode) widget.onToggleTheme();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: NfMotion.reducedMotion,
                onChanged: (v) {
                  setState(() => NfMotion.reducedMotion = v);
                  OfficeStorageService.instance.saveReducedMotion(v);
                },
                title: const Text('Kurangi Gerakan (Reduced Motion)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                subtitle: Text('Mematikan transisi animasi untuk performa maksimal', style: TextStyle(fontSize: 11.4, color: muted)),
              ),
            ],
          ),
        ),
        if (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS)) ...[
          const SizedBox(height: 14),
          OfficeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const OfficeSectionHeader(
                  title: 'Izin Notifikasi & Lokasi',
                  subtitle: 'Pastikan notifikasi pengajuan HR & persetujuan gaji masuk real-time',
                  color: Color(0xFF0284C7),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await OfficePermissionHelper.requestOrOpenDirect(
                            Permission.notification,
                          );
                          if (context.mounted) OfficeToast.show(context, 'Status izin notifikasi diperbarui.', isSuccess: true);
                        },
                        icon: const Icon(Icons.notifications_active_outlined, size: 17),
                        label: const Text('Izin Notifikasi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await OfficePermissionHelper.requestOrOpenDirect(
                            Permission.locationWhenInUse,
                          );
                          if (context.mounted) OfficeToast.show(context, 'Status izin lokasi diperbarui.', isSuccess: true);
                        },
                        icon: const Icon(Icons.location_on_outlined, size: 17),
                        label: const Text('Izin Lokasi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                if (_batteryIgnored == false) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await OfficeNativeBridges.requestIgnoreBatteryOptimizations();
                      await _checkBatteryStatus();
                    },
                    icon: const Icon(Icons.battery_saver_rounded, size: 17),
                    label: const Text('Izinkan Notifikasi Latar Belakang (Bebas Baterai)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.8)),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfficeSectionHeader(
                title: 'Pembaruan Aplikasi & Portal',
                subtitle: 'NutriFresh Office v${OfficeConfig.appVersion} (Build ${OfficeConfig.buildNumber})',
                color: _accent,
              ),
              const SizedBox(height: 12),
              OfficeGradientButton(
                label: kIsWeb ? 'Info Versi Web (Otomatis Terbaru)' : 'Periksa Update Aplikasi',
                icon: Icons.system_update_rounded,
                colors: const [Color(0xFF0F172A), Color(0xFF0F766E)],
                height: 46,
                loading: _checkingUpd,
                onTap: _checkUpdate,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => nfOpenExternalUrl(context, OfficeConfig.posWebUrl),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                      label: const Text('Buka POS', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => nfOpenExternalUrl(context, '${OfficeConfig.webOrigin}/staff'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.badge_rounded, size: 17),
                      label: const Text('Portal Staff', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => nfOpenExternalUrl(context, OfficeConfig.webOrigin),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.storefront_rounded, size: 17),
                      label: const Text('Katalog Toko', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => nfOpenExternalUrl(context, OfficeConfig.downloadPageUrl),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.download_for_offline_rounded, size: 17),
                      label: const Text('Download App', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: widget.onLogout,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: NfColors.danger,
                  side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Keluar dari Akun Office', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
