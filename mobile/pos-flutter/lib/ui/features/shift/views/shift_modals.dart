import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Kumpulan modal Shift Kasir (Buka Shift, Kas Keluar/Masuk Manual, Tutup Shift + SOP Checklist
/// 7 poin + Rekap Durian) dan Modal Kunci/Buka PIN Owner.
class PosShiftModals {
  PosShiftModals._();

  static Future<void> showOpenShift(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => _OpenShiftSheet(vm: vm),
    );
  }

  static Future<void> showCashMovement(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => _CashMovementSheet(vm: vm),
    );
  }

  static Future<void> showCloseShift(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => _CloseShiftSheet(vm: vm),
    );
  }

  static Future<void> showOwnerPinDialog(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => _OwnerPinDialog(vm: vm),
    );
  }
}

class _OpenShiftSheet extends StatefulWidget {
  const _OpenShiftSheet({required this.vm});
  final PosViewModel vm;

  @override
  State<_OpenShiftSheet> createState() => _OpenShiftSheetState();
}

class _OpenShiftSheetState extends State<_OpenShiftSheet> {
  final _ctrl = TextEditingController(text: '200000');
  bool _saving = false;

  static const _presets = [100000, 200000, 300000, 500000];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = int.tryParse(_ctrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    setState(() => _saving = true);
    try {
      await widget.vm.openShift(amt);
      if (mounted) {
        Navigator.of(context).pop();
        PosToast.show(context, 'Shift kasir dibuka dengan modal ${formatRupiah(amt)}.');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal buka shift: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 22),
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
              const PosSquircleIcon(
                icon: Icons.point_of_sale_rounded,
                color: Color(0xFF0F766E),
                size: 44,
                iconSize: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Buka Shift Kasir Baru',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Hitung uang modal awal kembalian di laci kasir',
                      style: TextStyle(fontSize: 11.8, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _presets)
                PosPillChip(
                  label: formatRupiah(p),
                  selected: parseFormattedInt(_ctrl.text) == p,
                  color: const Color(0xFF0F766E),
                  compact: true,
                  onTap: () => setState(() => _ctrl.text = formatIntThousands(p)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Nominal Modal Awal Laci (Rp)',
              prefixText: 'Rp ',
            ),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 18),
          PosGradientButton(
            label: 'Buka Shift & Mulai Transaksi',
            icon: Icons.play_arrow_rounded,
            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

class _CashMovementSheet extends StatefulWidget {
  const _CashMovementSheet({required this.vm});
  final PosViewModel vm;

  @override
  State<_CashMovementSheet> createState() => _CashMovementSheetState();
}

class _CashMovementSheetState extends State<_CashMovementSheet> {
  String _category = 'operasional';
  final _amtCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  bool _saving = false;

  static const _categories = [
    (id: 'operasional', label: 'Operasional', icon: Icons.storefront_rounded, color: Color(0xFF0284C7)),
    (id: 'ongkir_maxim', label: 'Ongkir / Kurir', icon: Icons.delivery_dining_rounded, color: Color(0xFF7C3AED)),
    (id: 'belanja_darurat', label: 'Belanja Darurat', icon: Icons.shopping_bag_rounded, color: Color(0xFFD97706)),
    (id: 'prive', label: 'Prive Owner', icon: Icons.account_balance_wallet_rounded, color: Color(0xFFDC2626)),
    (id: 'kas_masuk', label: 'Kas Masuk (+)', icon: Icons.add_card_rounded, color: Color(0xFF15803D)),
  ];

  @override
  void dispose() {
    _amtCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = int.tryParse(_amtCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final desc = _descCtrl.text.trim();
    if (amt <= 0) {
      PosToast.show(context, 'Masukkan nominal lebih dari Rp 0.', isWarning: true);
      return;
    }
    if (desc.isEmpty) {
      PosToast.show(context, 'Keterangan wajib diisi.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.addDrawerCashMovement(
        description: desc,
        amount: amt,
        category: _category,
      );
      if (mounted) {
        Navigator.of(context).pop();
        PosToast.show(
          context,
          _category == 'kas_masuk'
              ? 'Kas Masuk ${formatRupiah(amt)} ditambahkan ke laci.'
              : 'Kas Keluar ${formatRupiah(amt)} berhasil dicatat.',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal simpan kas: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final isCashIn = _category == 'kas_masuk';

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 22),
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
          PosSectionHeader(
            title: isCashIn ? 'Catat Kas Masuk Manual' : 'Catat Kas Keluar Laci',
            subtitle: _category == 'prive'
                ? 'Otomatis tersinkron ke Buku Kas Office (tidak mengurangi laba toko)'
                : isCashIn
                    ? 'Tambah uang kembalian / modal ke laci di tengah shift'
                    : 'Mengurangi saldo laci kas shift berjalan',
            color: isCashIn ? const Color(0xFF15803D) : const Color(0xFFD97706),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _categories)
                if (c.id != 'prive' || widget.vm.isStrictOwner)
                  PosPillChip(
                    label: c.label,
                    icon: c.icon,
                    selected: _category == c.id,
                    color: c.color,
                    compact: true,
                    onTap: () => setState(() => _category = c.id),
                  ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _amtCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Nominal (Rp)',
              prefixText: 'Rp ',
            ),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: isCashIn
                  ? 'Sumber / Keterangan (mis. Tambah Uang Pecahan)'
                  : 'Keterangan (mis. Beli Es Batu / Ongkir Maxim)',
            ),
          ),
          const SizedBox(height: 18),
          PosGradientButton(
            label: isCashIn ? 'Simpan Kas Masuk' : 'Simpan Kas Keluar',
            icon: isCashIn ? Icons.add_circle_rounded : Icons.outbox_rounded,
            colors: isCashIn
                ? const [Color(0xFF15803D), Color(0xFF0F766E)]
                : const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

class _CloseShiftSheet extends StatefulWidget {
  const _CloseShiftSheet({required this.vm});
  final PosViewModel vm;

  @override
  State<_CloseShiftSheet> createState() => _CloseShiftSheetState();
}

class _CloseShiftSheetState extends State<_CloseShiftSheet> {
  final _actualCtrl = TextEditingController();
  final _depositCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _depositTouched = false;
  bool _saving = false;
  final Set<int> _checked = {};

  @override
  void initState() {
    super.initState();
    // Audit keamanan: sengaja kosongkan Uang Fisik agar kasir wajib menghitung fisik laci (anti auto-klop!)
    _actualCtrl.text = '';
    _depositCtrl.text = '';
    _actualCtrl.addListener(_onActualChanged);
  }

  void _onActualChanged() {
    if (!_depositTouched) {
      final act = parseFormattedInt(_actualCtrl.text);
      final autoDep = (act - widget.vm.liveShiftComputed.initialCash).clamp(0, 999999999);
      _depositCtrl.text = autoDep > 0 ? formatIntThousands(autoDep) : '';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _actualCtrl.dispose();
    _depositCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vm = widget.vm;
    final checklist = vm.settings.closingChecklistItems;
    if (!vm.isStrictOwner && _checked.length < checklist.length) {
      PosToast.show(
        context,
        'Centang seluruh ${checklist.length} poin SOP Tutup Shift terlebih dahulu.',
        isWarning: true,
      );
      return;
    }
    if (_actualCtrl.text.trim().isEmpty) {
      PosToast.show(
        context,
        'Hitung & masukkan jumlah Uang Fisik di Laci terlebih dahulu.',
        isWarning: true,
      );
      return;
    }
    final act = parseFormattedInt(_actualCtrl.text);
    final dep = parseFormattedInt(_depositCtrl.text);
    setState(() => _saving = true);
    try {
      final doneList = [
        for (var i = 0; i < checklist.length; i++)
          if (_checked.contains(i)) checklist[i],
      ];
      final log = await vm.closeShift(
        actualCash: act,
        depositToOffice: dep,
        note: _noteCtrl.text.trim(),
        checkedChecklist: doneList,
      );
      if (mounted) {
        Navigator.of(context).pop();
        PosToast.show(
          context,
          'Shift ditutup (${log.status} • Selisih ${formatRupiah(log.discrepancy)}).',
        );
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final vm = widget.vm;
    final live = vm.liveShiftComputed;
    final dur = vm.liveShiftDurianRecap;
    final checklist = vm.settings.closingChecklistItems;

    final actual = int.tryParse(_actualCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final diff = actual - live.expectedCash;
    final diffColor = diff == 0
        ? const Color(0xFF15803D)
        : (diff < 0 ? const Color(0xFFDC2626) : const Color(0xFF0284C7));
    final diffLabel = diff == 0
        ? 'KLOP PAS'
        : (diff < 0 ? 'KURANG ${formatRupiah(diff.abs())}' : 'LEBIH ${formatRupiah(diff)}');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 28),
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
            title: 'Tutup Shift & Rekonsiliasi Kas',
            subtitle:
                'Dibuka oleh ${live.openedBy} • ${live.openedAt != null ? formatDateTimeId(live.openedAt!) : '-'}',
            color: const Color(0xFF0F766E),
          ),
          const SizedBox(height: 14),
          if (vm.offlineQueue.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NfColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                'Tutup Shift ditahan: masih ada ${vm.offlineQueue.length} transaksi offline menunggu sinkronisasi ke cloud.',
                style: const TextStyle(
                  color: NfColors.danger,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Ringkasan Laci Kas
          PosCard(
            tintColor: isDark
                ? const Color(0xFF0F766E).withValues(alpha: 0.14)
                : const Color(0xFFF0FDF9),
            borderColor: const Color(0xFF0F766E).withValues(alpha: 0.22),
            child: Column(
              children: [
                _row('Modal Awal Laci', formatRupiah(live.initialCash), muted),
                _row('Penjualan Tunai Shift', '+ ${formatRupiah(live.cashSales)}', const Color(0xFF15803D)),
                if (live.cashInManual > 0)
                  _row('Kas Masuk Manual', '+ ${formatRupiah(live.cashInManual)}', const Color(0xFF15803D)),
                _row('Kas Keluar / Prive', '- ${formatRupiah(live.cashExpenses)}', const Color(0xFFDC2626)),
                const Divider(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Seharusnya di Laci',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                    ),
                    NfRollingPrice(
                      amount: live.expectedCash,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Non-Tunai: QRIS ${formatShortRupiah(vm.liveShiftQrisSales)} • TF ${formatShortRupiah(vm.liveShiftTransferSales)}',
                        style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                      onPressed: () {
                        final nav = Navigator.of(context);
                        nav.pop();
                        PosShiftModals.showCashMovement(nav.context, vm);
                      },
                      icon: const Icon(Icons.outbox_rounded, size: 15, color: Color(0xFFB45309)),
                      label: const Text(
                        'Kas Keluar',
                        style: TextStyle(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Rekap Khusus Durian Shift (bila ada penjualan durian)
          if (dur.txCount > 0) ...[
            const SizedBox(height: 12),
            PosCard(
              tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
              borderColor: const Color(0xFFD97706).withValues(alpha: 0.30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const PosSquircleIcon(
                        icon: Icons.workspace_premium_rounded,
                        color: Color(0xFFD97706),
                        size: 34,
                        iconSize: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Rekap Khusus Nutri Durian (Shift Ini)',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              '${dur.txCount} nota (${dur.mixedTxCount} campur buah lain, dipisahkan murni)',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _row('Omset Durian Murni', formatRupiah(dur.totalNet), const Color(0xFFD97706)),
                  _row('  Tunai / QRIS / TF', '${formatShortRupiah(dur.cash)} / ${formatShortRupiah(dur.qris)} / ${formatShortRupiah(dur.transfer)}', muted),
                  if (vm.canSeeHpp)
                    _row('Est. Laba Durian (Owner)', formatRupiah(dur.totalProfit), const Color(0xFF15803D)),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          TextField(
            controller: _actualCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Uang Fisik Dihitung di Laci (Rp) *',
              hintText: 'Hitung fisik uang di laci...',
              prefixText: 'Rp ',
            ),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: PosStatusBadge(label: diffLabel, color: diffColor),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _depositCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            onChanged: (_) => _depositTouched = true,
            decoration: const InputDecoration(
              labelText: 'Setoran Kas ke Office (Rp) — otomatis sinkron Office',
              prefixText: 'Rp ',
            ),
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Catatan Tutup Shift (opsional)',
            ),
          ),

          const SizedBox(height: 18),
          PosSectionHeader(
            title: 'SOP Checklist Tutup Shift',
            badge: '${_checked.length}/${checklist.length}',
            subtitle: vm.isStrictOwner
                ? 'Owner dapat melewati checklist bila mendesak'
                : 'Wajib dicentang semua sebelum tutup shift',
            color: const Color(0xFF15803D),
          ),
          const SizedBox(height: 10),
          PosCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              children: [
                for (var i = 0; i < checklist.length; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        if (_checked.contains(i)) {
                          _checked.remove(i);
                        } else {
                          _checked.add(i);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          NfSpringCheckbox(
                            value: _checked.contains(i),
                            activeColor: const Color(0xFF15803D),
                            onChanged: () {
                              setState(() {
                                if (_checked.contains(i)) {
                                  _checked.remove(i);
                                } else {
                                  _checked.add(i);
                                }
                              });
                            },
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              checklist[i],
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w700,
                                decoration: _checked.contains(i)
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: _checked.contains(i) ? muted : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          PosGradientButton(
            label: 'Tutup Shift & Cetak Laporan',
            icon: Icons.lock_clock_rounded,
            colors: const [Color(0xFFDC2626), Color(0xFFEA580C)],
            loading: _saving,
            disabled: vm.offlineQueue.isNotEmpty,
            onTap: _submit,
          ),
        ],
      ),
    );
  }

  Widget _row(String l, String r, Color rColor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l, style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
            Text(r, style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800, color: rColor)),
          ],
        ),
      );
}

class _OwnerPinDialog extends StatefulWidget {
  const _OwnerPinDialog({required this.vm});
  final PosViewModel vm;

  @override
  State<_OwnerPinDialog> createState() => _OwnerPinDialogState();
}

class _OwnerPinDialogState extends State<_OwnerPinDialog> {
  String _pin = '';
  String? _err;
  bool _checking = false;

  Future<void> _verify() async {
    if (_pin.length < 4) return;
    setState(() {
      _checking = true;
      _err = null;
    });
    final res = await widget.vm.unlockOwnerWithPin(_pin);
    if (!mounted) return;
    if (res == null) {
      Navigator.of(context).pop();
      PosToast.show(context, 'Akses Strict Owner terbuka (HPP & Pengaturan Penuh aktif).');
    } else {
      setState(() {
        _checking = false;
        _err = res;
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    if (vm.isStrictOwner) {
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottom + 24),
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
            const SizedBox(height: 16),
            const Center(
              child: PosSquircleIcon(
                icon: Icons.lock_rounded,
                color: Color(0xFFD97706),
                size: 52,
                iconSize: 26,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Kunci Akses Strict Owner?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              'Mengunci akses Owner akan langsung menyembunyikan seluruh angka Modal/HPP, Laba, dan Pengaturan Keamanan di layar ini.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.8, color: muted, height: 1.45),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: PosGradientButton(
                    label: 'Kunci Sekarang',
                    icon: Icons.lock_rounded,
                    colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                    onTap: () {
                      vm.lockOwnerAccess();
                      Navigator.of(context).pop();
                      PosToast.show(context, 'Akses Owner dikunci kembali (Modal/HPP aman disembunyikan).');
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final dotCount = _pin.length > 6 ? 8 : 6;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 4.5,
            decoration: BoxDecoration(
              color: muted.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 14),
          const PosSquircleIcon(
            icon: Icons.admin_panel_settings_rounded,
            color: Color(0xFFD97706),
            size: 48,
            iconSize: 24,
          ),
          const SizedBox(height: 10),
          const Text(
            'Buka Akses Strict Owner',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            'Masukkan PIN Owner 4–8 digit untuk membuka HPP, Laba & Cabang',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.8,
              color: muted,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(dotCount, (idx) {
              final filled = idx < _pin.length;
              return AnimatedContainer(
                duration: NfMotion.d(NfMotion.fast),
                margin: const EdgeInsets.symmetric(horizontal: 4.5),
                width: filled ? 13 : 10,
                height: filled ? 13 : 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled
                      ? const Color(0xFFD97706)
                      : Colors.grey.withValues(alpha: 0.35),
                ),
              );
            }),
          ),
          if (_err != null) ...[
            const SizedBox(height: 8),
            Text(
              _err!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: NfColors.danger,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          const SizedBox(height: 14),
          PosNumericKeypad(
            accentColor: const Color(0xFFD97706),
            onDigit: (d) {
              if (_pin.length >= 8) return;
              setState(() {
                _pin += d;
                _err = null;
              });
            },
            onBackspace: () {
              if (_pin.isEmpty) return;
              setState(() => _pin = _pin.substring(0, _pin.length - 1));
            },
            onClear: () => setState(() {
              _pin = '';
              _err = null;
            }),
          ),
          const SizedBox(height: 8),
          PosGradientButton(
            label: 'Verifikasi PIN Owner',
            icon: Icons.lock_open_rounded,
            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _checking,
            disabled: _pin.length < 4,
            onTap: _verify,
          ),
        ],
      ),
    );
  }
}
