import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/pos_receipt_modal.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Dialog konfirmasi VOID standar dengan input alasan wajib (untuk Audit Trail).
Future<String?> showPosVoidReasonDialog(
  BuildContext context, {
  required String title,
  required String description,
  String confirmLabel = 'Ya, Batalkan (VOID)',
}) async {
  final ctrl = TextEditingController();
  final res = await showDialog<String?>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(description, style: const TextStyle(fontSize: 12.5, height: 1.4)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Alasan Pembatalan (Wajib Audit) *',
              hintText: 'Contoh: Salah timbang / salah metode bayar',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Tutup')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: NfColors.danger),
          onPressed: () {
            if (ctrl.text.trim().isEmpty) {
              PosToast.show(ctx, 'Alasan pembatalan wajib diisi.', isWarning: true);
              return;
            }
            Navigator.pop(ctx, ctrl.text.trim());
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return res;
}

/// Sheet Detail & Aksi Nota dari Tab Laporan:
/// Cetak Ulang / Kirim WA, Verifikasi QRIS, Pelunasan Piutang, Retur Pelanggan, & VOID Nota!
class PosTxDetailActionsSheet extends StatefulWidget {
  const PosTxDetailActionsSheet({super.key, required this.vm, required this.tx});
  final PosViewModel vm;
  final PosTransaction tx;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosTransaction tx,
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosTxDetailActionsSheet(vm: vm, tx: tx),
      );

  @override
  State<PosTxDetailActionsSheet> createState() => _PosTxDetailActionsSheetState();
}

class _PosTxDetailActionsSheetState extends State<PosTxDetailActionsSheet> {
  bool _busy = false;

  Future<void> _doVoid() async {
    final reason = await showPosVoidReasonDialog(
      context,
      title: 'Batalkan (VOID) Nota ${widget.tx.id}?',
      description:
          'Stok buah & poin member dari nota senilai ${formatRupiah(widget.tx.total)} akan dikembalikan secara atomik dan dicatat di Audit Trail.',
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.vm.voidTransaction(tx: widget.tx, reason: reason);
      if (mounted) {
        PosToast.show(context, 'Nota ${widget.tx.id} berhasil di-VOID & stok kembali!');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _doToggleQris() async {
    setState(() => _busy = true);
    try {
      await widget.vm.toggleTxQrisVerified(widget.tx);
      if (mounted) {
        PosToast.show(
          context,
          widget.tx.qrisVerified ? 'Tanda QRIS dicek dilepas.' : 'Mutasi QRIS ditandai cocok ✓',
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final tx = widget.tx;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.laporan.accent;
    final isQris = tx.paymentMethod == 'QRIS' || tx.paymentMethod == 'Split';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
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
          const SizedBox(height: 12),
          Row(
            children: [
              PosSquircleIcon(
                icon: tx.isCancelled ? Icons.cancel_rounded : Icons.receipt_long_rounded,
                color: tx.isCancelled ? NfColors.danger : accent,
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.customerName,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      '${tx.id} • ${formatDateTimeId(tx.date)} • ${tx.cashier}',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                  ],
                ),
              ),
              PosStatusBadge(
                label: tx.isCancelled
                    ? 'VOID'
                    : (tx.isUnpaidPiutang ? 'PIUTANG' : tx.paymentMethod.toUpperCase()),
                color: tx.isCancelled
                    ? NfColors.danger
                    : (tx.isUnpaidPiutang ? const Color(0xFFD97706) : accent),
              ),
            ],
          ),
          const SizedBox(height: 12),

          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final it in tx.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(it.name, style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800)),
                              Text(
                                '${formatQtyUnit(it.qty, it.unit)} × ${formatRupiah(it.price)}',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          formatRupiah(it.subtotal),
                          style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 16),
                Row(
                  children: [
                    const Text('TOTAL NOTA', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                    const Spacer(),
                    Text(
                      formatRupiah(tx.total),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: tx.isCancelled ? NfColors.danger : accent,
                        decoration: tx.isCancelled ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
                if (vm.canSeeHpp) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text('HPP Modal • Laba Kotor (Owner)', style: TextStyle(fontSize: 11, color: muted)),
                      const Spacer(),
                      Text(
                        '${formatRupiah(tx.totalCost)} • +${formatRupiah(tx.grossProfit)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                ],
                if (tx.voidReason.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Alasan VOID: ${tx.voidReason}',
                    style: const TextStyle(fontSize: 11.2, color: NfColors.danger, fontWeight: FontWeight.w800),
                  ),
                ],
                if (tx.returnLogs.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Catatan Retur: ${tx.returnLogs.length}x retur tercatat pada nota ini.',
                    style: const TextStyle(fontSize: 11.2, color: Color(0xFFD97706), fontWeight: FontWeight.w800),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),
          PosGradientButton(
            label: 'Buka Struk / Cetak Thermal / Bagikan WA',
            icon: Icons.print_rounded,
            colors: [accent, const Color(0xFF0F766E)],
            onTap: () {
              Navigator.pop(context);
              PosReceiptModal.show(context, vm: vm, tx: tx, isReprint: true);
            },
          ),

          if (!tx.isCancelled) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (tx.isUnpaidPiutang)
                  PosPillChip(
                    label: 'Catat Pelunasan Piutang',
                    icon: Icons.payments_rounded,
                    selected: true,
                    color: const Color(0xFFD97706),
                    onTap: () {
                      Navigator.pop(context);
                      PosSettlePiutangSheet.show(context, vm: vm, tx: tx);
                    },
                  ),
                if (isQris)
                  PosPillChip(
                    label: tx.qrisVerified ? 'QRIS Cocok ✓' : 'Tandai QRIS Cocok',
                    icon: Icons.qr_code_scanner_rounded,
                    selected: tx.qrisVerified,
                    color: const Color(0xFF0F766E),
                    onTap: _busy ? () {} : _doToggleQris,
                  ),
                PosPillChip(
                  label: 'Retur Pelanggan',
                  icon: Icons.assignment_return_rounded,
                  selected: false,
                  color: const Color(0xFF4F46E5),
                  onTap: () {
                    Navigator.pop(context);
                    PosCustomerReturnSheet.show(context, vm: vm, tx: tx);
                  },
                ),
                if (vm.canStoreMgmt)
                  PosPillChip(
                    label: 'Batalkan (VOID) Nota',
                    icon: Icons.delete_forever_rounded,
                    selected: false,
                    color: NfColors.danger,
                    onTap: _busy ? () {} : _doVoid,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Sheet Pelunasan Piutang 1-Ketuk (sinkron otomatis ke NutriFresh Office!).
class PosSettlePiutangSheet extends StatefulWidget {
  const PosSettlePiutangSheet({super.key, required this.vm, required this.tx});
  final PosViewModel vm;
  final PosTransaction tx;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosTransaction tx,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosSettlePiutangSheet(vm: vm, tx: tx),
      );

  @override
  State<PosSettlePiutangSheet> createState() => _PosSettlePiutangSheetState();
}

class _PosSettlePiutangSheetState extends State<PosSettlePiutangSheet> {
  String _method = 'Transfer';
  bool _saving = false;

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.vm.settlePiutangTransaction(tx: widget.tx, paidMethod: _method);
      if (mounted) {
        PosToast.show(context, 'Piutang ${widget.tx.customerName} lunas via $_method!');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFD97706);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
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
              const PosSquircleIcon(icon: Icons.payments_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Catat Pelunasan Piutang', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text(
                      '${widget.tx.customerName} • ${formatRupiah(widget.tx.netDue)}',
                      style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('Pilih Metode Pelunasan:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final m in const ['Tunai', 'QRIS', 'Transfer'])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: PosPillChip(
                      label: m,
                      selected: _method == m,
                      color: const Color(0xFF15803D),
                      onTap: () => setState(() => _method = m),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          PosGradientButton(
            label: 'Konfirmasi Lunas (${formatRupiah(widget.tx.netDue)})',
            icon: Icons.check_circle_rounded,
            colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

/// Sheet Retur Pelanggan (parsial atau penuh): kembalikan stok layak jual / waste + refund kas.
class PosCustomerReturnSheet extends StatefulWidget {
  const PosCustomerReturnSheet({super.key, required this.vm, required this.tx});
  final PosViewModel vm;
  final PosTransaction tx;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosTransaction tx,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosCustomerReturnSheet(vm: vm, tx: tx),
      );

  @override
  State<PosCustomerReturnSheet> createState() => _PosCustomerReturnSheetState();
}

class _PosCustomerReturnSheetState extends State<PosCustomerReturnSheet> {
  late PosTxLineItem _item;
  final _qtyCtrl = TextEditingController();
  final _refundCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  bool _restoreToStock = true;
  bool _refundCash = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _item = widget.tx.items.first;
    _prefillItem();
  }

  void _prefillItem() {
    final disp = _item.unit.toLowerCase() == 'gram' ? _item.qty / 1000.0 : _item.qty;
    _qtyCtrl.text = disp == disp.roundToDouble() ? '${disp.round()}' : disp.toStringAsFixed(2);
    _refundCtrl.text = '${_item.subtotal}';
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _refundCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = asDouble(_qtyCtrl.text.replaceAll(',', '.'));
    final baseQty = _item.unit.toLowerCase() == 'gram' ? (raw * 1000).roundToDouble() : raw.roundToDouble();
    setState(() => _saving = true);
    try {
      await widget.vm.processCustomerReturn(
        tx: widget.tx,
        item: _item,
        returnQty: baseQty,
        refundAmount: asInt(_refundCtrl.text),
        restoreToStock: _restoreToStock,
        refundFromCashDrawer: _refundCash,
        reason: _reasonCtrl.text.trim(),
      );
      if (mounted) {
        PosToast.show(context, 'Retur ${_item.name} berhasil dicatat!');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF4F46E5);
    final isGram = _item.unit.toLowerCase() == 'gram';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.92,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 28,
        ),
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
          const SizedBox(height: 12),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.assignment_return_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Retur Pelanggan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Nota ${widget.tx.id} • ${widget.tx.customerName}', style: TextStyle(fontSize: 11.5, color: muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: widget.tx.items.indexOf(_item).clamp(0, widget.tx.items.length - 1),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Pilih Barang yang Diretur'),
            items: [
              for (var i = 0; i < widget.tx.items.length; i++)
                DropdownMenuItem(
                  value: i,
                  child: Text(
                    '${widget.tx.items[i].name} (${formatQtyUnit(widget.tx.items[i].qty, widget.tx.items[i].unit)})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (idx) {
              if (idx != null) {
                setState(() {
                  _item = widget.tx.items[idx];
                  _prefillItem();
                });
              }
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Jumlah Retur (${isGram ? 'Kg' : _item.unit})'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _refundCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Nominal Refund', prefixText: 'Rp '),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PosPillChip(
                  label: 'Kembali ke Stok',
                  selected: _restoreToStock,
                  color: const Color(0xFF15803D),
                  compact: true,
                  onTap: () => setState(() => _restoreToStock = true),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: PosPillChip(
                  label: 'Rusak (Waste)',
                  selected: !_restoreToStock,
                  color: NfColors.danger,
                  compact: true,
                  onTap: () => setState(() => _restoreToStock = false),
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Potong Kas Laci Kasir (Refund Tunai)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            subtitle: Text('Otomatis tercatat di Kas Keluar shift berjalan', style: TextStyle(fontSize: 11, color: muted)),
            value: _refundCash,
            onChanged: (v) => setState(() => _refundCash = v),
          ),
          TextField(
            controller: _reasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Alasan Retur',
              hintText: 'Mis. Buah kurang manis / garansi durian hambar',
            ),
          ),
          const SizedBox(height: 16),
          PosGradientButton(
            label: 'Proses Retur Pelanggan',
            icon: Icons.check_circle_rounded,
            colors: const [accent, Color(0xFF3730A3)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}
