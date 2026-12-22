import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Sheet Daftar Harga Cepat 1-Layar (Umum / Reseller / Karyawan + Copy Pricelist WA).
class PosPricelistSheet extends StatefulWidget {
  const PosPricelistSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosPricelistSheet(vm: vm),
    );
  }

  @override
  State<PosPricelistSheet> createState() => _PosPricelistSheetState();
}

class _PosPricelistSheetState extends State<PosPricelistSheet> {
  String _q = '';

  Future<void> _copyWaPricelist() async {
    final active = widget.vm.products
        .where((p) => p.active && !p.isHiddenInternal)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final buf = StringBuffer()
      ..writeln('🍏 *DAFTAR HARGA BUAH ${widget.vm.settings.storeName.toUpperCase()}*')
      ..writeln('📅 ${formatFullDateId(DateTime.now())}')
      ..writeln('');
    for (final p in active) {
      final pr = p.isDurian
          ? (p.price > 0
              ? 'Harga Manual (Ref ${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)} • Berat/Butir)'
              : 'Harga Manual (Berat/Butir)')
          : (p.isDynamicPrice
              ? 'Mulai ${formatRupiah(p.price > 0 ? p.price : 50000)}/${formatPriceUnitLabel(p.unit)}'
              : '${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}');
      final bnd = p.hasBundlePromo
          ? ' (Paket ${p.bundleQty} = ${formatRupiah(p.bundlePrice)})'
          : '';
      buf.writeln('• ${p.name}: *$pr*$bnd');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (mounted) PosToast.show(context, 'Daftar harga WA berhasil disalin!');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final list = widget.vm.products.where((p) {
      if (!p.active || p.isHiddenInternal) return false;
      if (_q.isEmpty) return true;
      return p.name.toLowerCase().contains(_q.toLowerCase());
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 12),
                PosSectionHeader(
                  title: 'Daftar Harga Cepat (1-Layar)',
                  badge: '${list.length}',
                  color: const Color(0xFF0F766E),
                  trailing: PosPillChip(
                    label: 'Salin WA',
                    icon: Icons.copy_rounded,
                    selected: true,
                    color: const Color(0xFF15803D),
                    compact: true,
                    onTap: _copyWaPricelist,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => setState(() => _q = v.trim()),
                  decoration: const InputDecoration(
                    hintText: 'Cari nama buah...',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final p = list[i];
                return PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Stok: ${formatQtyUnit(p.stock, p.unit)}${p.priceNote.isNotEmpty ? ' • ${p.priceNote}' : ''}',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            p.isDurian
                                ? 'Harga Manual'
                                : '${formatRupiah(p.price)}/${formatPriceUnitLabel(p.unit)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: p.isDurian
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF0F766E),
                            ),
                          ),
                          if (p.isDurian)
                            Text(
                              p.price > 0
                                  ? 'Berat / Butir • Ref ${formatShortRupiah(p.price)}'
                                  : 'Berat / Butir',
                              style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w700),
                            )
                          else if (p.resellerPrice > 0 || p.employeePrice > 0)
                            Text(
                              [
                                if (p.resellerPrice > 0) 'Res: ${formatShortRupiah(p.resellerPrice)}',
                                if (p.employeePrice > 0) 'Kry: ${formatShortRupiah(p.employeePrice)}',
                              ].join(' • '),
                              style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w700),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Sheet Parkir / Hold Bill Kasir.
class PosHeldBillsSheet extends StatelessWidget {
  const PosHeldBillsSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosHeldBillsSheet(vm: vm),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.90,
        minChildSize: 0.42,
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
              title: 'Daftar Transaksi Diparkir (Hold)',
              badge: '${vm.heldBills.length}',
              color: const Color(0xFF4F46E5),
            ),
            const SizedBox(height: 12),
            if (vm.heldBills.isEmpty)
              const PosEmptyCard(
                icon: Icons.pause_circle_outline_rounded,
                title: 'Belum ada transaksi diparkir',
                subtitle: 'Gunakan tombol "Parkir" di keranjang jika pelanggan masih memilih buah tambahan.',
                color: Color(0xFF4F46E5),
              )
            else
              for (final bill in vm.heldBills)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PosCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                bill.customerName,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                              ),
                            ),
                            Text(
                              formatRupiah(bill.total),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${bill.items.length} item • ${formatClockWib(bill.createdAt)} WIB${bill.note.isNotEmpty ? ' • ${bill.note}' : ''}',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: PosGradientButton(
                                label: 'Lanjutkan Bayar',
                                icon: Icons.play_arrow_rounded,
                                colors: const [Color(0xFF4F46E5), Color(0xFF6366F1)],
                                height: 42,
                                onTap: () async {
                                  await vm.restoreHeldBill(bill);
                                  if (context.mounted) Navigator.of(context).pop();
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: () => vm.deleteHeldBill(bill.id),
                              icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
