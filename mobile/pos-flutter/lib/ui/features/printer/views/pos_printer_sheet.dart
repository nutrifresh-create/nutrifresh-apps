import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../data/services/pos_native_bridges.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Sheet Pengaturan Printer Thermal Bluetooth SPP + Auto-Print + Alarm Order.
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
      if (ok) {
        _devices = await PosPrinterBridge.listBondedPrinters();
      }
    }
    if (mounted) setState(() => _loadingList = false);
  }

  Future<void> _testPrint() async {
    setState(() => _testing = true);
    try {
      await widget.vm.printTestReceipt();
      if (mounted) PosToast.show(context, 'Tes cetak berhasil dikirim ke printer!');
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final vm = widget.vm;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.92,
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
              subtitle: vm.savedPrinter != null
                  ? 'Terhubung: ${vm.savedPrinter!.name}'
                  : 'Pasangkan printer di Pengaturan Bluetooth HP lalu pilih di sini',
              color: const Color(0xFF0F766E),
              trailing: IconButton(
                onPressed: _loadingList ? null : _loadDevices,
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Muat ulang perangkat paired',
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

            const SizedBox(height: 16),
            const PosSectionHeader(
              title: 'Daftar Printer Bluetooth Terpasang',
              color: Color(0xFF0284C7),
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
            else
              PosCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < _devices.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 64),
                      Builder(builder: (_) {
                        final dev = _devices[i];
                        final active = vm.savedPrinter?.address == dev.address;
                        return ListTile(
                          leading: PosSquircleIcon(
                            icon: Icons.print_rounded,
                            color: active ? const Color(0xFF15803D) : const Color(0xFF0284C7),
                            size: 38,
                            iconSize: 19,
                          ),
                          title: Text(
                            dev.name,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            dev.address,
                            style: TextStyle(fontSize: 11.2, color: muted),
                          ),
                          trailing: active
                              ? const PosStatusBadge(label: 'Aktif', color: Color(0xFF15803D))
                              : const Icon(Icons.chevron_right_rounded),
                          onTap: () async {
                            NfMotion.tap();
                            await vm.selectPrinter(dev);
                            if (context.mounted) {
                              PosToast.show(context, 'Printer ${dev.name} disimpan.');
                            }
                          },
                        );
                      }),
                    ],
                  ],
                ),
              ),

            if (vm.savedPrinter != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => vm.selectPrinter(null),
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
                    child: PosGradientButton(
                      label: 'Tes Cetak Struk',
                      icon: Icons.receipt_long_rounded,
                      colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                      loading: _testing,
                      onTap: _testPrint,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
