import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../data/services/pos_native_bridges.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Sheet Pengaturan Printer Thermal Bluetooth SPP + Uji Koneksi RFCOMM Real + Auto-Print + Alarm.
class PosPrinterSheet extends StatefulWidget {
  const PosPrinterSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosPrinterSheet(vm: vm),
    );
  }

  @override
  State<PosPrinterSheet> createState() => _PosPrinterSheetState();
}

class _PosPrinterSheetState extends State<PosPrinterSheet> {
  List<PosBluetoothPrinter> _devices = const [];
  bool _loadingList = false;
  bool _testing = false;
  bool _hasPerm = true;
  bool _btEnabled = true;
  bool _showOtherDevices = false;
  String? _connectingAddr;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    setState(() => _loadingList = true);
    if (PosPrinterBridge.isSupported) {
      var ok = await PosPrinterBridge.hasPermissions();
      if (!ok) ok = await PosPrinterBridge.requestPermissions();
      _hasPerm = ok;
      _btEnabled = await PosPrinterBridge.isBluetoothEnabled();
      if (ok) {
        _devices = await PosPrinterBridge.listBondedPrinters();
      }
    }
    if (mounted) setState(() => _loadingList = false);
  }

  Future<void> _connectDevice(PosBluetoothPrinter dev) async {
    if (_connectingAddr != null) return;
    NfMotion.tap();
    setState(() => _connectingAddr = dev.address);
    try {
      await widget.vm.connectAndSavePrinter(dev);
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'Printer ${dev.name} berhasil terhubung!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(
          context,
          '$e'.replaceFirst('Exception: ', ''),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _connectingAddr = null);
    }
  }

  Future<void> _verifyCurrent() async {
    final p = widget.vm.savedPrinter;
    if (p == null || _connectingAddr != null) return;
    setState(() => _connectingAddr = p.address);
    try {
      await widget.vm.verifySavedPrinter();
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'Printer ${p.name} aktif & siap cetak!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(
          context,
          '$e'.replaceFirst('Exception: ', ''),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _connectingAddr = null);
    }
  }

  Future<void> _testPrint() async {
    setState(() => _testing = true);
    try {
      await widget.vm.printTestReceipt();
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'Tes cetak berhasil dikirim ke printer!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(
          context,
          '$e'.replaceFirst('Exception: ', ''),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  IconData _deviceIcon(PosBluetoothPrinter dev) {
    if (dev.isLikelyPrinter) return Icons.print_rounded;
    if (dev.isAudioDevice) return Icons.headphones_rounded;
    if (dev.isWearable) return Icons.watch_rounded;
    if (dev.isComputerOrPhone) return Icons.computer_rounded;
    return Icons.bluetooth_rounded;
  }

  String _deviceTypeHint(PosBluetoothPrinter dev) {
    if (dev.isLikelyPrinter) return 'Printer Thermal • ${dev.address}';
    if (dev.isAudioDevice) return 'Perangkat Audio • ${dev.address}';
    if (dev.isWearable) return 'Smartwatch / Band • ${dev.address}';
    if (dev.isComputerOrPhone) return 'Komputer / HP • ${dev.address}';
    return dev.address;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final vm = widget.vm;

    final printers = _devices.where((d) => d.isLikelyPrinter).toList();
    final others = _devices.where((d) => !d.isLikelyPrinter).toList();

    final String headerSubtitle;
    if (vm.savedPrinter != null && vm.printerConnected) {
      headerSubtitle = 'Terhubung Aktif: ${vm.savedPrinter!.name}';
    } else if (vm.savedPrinter != null) {
      headerSubtitle = 'Tersimpan (Belum Terhubung): ${vm.savedPrinter!.name}';
    } else {
      headerSubtitle = 'Nyalakan printer, pasangkan di Bluetooth HP, lalu ketuk untuk hubungkan';
    }

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.80,
        maxChildSize: 0.94,
        minChildSize: 0.50,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
            PosSectionHeader(
              title: 'Printer Thermal Bluetooth & Suara',
              subtitle: headerSubtitle,
              color: vm.printerConnected
                  ? const Color(0xFF15803D)
                  : (vm.savedPrinter != null ? const Color(0xFFD97706) : const Color(0xFF0F766E)),
              trailing: IconButton(
                onPressed: _loadingList ? null : _loadDevices,
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Muat ulang perangkat Bluetooth',
              ),
            ),
            const SizedBox(height: 14),

            // Ukuran kertas 58mm / 80mm + Auto-Print + Alarm
            PosCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lebar Kertas Thermal',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 8),
                  NfSlidingSegment(
                    options: const ['58mm', '80mm'],
                    labels: const ['58mm (32 Karakter)', '80mm (48 Karakter)'],
                    selected: vm.thermalWidth,
                    accentColor: const Color(0xFF0F766E),
                    onSelect: vm.setThermalWidth,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: const PosSquircleIcon(
                      icon: Icons.print_rounded,
                      color: Color(0xFF0F766E),
                      size: 36,
                      iconSize: 18,
                    ),
                    title: const Text(
                      'Cetak Otomatis Setelah Bayar',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      'Matikan jika sedang hemat kertas (tetap bisa cetak manual)',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    value: vm.autoPrint,
                    onChanged: vm.setAutoPrint,
                  ),
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: const PosSquircleIcon(
                      icon: Icons.notifications_active_rounded,
                      color: Color(0xFF4F46E5),
                      size: 36,
                      iconSize: 18,
                    ),
                    title: const Text(
                      'Suara Alarm Order Masuk & Kasir',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      vm.alarmMuted ? 'Suara dimatikan (Mute)' : 'Bunyi aktif untuk pesanan online & lunas',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    value: !vm.alarmMuted,
                    onChanged: (v) async {
                      await vm.setAlarmMuted(!v);
                      if (v) await PosAudioBridge.playOrderChime();
                    },
                  ),
                ],
              ),
            ),

            if (PosPrinterBridge.isSupported && !_btEnabled) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.35)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.bluetooth_disabled_rounded, color: Color(0xFFD97706), size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Bluetooth perangkat sedang mati. Nyalakan Bluetooth terlebih dahulu sebelum menghubungkan printer.',
                        style: TextStyle(
                          color: Color(0xFFB45309),
                          fontSize: 11.6,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),
            PosSectionHeader(
              title: 'Printer Thermal Terdeteksi',
              badge: '${printers.length}',
              subtitle: 'Ketuk nama printer untuk menguji sambungan Bluetooth langsung',
              color: const Color(0xFF0284C7),
            ),
            const SizedBox(height: 10),
            if (!PosPrinterBridge.isSupported)
              const PosEmptyCard(
                icon: Icons.bluetooth_disabled_rounded,
                title: 'Bluetooth SPP khusus perangkat Android',
                subtitle: 'Buka NutriFresh POS di HP/Tablet Android untuk mencetak langsung via Bluetooth.',
                color: Color(0xFF0284C7),
              )
            else if (_loadingList)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: NfFruitMorphLoader(
                  size: 34,
                  color: Color(0xFF0284C7),
                  label: 'Mencari printer paired...',
                ),
              )
            else if (!_hasPerm)
              PosEmptyCard(
                icon: Icons.bluetooth_searching_rounded,
                title: 'Izin Bluetooth belum aktif',
                subtitle: 'Izinkan "Perangkat di sekitar" agar POS dapat terhubung ke printer thermal.',
                color: const Color(0xFFD97706),
                action: PosGradientButton(
                  label: 'Izinkan Bluetooth',
                  icon: Icons.bluetooth_rounded,
                  colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                  onTap: _loadDevices,
                ),
              )
            else if (_devices.isEmpty)
              const PosEmptyCard(
                icon: Icons.print_disabled_rounded,
                title: 'Belum ada perangkat Bluetooth terpasang',
                subtitle: 'Pasangkan (Pair) printer thermal Anda di Pengaturan Bluetooth Android dulu, lalu ketuk muat ulang.',
                color: Color(0xFF0284C7),
              )
            else ...[
              if (printers.isEmpty)
                const PosEmptyCard(
                  icon: Icons.print_outlined,
                  title: 'Belum ada printer thermal terdeteksi',
                  subtitle: 'Jika nama printer Anda tidak standar, buka daftar "Perangkat Bluetooth Lainnya" di bawah.',
                  color: Color(0xFF0284C7),
                )
              else
                _buildDeviceCard(printers, vm, muted),

              if (others.isNotEmpty) ...[
                const SizedBox(height: 12),
                NfPressScale(
                  scale: 0.98,
                  onTap: () => setState(() => _showOtherDevices = !_showOtherDevices),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFF1F5F2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.devices_other_rounded, size: 18, color: muted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Perangkat Bluetooth Lainnya (${others.length})',
                            style: TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w800,
                              color: muted,
                            ),
                          ),
                        ),
                        Icon(
                          _showOtherDevices
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: muted,
                        ),
                      ],
                    ),
                  ),
                ),
                AnimatedCrossFade(
                  duration: NfMotion.d(NfMotion.fast),
                  crossFadeState: _showOtherDevices
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  firstChild: const SizedBox.shrink(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _buildDeviceCard(others, vm, muted),
                  ),
                ),
              ],
            ],

            if (vm.savedPrinter != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _connectingAddr != null
                          ? null
                          : () async {
                              await vm.selectPrinter(null);
                              if (context.mounted) {
                                PosToast.show(context, 'Printer diputus.');
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NfColors.danger,
                        side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.link_off_rounded, size: 18),
                      label: const Text('Putus', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: vm.printerConnected
                        ? PosGradientButton(
                            label: 'Tes Cetak Struk',
                            icon: Icons.receipt_long_rounded,
                            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                            loading: _testing,
                            onTap: _testPrint,
                          )
                        : PosGradientButton(
                            label: 'Hubungkan Ulang',
                            icon: Icons.bluetooth_connected_rounded,
                            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                            loading: _connectingAddr == vm.savedPrinter?.address,
                            onTap: _verifyCurrent,
                          ),
                  ),
                ],
              ),
              if (!vm.printerConnected) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _testing ? null : _testPrint,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: Text(
                    _testing ? 'Mencoba mencetak...' : 'Coba Tes Cetak Struk Langsung',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceCard(
    List<PosBluetoothPrinter> list,
    PosViewModel vm,
    Color muted,
  ) {
    return PosCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 64),
            Builder(builder: (_) {
              final dev = list[i];
              final isSaved = vm.savedPrinter?.address == dev.address;
              final isLive = isSaved && vm.printerConnected;
              final isConnecting = _connectingAddr == dev.address;

              final Color iconTone = isLive
                  ? const Color(0xFF15803D)
                  : (isSaved
                      ? const Color(0xFFD97706)
                      : (dev.isLikelyPrinter ? const Color(0xFF0284C7) : muted));

              Widget trailing;
              if (isConnecting) {
                trailing = const NfFruitMorphLoader(
                  size: 20,
                  strokeWidth: 2.0,
                  color: Color(0xFF0F766E),
                );
              } else if (isLive) {
                trailing = const PosStatusBadge(
                  label: 'Terhubung',
                  color: Color(0xFF15803D),
                  compact: true,
                );
              } else if (isSaved) {
                trailing = const PosStatusBadge(
                  label: 'Terputus',
                  color: Color(0xFFD97706),
                  compact: true,
                );
              } else {
                trailing = const Icon(Icons.chevron_right_rounded);
              }

              return ListTile(
                enabled: _connectingAddr == null,
                leading: PosSquircleIcon(
                  icon: _deviceIcon(dev),
                  color: iconTone,
                  size: 38,
                  iconSize: 19,
                ),
                title: Text(
                  dev.name,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  isConnecting ? 'Menguji koneksi Bluetooth...' : _deviceTypeHint(dev),
                  style: TextStyle(
                    fontSize: 11.2,
                    color: isConnecting ? const Color(0xFF0F766E) : muted,
                    fontWeight: isConnecting ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                trailing: trailing,
                onTap: () => _connectDevice(dev),
              );
            }),
          ],
        ],
      ),
    );
  }
}
