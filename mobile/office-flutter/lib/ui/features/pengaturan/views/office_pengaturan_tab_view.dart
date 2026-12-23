import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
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
  });

  final OfficeViewModel vm;
  final bool darkMode;
  final VoidCallback onToggleTheme;
  final Future<void> Function() onLogout;

  @override
  State<OfficePengaturanTabView> createState() => _OfficePengaturanTabViewState();
}

class _OfficePengaturanTabViewState extends State<OfficePengaturanTabView> {
  static const Color _accent = Color(0xFF0F172A);

  String _activePane = 'aplikasi';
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
    _deliveryChannel = s.defaultDeliveryChannel.isNotEmpty ? s.defaultDeliveryChannel : 'ojol';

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

    _checkBatteryStatus();
  }

  Future<void> _checkBatteryStatus() async {
    if (kIsWeb) return;
    final ok = await OfficeNativeBridges.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _batteryIgnored = ok);
  }

  @override
  void dispose() {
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

  List<({String key, String label, IconData icon})> _allowedPanes() {
    final vm = widget.vm;
    final list = <({String key, String label, IconData icon})>[];
    if (vm.isStrictOwner) {
      list.add((key: 'toko', label: 'Toko & Cabang', icon: Icons.storefront_rounded));
    }
    if (vm.isStrictOwner || vm.canManageHr) {
      list.add((key: 'gps', label: 'GPS & Shift', icon: Icons.my_location_rounded));
      list.add((key: 'akses', label: 'Jabatan & Akses', icon: Icons.admin_panel_settings_rounded));
    }
    if (vm.isStrictOwner) {
      list.add((key: 'keamanan', label: 'Keamanan & Sistem', icon: Icons.security_rounded));
    }
    list.add((key: 'aplikasi', label: 'Aplikasi & Update', icon: Icons.tune_rounded));
    return list;
  }

  Future<void> _captureCurrentGps() async {
    setState(() => _capturingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) OfficeToast.show(context, 'Izin lokasi diperlukan untuk mengambil titik GPS toko.', isWarning: true);
        return;
      }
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
    final pickedTabs = Set<String>.from(editing?.tabs ?? const ['absensi', 'kasir', 'stok', 'laporan', 'pengaturan']);
    bool saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4.5,
                    decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  editing == null ? 'Tambah Bagian / Role POS' : 'Edit Bagian: ${editing.name}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Jabatan / Bagian', hintText: 'Mis. Admin Marketplace'),
                ),
                const SizedBox(height: 14),
                Text('Tab POS yang Diizinkan (Absensi selalu aktif)', style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800, color: muted)),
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
                      ('pengaturan', 'Pengaturan'),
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
                const SizedBox(height: 18),
                OfficeGradientButton(
                  label: 'Simpan Role POS',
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
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) OfficeToast.show(context, 'Role POS berhasil disimpan!', isSuccess: true);
                    } catch (e) {
                      if (ctx.mounted) OfficeToast.show(ctx, '$e', isError: true);
                    } finally {
                      if (ctx.mounted) setModal(() => saving = false);
                    }
                  },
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
        title: 'Backup Database JSON Tersimpan!',
        shareText: 'Backup Penuh NutriFresh (${todayStrWib()})',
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
    final isWide = MediaQuery.sizeOf(context).width >= 880;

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
                              Icon(p.icon, size: 18, color: activeKey == p.key ? Colors.white : const Color(0xFF64748B)),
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

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 112),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              for (final p in panes) ...[
                OfficePillChip(
                  label: p.label,
                  icon: p.icon,
                  selected: activeKey == p.key,
                  color: _accent,
                  onTap: () => setState(() => _activePane = p.key),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildPaneContent(context, activeKey),
      ],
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
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _deliveryChannel,
                      decoration: const InputDecoration(labelText: 'Kurir Default'),
                      items: const [
                        DropdownMenuItem(value: 'ojol', child: Text('Ojol / Maxim')),
                        DropdownMenuItem(value: 'kurir_toko', child: Text('Kurir Toko')),
                        DropdownMenuItem(value: 'ambil_toko', child: Text('Ambil Sendiri')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _deliveryChannel = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _freeShipCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [NfThousandsInputFormatter()],
                      decoration: const InputDecoration(labelText: 'Min. Gratis Ongkir', prefixText: 'Rp '),
                    ),
                  ),
                ],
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
          const Text('Jam Shift 1 (Pagi)', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _s1StartCtrl, decoration: const InputDecoration(labelText: 'Masuk (HH:mm)'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _s1EndCtrl, decoration: const InputDecoration(labelText: 'Pulang (HH:mm)'))),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Jam Shift 2 (Sore)', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _s2StartCtrl, decoration: const InputDecoration(labelText: 'Masuk (HH:mm)'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _s2EndCtrl, decoration: const InputDecoration(labelText: 'Pulang (HH:mm)'))),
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
                            Text('Akses POS: ${roles[i].tabs.join(", ")}', style: TextStyle(fontSize: 11, color: muted)),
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
                            try {
                              await vm.deleteCustomRole(i);
                              if (mounted) OfficeToast.show(context, 'Role dihapus.', isSuccess: true);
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
                label: 'Unduh Backup Penuh JSON ke Download/NutriFresh',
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
              Row(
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
                  const Spacer(),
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
                  for (final log in _errorLogs!.take(20))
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
                          Text('${log.page} • ${log.context} • ${formatDateStrId(log.createdAt)}', style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700)),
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
                          await Permission.notification.request();
                          if (mounted) OfficeToast.show(context, 'Status izin notifikasi diperbarui.', isSuccess: true);
                        },
                        icon: const Icon(Icons.notifications_active_outlined, size: 17),
                        label: const Text('Izin Notifikasi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await Permission.locationWhenInUse.request();
                          if (mounted) OfficeToast.show(context, 'Status izin lokasi diperbarui.', isSuccess: true);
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
                label: 'Periksa Update Aplikasi',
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
