import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_receipt_modal.dart';

/// Modal Pembayaran Penuh NutriFresh POS:
/// 4 Mode Pembeli, Diskon Nota, Poin Member, Voucher/Kode Promo, 6 Metode Bayar
/// (Tunai, QRIS Mandiri/BRI Dinamis/Statis, Split QRIS+Tunai, Transfer, Debit, Piutang)
/// + Pusaran Sukses NfSuccessVortexOverlay -> Struk Digital & Thermal!
class PosPaymentModal extends StatefulWidget {
  const PosPaymentModal({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    if (!vm.shift.isOpen) {
      PosToast.show(
        context,
        'Shift kasir belum dibuka! Ketuk "Buka Kasir" di bagian atas terlebih dahulu.',
        isWarning: true,
      );
      return Future.value();
    }
    if (vm.cart.isEmpty) {
      PosToast.show(context, 'Keranjang masih kosong.', isWarning: true);
      return Future.value();
    }
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosPaymentModal(vm: vm),
    );
  }

  @override
  State<PosPaymentModal> createState() => _PosPaymentModalState();
}

class _PosPaymentModalState extends State<PosPaymentModal> {
  String _method = 'Tunai';
  late String _qrisBank;
  bool _qrisStatic = false;
  bool _qrisVerified = false;
  bool _submitting = false;
  bool _checkingVoucher = false;
  bool _showSuccessVortex = false;
  PosTransaction? _completedTx;

  Uint8List? _proofBytes;
  final _picker = ImagePicker();

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _memberSearchCtrl = TextEditingController();
  final _voucherCtrl = TextEditingController();
  final _discCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _splitQrisCtrl = TextEditingController();
  final _splitCashCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _piutangNameCtrl = TextEditingController();
  final _piutangPhoneCtrl = TextEditingController();
  final _piutangNoteCtrl = TextEditingController(text: 'Bayar menyusul');
  DateTime _piutangDue = DateTime.now().add(const Duration(days: 3));

  bool _syncingSplit = false;

  static const _methods = [
    (id: 'Tunai', label: 'Tunai', icon: Icons.payments_rounded, color: Color(0xFF15803D)),
    (id: 'QRIS', label: 'QRIS', icon: Icons.qr_code_2_rounded, color: Color(0xFF0F766E)),
    (id: 'Split', label: 'Split', icon: Icons.call_split_rounded, color: Color(0xFF4F46E5)),
    (id: 'Transfer', label: 'Transfer', icon: Icons.account_balance_rounded, color: Color(0xFF0284C7)),
    (id: 'Debit', label: 'Debit EDC', icon: Icons.credit_card_rounded, color: Color(0xFF7C3AED)),
    (id: 'Piutang', label: 'Piutang', icon: Icons.receipt_long_rounded, color: Color(0xFFD97706)),
  ];

  static const _channels = [
    'Offline / Toko',
    'WhatsApp',
    'Instagram',
    'TikTok',
    'GoFood',
    'GrabFood',
    'ShopeeFood',
    'Marketplace',
  ];

  @override
  void initState() {
    super.initState();
    final vm = widget.vm;
    _qrisBank = vm.settings.qrisActiveBank;
    _nameCtrl.text = vm.customerName;
    _phoneCtrl.text = vm.customerPhone;
    _piutangNameCtrl.text = vm.customerName;
    _piutangPhoneCtrl.text = vm.customerPhone;
    if (vm.overallDiscInput > 0) {
      _discCtrl.text = '${vm.overallDiscInput.round()}';
    }
    if (vm.platformFee > 0) _feeCtrl.text = '${vm.platformFee}';
    _cashCtrl.text = '${vm.cartNetDue}';
    _initSplitHalf();

    _cashCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  void _initSplitHalf() {
    final due = widget.vm.cartNetDue;
    final halfQris = roundToThousand(due / 2.0).clamp(0, due);
    final halfCash = (due - halfQris).clamp(0, due);
    _syncingSplit = true;
    _splitQrisCtrl.text = '$halfQris';
    _splitCashCtrl.text = '$halfCash';
    _syncingSplit = false;
  }

  void _applySplitQris(int qrisVal) {
    final due = widget.vm.cartNetDue;
    final safeQ = qrisVal.clamp(0, due);
    final safeC = (due - safeQ).clamp(0, due);
    _syncingSplit = true;
    _splitQrisCtrl.text = '$safeQ';
    _splitCashCtrl.text = '$safeC';
    _syncingSplit = false;
    setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _memberSearchCtrl.dispose();
    _voucherCtrl.dispose();
    _discCtrl.dispose();
    _feeCtrl.dispose();
    _cashCtrl.dispose();
    _splitQrisCtrl.dispose();
    _splitCashCtrl.dispose();
    _refCtrl.dispose();
    _piutangNameCtrl.dispose();
    _piutangPhoneCtrl.dispose();
    _piutangNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickProof(ImageSource src) async {
    try {
      final f = await _picker.pickImage(
        source: src,
        maxWidth: 720,
        imageQuality: 74,
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (mounted) setState(() => _proofBytes = bytes);
    } catch (_) {}
  }

  Future<void> _lookupMember() async {
    final q = _memberSearchCtrl.text.trim();
    if (q.isEmpty) return;
    final found = await widget.vm.lookupMember(q);
    if (!mounted) return;
    if (found != null) {
      _nameCtrl.text = found.name;
      _phoneCtrl.text = found.phone;
      PosToast.show(context, 'Member ${found.name} (${found.points} Poin) terpasang!');
    } else {
      PosToast.show(context, 'Member tidak ditemukan di database.', isWarning: true);
    }
  }

  Future<void> _applyPromoCode() async {
    final code = _voucherCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() => _checkingVoucher = true);
    final err = await widget.vm.applyPromoCode(code);
    if (!mounted) return;
    setState(() => _checkingVoucher = false);
    if (err != null) {
      PosToast.show(context, err, isWarning: true);
    } else {
      PosToast.show(context, 'Kode voucher "${code.toUpperCase()}" berhasil dipasang!');
      _syncAmountsAfterDiscountChange();
    }
  }

  void _syncAmountsAfterDiscountChange() {
    final due = widget.vm.cartNetDue;
    _cashCtrl.text = '$due';
    _initSplitHalf();
    setState(() {});
  }

  Future<void> _commit() async {
    final vm = widget.vm;
    vm.setCustomerInfo(name: _nameCtrl.text.trim(), phone: _phoneCtrl.text.trim());
    final cashVal = int.tryParse(_cashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final spQris = int.tryParse(_splitQrisCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final spCash = int.tryParse(_splitCashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

    setState(() => _submitting = true);
    try {
      final tx = await vm.checkout(
        paymentMethod: _method,
        cashReceived: cashVal,
        splitCash: spCash,
        splitQris: spQris,
        qrisVerified: _qrisVerified,
        referenceNote: _refCtrl.text.trim(),
        proofPhotoBytes: _proofBytes,
        piutangName: _piutangNameCtrl.text.trim(),
        piutangPhone: _piutangPhoneCtrl.text.trim(),
        piutangDueDate: todayStrWib(_piutangDue),
        piutangNote: _piutangNoteCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _completedTx = tx;
        _showSuccessVortex = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
  }

  void _onVortexDone() {
    final tx = _completedTx;
    final vm = widget.vm;
    final nav = Navigator.of(context);
    nav.pop();
    if (tx != null) {
      PosReceiptModal.show(nav.context, vm: vm, tx: tx);
    }
  }

  void _openFullscreenQris(String payload, int amount) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'QRIS ${_qrisBank == 'bri' ? 'BRI' : 'Mandiri'} • ${widget.vm.settings.storeName}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                _qrisStatic
                    ? 'QRIS Statis (Pelanggan ketik nominal manual)'
                    : 'Nominal Pas: ${formatRupiah(amount)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F766E),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: NfColors.hairlineLight),
                ),
                child: QrImageView(
                  data: payload,
                  size: 260,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Tutup Layar Penuh', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final vm = widget.vm;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) {
        final due = vm.cartNetDue;
        final cashVal = int.tryParse(_cashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final change = (cashVal - due).clamp(0, 999999999);
        final spQris = int.tryParse(_splitQrisCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final spCash = int.tryParse(_splitCashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final splitValid = spQris > 0 && spCash > 0 && (spQris + spCash) == due;

        final qrisAmount = _method == 'Split' ? spQris : due;
        final qrisPayload = QrisEngine.buildDynamicPayload(
          vm.settings.payloadForBank(_qrisBank),
          qrisAmount,
          forceStatic: _qrisStatic,
        );

        final needsFee = const {
          'GoFood',
          'GrabFood',
          'ShopeeFood',
          'TikTok',
          'Marketplace',
        }.contains(vm.salesChannel);

        return Stack(
          children: [
            DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.92,
              maxChildSize: 0.96,
              minChildSize: 0.60,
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
                  const SizedBox(height: 12),

                  // Banner Total Tagihan Odometer
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0B4F4A), Color(0xFF0F766E), Color(0xFF15803D)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TOTAL TAGIHAN (${vm.cartItemCount} ITEM)',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 3),
                              NfRollingPrice(
                                amount: due,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              if (vm.totalDiscountAmount > 0)
                                Text(
                                  'Total Hemat: ${formatRupiah(vm.totalDiscountAmount)}',
                                  style: const TextStyle(
                                    color: Color(0xFFBBF7D0),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (vm.estimatedPointsEarned > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              children: [
                                const Icon(Icons.stars_rounded, color: Color(0xFFFDE047), size: 18),
                                Text(
                                  '+${vm.estimatedPointsEarned} pt',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  const PosSectionHeader(
                    title: '1. Pembeli & Channel',
                    color: Color(0xFF0F766E),
                  ),
                  const SizedBox(height: 10),
                  // 4 Mode Pembeli
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final b in const [
                          (id: 'reguler', label: 'Reguler', icon: Icons.person_rounded, c: Color(0xFF0F766E)),
                          (id: 'member', label: 'Member', icon: Icons.card_membership_rounded, c: Color(0xFFD97706)),
                          (id: 'karyawan', label: 'Karyawan', icon: Icons.badge_rounded, c: Color(0xFF0284C7)),
                          (id: 'reseller', label: 'Reseller', icon: Icons.storefront_rounded, c: Color(0xFF7C3AED)),
                        ]) ...[
                          PosPillChip(
                            label: b.label,
                            icon: b.icon,
                            selected: vm.buyerMode == b.id,
                            color: b.c,
                            compact: true,
                            onTap: () {
                              vm.setBuyerMode(b.id);
                              _syncAmountsAfterDiscountChange();
                            },
                          ),
                          const SizedBox(width: 7),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Input dinamis sesuai mode pembeli
                  PosCard(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (vm.buyerMode == 'reguler') ...[
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _nameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Nama (opsional)',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'No WA (opsional)',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ] else if (vm.buyerMode == 'member') ...[
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _memberSearchCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Cari WA / Nama / Kode Member',
                                    isDense: true,
                                  ),
                                  onSubmitted: (_) => _lookupMember(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _lookupMember,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFD97706),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                child: const Text('Cari', style: TextStyle(fontWeight: FontWeight.w900)),
                              ),
                            ],
                          ),
                          if (vm.activeMember != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706).withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${vm.activeMember!.name} (${vm.activeMember!.tier})',
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                                      ),
                                      PosStatusBadge(
                                        label: '${vm.activeMember!.points} Poin',
                                        color: const Color(0xFFD97706),
                                        compact: true,
                                      ),
                                    ],
                                  ),
                                  if (vm.maxRedeemablePoints >= vm.settings.pointsRedeemUnit) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Tukar Poin (${vm.settings.pointsRedeemUnit} pt = ${formatRupiah(vm.settings.pointsRedeemRp)}):',
                                      style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final mult in [0, 1, 2, 5, 10])
                                          if (mult == 0 ||
                                              mult * vm.settings.pointsRedeemUnit <= vm.maxRedeemablePoints)
                                            PosPillChip(
                                              label: mult == 0
                                                  ? 'Tidak Tukar'
                                                  : '${mult * vm.settings.pointsRedeemUnit} pt',
                                              selected: vm.pointsToRedeem == mult * vm.settings.pointsRedeemUnit,
                                              color: const Color(0xFFD97706),
                                              compact: true,
                                              onTap: () {
                                                vm.setPointsToRedeem(mult * vm.settings.pointsRedeemUnit);
                                                _syncAmountsAfterDiscountChange();
                                              },
                                            ),
                                      ],
                                    ),
                                  ],
                                  if (vm.activeMember!.activeVouchers.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final v in vm.activeMember!.activeVouchers)
                                          PosPillChip(
                                            label: '${v.title} (-${formatShortRupiah(v.discountRp)})',
                                            selected: vm.appliedVoucher?.id == v.id,
                                            color: const Color(0xFF15803D),
                                            compact: true,
                                            onTap: () {
                                              vm.setAppliedVoucher(
                                                vm.appliedVoucher?.id == v.id ? null : v,
                                              );
                                              _syncAmountsAfterDiscountChange();
                                            },
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ] else if (vm.buyerMode == 'karyawan') ...[
                          DropdownButtonFormField<String>(
                            value: vm.selectedBuyerEmployee?.id,
                            decoration: const InputDecoration(
                              labelText: 'Pilih Karyawan NutriFresh',
                              isDense: true,
                            ),
                            items: [
                              for (final e in vm.employees.where((e) => !e.isDummyTerminalAccount))
                                DropdownMenuItem(value: e.id, child: Text('${e.name} • ${e.role}')),
                            ],
                            onChanged: (id) {
                              final emp = firstOrNullOf(vm.employees.where((e) => e.id == id));
                              vm.selectBuyerEmployee(emp);
                              if (emp != null) _nameCtrl.text = emp.name;
                            },
                          ),
                        ] else if (vm.buyerMode == 'reseller') ...[
                          DropdownButtonFormField<String>(
                            value: vm.selectedBuyerReseller?.id,
                            decoration: const InputDecoration(
                              labelText: 'Pilih Mitra Reseller',
                              isDense: true,
                            ),
                            items: [
                              for (final r in vm.resellers)
                                DropdownMenuItem(value: r.id, child: Text(r.displayLabel)),
                            ],
                            onChanged: (id) {
                              final r = firstOrNullOf(vm.resellers.where((e) => e.id == id));
                              vm.selectBuyerReseller(r);
                              if (r != null) {
                                _nameCtrl.text = r.displayLabel;
                                _phoneCtrl.text = r.phone;
                              }
                            },
                          ),
                        ],

                        const SizedBox(height: 10),
                        // Channel Penjualan
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final ch in _channels) ...[
                                PosPillChip(
                                  label: ch,
                                  selected: vm.salesChannel == ch,
                                  color: const Color(0xFF0284C7),
                                  compact: true,
                                  onTap: () => vm.setSalesChannel(ch),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                        if (needsFee) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _feeCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (v) => vm.setPlatformFee(
                              int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Komisi / Biaya Platform (Rp)',
                              prefixText: 'Rp ',
                              isDense: true,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 2. Diskon Nota & Kode Voucher Promo
                  const SizedBox(height: 14),
                  const PosSectionHeader(
                    title: '2. Diskon Nota & Kode Voucher',
                    color: Color(0xFF15803D),
                  ),
                  const SizedBox(height: 8),
                  PosCard(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _voucherCtrl,
                                textCapitalization: TextCapitalization.characters,
                                decoration: InputDecoration(
                                  labelText: 'Kode Voucher Promo (opsional)',
                                  isDense: true,
                                  suffixIcon: vm.appliedVoucher != null
                                      ? IconButton(
                                          icon: const Icon(Icons.close_rounded, size: 18),
                                          onPressed: () {
                                            vm.setAppliedVoucher(null);
                                            _voucherCtrl.clear();
                                            _syncAmountsAfterDiscountChange();
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _checkingVoucher ? null : _applyPromoCode,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF15803D),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Text(
                                _checkingVoucher ? '...' : 'Pakai',
                                style: const TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                          ],
                        ),
                        if (vm.appliedVoucher != null) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: PosStatusBadge(
                              label:
                                  '${vm.appliedVoucher!.code}: -${formatRupiah(vm.voucherDiscountAmount)}',
                              color: const Color(0xFF15803D),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _discCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (v) {
                                  final parsed = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                                  vm.setOverallDiscount(type: vm.overallDiscType, value: parsed);
                                  _syncAmountsAfterDiscountChange();
                                },
                                decoration: InputDecoration(
                                  labelText: vm.overallDiscType == 'percent'
                                      ? 'Diskon Nota (%)'
                                      : 'Diskon Nota (Rp)',
                                  prefixText: vm.overallDiscType == 'percent' ? null : 'Rp ',
                                  suffixText: vm.overallDiscType == 'percent' ? '%' : null,
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 100,
                              child: NfSlidingSegment(
                                options: const ['nominal', 'percent'],
                                labels: const ['Rp', '%'],
                                selected: vm.overallDiscType,
                                accentColor: const Color(0xFF15803D),
                                height: 42,
                                onSelect: (t) {
                                  vm.setOverallDiscount(
                                    type: t,
                                    value: double.tryParse(_discCtrl.text) ?? 0,
                                  );
                                  _syncAmountsAfterDiscountChange();
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final qp in const [
                                (label: 'Rp 10rb', type: 'nominal', val: 10000.0),
                                (label: 'Rp 20rb', type: 'nominal', val: 20000.0),
                                (label: '5%', type: 'percent', val: 5.0),
                                (label: '10%', type: 'percent', val: 10.0),
                                (label: 'Reset', type: 'nominal', val: 0.0),
                              ]) ...[
                                PosPillChip(
                                  label: qp.label,
                                  selected: vm.overallDiscType == qp.type &&
                                      vm.overallDiscInput == qp.val &&
                                      qp.val > 0,
                                  color: const Color(0xFF15803D),
                                  compact: true,
                                  onTap: () {
                                    _discCtrl.text = qp.val > 0 ? '${qp.val.round()}' : '';
                                    vm.setOverallDiscount(type: qp.type, value: qp.val);
                                    _syncAmountsAfterDiscountChange();
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Metode Pembayaran (Grid 3x2 Grab Squircle)
                  const SizedBox(height: 16),
                  const PosSectionHeader(
                    title: '3. Pilih Metode Pembayaran',
                    color: Color(0xFF4F46E5),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.55,
                    children: [
                      for (final m in _methods)
                        NfPressScale(
                          onTap: () {
                            NfMotion.tap();
                            setState(() => _method = m.id);
                          },
                          child: AnimatedContainer(
                            duration: NfMotion.d(NfMotion.fast),
                            decoration: BoxDecoration(
                              gradient: _method == m.id
                                  ? LinearGradient(
                                      colors: [
                                        Color.lerp(m.color, Colors.white, 0.14)!,
                                        m.color,
                                      ],
                                    )
                                  : null,
                              color: _method == m.id
                                  ? null
                                  : (isDark ? NfColors.cardDark : Colors.white),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: _method == m.id
                                    ? Colors.transparent
                                    : m.color.withValues(alpha: isDark ? 0.28 : 0.18),
                              ),
                              boxShadow: _method == m.id
                                  ? [
                                      BoxShadow(
                                        color: m.color.withValues(alpha: 0.28),
                                        blurRadius: 12,
                                        offset: const Offset(0, 5),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  m.icon,
                                  size: 21,
                                  color: _method == m.id ? Colors.white : m.color,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  m.label,
                                  style: TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w900,
                                    color: _method == m.id
                                        ? Colors.white
                                        : (isDark ? NfColors.inkDark : NfColors.inkLight),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),

                  const SizedBox(height: 14),
                  // Panel Detail Pembayaran Sesuai Metode
                  AnimatedSize(
                    duration: NfMotion.d(NfMotion.medium),
                    curve: NfMotion.glide,
                    child: PosCard(
                      padding: const EdgeInsets.all(14),
                      child: _buildMethodDetail(
                        due: due,
                        cashVal: cashVal,
                        change: change,
                        spQris: spQris,
                        spCash: spCash,
                        splitValid: splitValid,
                        qrisAmount: qrisAmount,
                        qrisPayload: qrisPayload,
                        muted: muted,
                        isDark: isDark,
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),
                  PosGradientButton(
                    label: _method == 'Piutang'
                        ? 'Simpan Nota Piutang (${formatRupiah(due)})'
                        : 'Selesaikan Pembayaran (${formatRupiah(due)})',
                    icon: Icons.check_circle_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 54,
                    loading: _submitting,
                    disabled: (_method == 'Tunai' && cashVal < due) ||
                        (_method == 'Split' && !splitValid),
                    onTap: _commit,
                  ),
                ],
              ),
            ),
            if (_showSuccessVortex)
              Positioned.fill(
                child: NfSuccessVortexOverlay(
                  label: 'Transaksi Lunas!',
                  onComplete: _onVortexDone,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMethodDetail({
    required int due,
    required int cashVal,
    required int change,
    required int spQris,
    required int spCash,
    required bool splitValid,
    required int qrisAmount,
    required String qrisPayload,
    required Color muted,
    required bool isDark,
  }) {
    if (_method == 'Tunai') {
      final ceil50 = ((due / 50000).ceil() * 50000).clamp(50000, 999999999);
      final ceil100 = ((due / 100000).ceil() * 100000).clamp(100000, 999999999);
      final quickPills = <int>{due, ceil50, ceil100}.toList()..sort();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final amt in quickPills)
                PosPillChip(
                  label: amt == due ? 'Uang Pas (${formatShortRupiah(amt)})' : formatRupiah(amt),
                  selected: cashVal == amt,
                  color: const Color(0xFF15803D),
                  compact: true,
                  onTap: () => _cashCtrl.text = '$amt',
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cashCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Uang Tunai Diterima (Rp)',
              prefixText: 'Rp ',
            ),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: (cashVal >= due ? const Color(0xFF15803D) : NfColors.danger)
                  .withValues(alpha: isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  cashVal >= due ? 'Kembalian Pelanggan' : 'Kurang Bayar',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                NfRollingPrice(
                  amount: cashVal >= due ? change : (due - cashVal),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: cashVal >= due ? const Color(0xFF15803D) : NfColors.danger,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_method == 'QRIS' || _method == 'Split') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_method == 'Split') ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                PosPillChip(
                  label: '50% / 50%',
                  selected: false,
                  color: const Color(0xFF4F46E5),
                  compact: true,
                  onTap: () => _applySplitQris(roundToThousand(due / 2.0)),
                ),
                for (final q in const [30000, 50000, 100000])
                  if (q < due)
                    PosPillChip(
                      label: 'QRIS ${formatShortRupiah(q)}',
                      selected: spQris == q,
                      color: const Color(0xFF4F46E5),
                      compact: true,
                      onTap: () => _applySplitQris(q),
                    ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _splitQrisCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (v) {
                      if (_syncingSplit) return;
                      final q = int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0;
                      _syncingSplit = true;
                      _splitCashCtrl.text = '${(due - q).clamp(0, due)}';
                      _syncingSplit = false;
                      setState(() {});
                    },
                    decoration: const InputDecoration(
                      labelText: 'Porsi QRIS (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _splitCashCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (v) {
                      if (_syncingSplit) return;
                      final c = int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0;
                      _syncingSplit = true;
                      _splitQrisCtrl.text = '${(due - c).clamp(0, due)}';
                      _syncingSplit = false;
                      setState(() {});
                    },
                    decoration: const InputDecoration(
                      labelText: 'Porsi Tunai (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            if (!splitValid) ...[
              const SizedBox(height: 6),
              const Text(
                'Porsi QRIS + Tunai wajib > Rp 0 dan total pas sesuai tagihan.',
                style: TextStyle(color: NfColors.danger, fontSize: 11.2, fontWeight: FontWeight.w800),
              ),
            ],
            const SizedBox(height: 12),
          ],

          // Bank switcher Mandiri | BRI + Dinamis | Statis
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PosPillChip(
                label: 'QRIS Mandiri',
                icon: Icons.qr_code_2_rounded,
                selected: _qrisBank == 'mandiri',
                color: const Color(0xFF0F766E),
                compact: true,
                onTap: () => setState(() => _qrisBank = 'mandiri'),
              ),
              const SizedBox(width: 8),
              PosPillChip(
                label: 'QRIS BRI',
                icon: Icons.qr_code_2_rounded,
                selected: _qrisBank == 'bri',
                color: const Color(0xFF0284C7),
                compact: true,
                onTap: () => setState(() => _qrisBank = 'bri'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (qrisPayload.isNotEmpty)
            Center(
              child: GestureDetector(
                onTap: () => _openFullscreenQris(qrisPayload, qrisAmount),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: NfColors.hairlineLight),
                  ),
                  child: Column(
                    children: [
                      QrImageView(
                        data: qrisPayload,
                        size: 185,
                        backgroundColor: Colors.white,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _qrisStatic
                            ? 'Mode Statis • Ketuk untuk Perbesar'
                            : 'Dinamis ${formatRupiah(qrisAmount)} • Ketuk Perbesar',
                        style: const TextStyle(
                          color: Color(0xFF0F766E),
                          fontSize: 11.2,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _qrisStatic = !_qrisStatic),
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: Text(
                  _qrisStatic ? 'Ubah ke Dinamis (Pas)' : 'Ubah ke Statis (Manual)',
                  style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _qrisVerified = !_qrisVerified),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  NfSpringCheckbox(
                    value: _qrisVerified,
                    activeColor: const Color(0xFF15803D),
                    onChanged: () => setState(() => _qrisVerified = !_qrisVerified),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Notifikasi dana masuk merchant sudah dicek',
                      style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _buildNonCashProofRow(muted),
        ],
      );
    }

    if (_method == 'Transfer' || _method == 'Debit') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_method == 'Transfer' && widget.vm.settings.bankTransferInfo.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.vm.settings.bankTransferInfo,
                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700, height: 1.4),
              ),
            ),
            const SizedBox(height: 10),
          ],
          _buildNonCashProofRow(muted),
        ],
      );
    }

    // Piutang
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _piutangNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Nama Penanggung Jawab Piutang *',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _piutangPhoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'No. WhatsApp (untuk penagihan)',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _piutangDue,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _piutangDue = picked);
                },
                icon: const Icon(Icons.event_rounded, size: 17),
                label: Text(
                  'Jatuh Tempo: ${formatShortDateId(_piutangDue)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _piutangNoteCtrl,
          decoration: const InputDecoration(
            labelText: 'Catatan Piutang (otomatis sinkron ke Office)',
            isDense: true,
          ),
        ),
      ],
    );
  }

  Widget _buildNonCashProofRow(Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _refCtrl,
          decoration: const InputDecoration(
            labelText: 'No. Referensi / Nama Pengirim (opsional)',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickProof(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_rounded, size: 17),
                label: const Text('Foto Bukti', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickProof(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded, size: 17),
                label: const Text('Galeri', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
        if (_proofBytes != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(_proofBytes!, width: 52, height: 52, fit: BoxFit.cover),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bukti bayar siap diunggah otomatis saat simpan.',
                  style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _proofBytes = null),
                icon: const Icon(Icons.close_rounded, color: NfColors.danger),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
