import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_receipt_modal.dart';

/// Modal Pembayaran Khusus Pembayaran (100% Bersih, Tanpa Form Pembeli/Channel/Diskon!):
/// - Header Total Tagihan Ringkas + Lencana Info Pembeli/Channel/Hemat
/// - 6 Metode Bayar (Tunai, QRIS Mandiri/BRI Dinamis/Statis, Split, Transfer, Debit EDC, Piutang)
/// - Tombol "Selesaikan Pembayaran" STICKY di bawah layar + NfSuccessVortexOverlay -> Struk!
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
  String _splitSecondChannel = 'qris'; // 'qris' | 'transfer' | 'debit'
  int _selectedBankIdx = 0;
  late String _qrisBank;
  bool _qrisStatic = false;
  bool _qrisVerified = false;
  bool _submitting = false;
  bool _showSuccessVortex = false;
  PosTransaction? _completedTx;

  Uint8List? _proofBytes;
  final _picker = ImagePicker();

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

  @override
  void initState() {
    super.initState();
    final vm = widget.vm;
    _qrisBank = vm.settings.qrisActiveBank;
    _piutangNameCtrl.text = vm.customerName;
    _piutangPhoneCtrl.text = vm.customerPhone;
    _cashCtrl.text = '${vm.cartNetDue}';
    _initSplitHalf();

    // Otomatis pilih metode bayar sesuai pesanan online yang sedang dilunasi
    final linked = vm.activeLinkedOnlineOrder;
    if (linked != null && vm.isSettlingLinkedOrder) {
      final pm = linked.paymentMethod.toLowerCase();
      if (pm.contains('qris')) {
        _method = 'QRIS';
      } else if (pm.contains('transfer') || pm.contains('bca') || pm.contains('bri') || pm.contains('mandiri')) {
        _method = 'Transfer';
      } else {
        _method = 'Tunai';
      }
    }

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

  Future<void> _commit() async {
    final vm = widget.vm;
    final cashVal = int.tryParse(_cashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final spNonCash = int.tryParse(_splitQrisCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final spCash = int.tryParse(_splitCashCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final spQris = (_method == 'Split' && _splitSecondChannel == 'qris') ? spNonCash : 0;
    final spTransfer = (_method == 'Split' && _splitSecondChannel != 'qris') ? spNonCash : 0;

    final accounts = vm.settings.bankAccounts;
    final chosenBank = accounts.isNotEmpty
        ? accounts[_selectedBankIdx.clamp(0, accounts.length - 1)]
        : null;
    final rawRef = _refCtrl.text.trim();
    String finalRef = rawRef;
    if ((_method == 'Transfer' || (_method == 'Split' && _splitSecondChannel == 'transfer')) &&
        chosenBank != null) {
      final tag = '${chosenBank.bankName} (${chosenBank.accountHolder})';
      finalRef = rawRef.isEmpty ? tag : '$tag • $rawRef';
    } else if (_method == 'Split' && _splitSecondChannel == 'debit') {
      finalRef = rawRef.isEmpty ? 'Split Tunai + Debit EDC' : 'Debit EDC • $rawRef';
    }

    setState(() => _submitting = true);
    try {
      final tx = await vm.checkout(
        paymentMethod: _method,
        cashReceived: cashVal,
        splitCash: spCash,
        splitQris: spQris,
        splitTransfer: spTransfer,
        qrisVerified: _qrisVerified,
        referenceNote: finalRef,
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

  String _buyerSummaryLabel(PosViewModel vm) {
    switch (vm.buyerMode) {
      case 'member':
        return 'Member: ${vm.activeMember?.name ?? (vm.customerName.isNotEmpty ? vm.customerName : 'Belum dipilih')}';
      case 'karyawan':
        return 'Karyawan: ${vm.selectedBuyerEmployee?.name ?? 'Belum dipilih'}';
      case 'reseller':
        return 'Reseller: ${vm.selectedBuyerReseller?.name ?? 'Belum dipilih'}';
      default:
        return vm.customerName.trim().isNotEmpty ? vm.customerName.trim() : 'Pelanggan Reguler';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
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

        final canSubmit = !((_method == 'Tunai' && cashVal < due) ||
            (_method == 'Split' && !splitValid));

        return Stack(
          children: [
            DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.86,
              maxChildSize: 0.94,
              minChildSize: 0.58,
              builder: (_, scrollCtrl) => Column(
                children: [
                  // Header Tetap: Drag Handle + Kartu Total Tagihan Ringkas
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF0B4F4A), Color(0xFF0F766E), Color(0xFF15803D)],
                            ),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F766E).withValues(alpha: 0.28),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'TOTAL PEMBAYARAN (${vm.cartItemCount} ITEM)',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.84),
                                      fontSize: 10.4,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  if (vm.estimatedPointsEarned > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.20),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        '+${vm.estimatedPointsEarned} Poin',
                                        style: const TextStyle(
                                          color: Color(0xFFFDE047),
                                          fontSize: 10.4,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              NfRollingPrice(
                                amount: due,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  _heroMetaPill(Icons.person_rounded, _buyerSummaryLabel(vm)),
                                  _heroMetaPill(Icons.storefront_rounded, vm.salesChannel),
                                  if (vm.totalDiscountAmount > 0)
                                    _heroMetaPill(
                                      Icons.local_offer_rounded,
                                      'Hemat ${formatShortRupiah(vm.totalDiscountAmount)}',
                                      highlight: true,
                                    ),
                                  if (vm.prepaidDp > 0)
                                    _heroMetaPill(
                                      Icons.verified_rounded,
                                      'DP -${formatShortRupiah(vm.prepaidDp)}',
                                      highlight: true,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Bagian Tengah Scrollable: KHUSUS Metode Bayar + Detail Bayar
                  Expanded(
                    child: ListView(
                      controller: scrollCtrl,
                      padding: EdgeInsets.fromLTRB(18, 4, 18, bottomInset + 18),
                      children: [
                        const PosSectionHeader(
                          title: 'Pilih Metode Pembayaran',
                          color: Color(0xFF0F766E),
                        ),
                        const SizedBox(height: 10),
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.62,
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
                        const SizedBox(height: 12),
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
                      ],
                    ),
                  ),

                  // Tombol Konfirmasi Bayar STICKY di bawah (kasir tidak perlu scroll!)
                  Container(
                    padding: EdgeInsets.fromLTRB(18, 10, 18, bottomInset > 0 ? 10 : 16),
                    decoration: BoxDecoration(
                      color: isDark ? NfColors.surfaceDark : Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: PosGradientButton(
                        label: _method == 'Piutang'
                            ? 'Simpan Nota Piutang (${formatRupiah(due)})'
                            : 'Selesaikan Pembayaran (${formatRupiah(due)})',
                        icon: Icons.check_circle_rounded,
                        colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                        height: 52,
                        loading: _submitting,
                        disabled: !canSubmit,
                        onTap: _commit,
                      ),
                    ),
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

  Widget _heroMetaPill(IconData icon, String label, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFFBBF7D0).withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 12.5,
            color: highlight ? const Color(0xFFBBF7D0) : Colors.white,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: highlight ? const Color(0xFFBBF7D0) : Colors.white,
                fontSize: 10.6,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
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
      final next100 = ceil100 == due ? ceil100 + 50000 : ceil100 + 100000;
      final quickPills = <int>{due, ceil50, ceil100, next100}.toList()..sort();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final amt in quickPills.take(4))
                PosPillChip(
                  label: amt == due ? 'Uang Pas' : formatRupiah(amt),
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
            decoration: InputDecoration(
              labelText: 'Uang Tunai Diterima (Rp)',
              prefixText: 'Rp ',
              suffixText: cashVal > 0 ? formatRupiah(cashVal) : null,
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
                    fontSize: 20,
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
      final showQrisArea = _method == 'QRIS' || _splitSecondChannel == 'qris';
      final showTransferArea = _method == 'Split' && _splitSecondChannel == 'transfer';
      final secondLabel = _splitSecondChannel == 'qris'
          ? 'QRIS'
          : (_splitSecondChannel == 'transfer' ? 'Transfer' : 'Debit EDC');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_method == 'Split') ...[
            Text(
              'Kombinasi Tunai + Non-Tunai:',
              style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final ch in const [
                  (id: 'qris', label: 'Tunai + QRIS', icon: Icons.qr_code_2_rounded, color: Color(0xFF0F766E)),
                  (id: 'transfer', label: 'Tunai + Transfer', icon: Icons.account_balance_rounded, color: Color(0xFF0284C7)),
                  (id: 'debit', label: 'Tunai + Debit', icon: Icons.credit_card_rounded, color: Color(0xFF7C3AED)),
                ])
                  PosPillChip(
                    label: ch.label,
                    icon: ch.icon,
                    selected: _splitSecondChannel == ch.id,
                    color: ch.color,
                    compact: true,
                    onTap: () => setState(() => _splitSecondChannel = ch.id),
                  ),
              ],
            ),
            const SizedBox(height: 10),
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
                      label: '$secondLabel ${formatShortRupiah(q)}',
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
                    decoration: InputDecoration(
                      labelText: 'Porsi $secondLabel (Rp)',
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
              Text(
                'Porsi $secondLabel + Tunai wajib > Rp 0 dan total pas sesuai tagihan.',
                style: const TextStyle(color: NfColors.danger, fontSize: 11.2, fontWeight: FontWeight.w800),
              ),
            ],
            const SizedBox(height: 12),
          ],
          if (showTransferArea) ...[
            _buildBankAccountsPicker(isDark, muted),
            const SizedBox(height: 10),
          ],
          if (showQrisArea) ...[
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
                        if (_qrisStatic && widget.vm.settings.qrisStaticImg.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(
                              widget.vm.settings.qrisStaticImg,
                              width: 185,
                              height: 185,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => QrImageView(
                                data: qrisPayload,
                                size: 185,
                                backgroundColor: Colors.white,
                              ),
                            ),
                          )
                        else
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
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _qrisStatic = !_qrisStatic),
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: Text(
                  _qrisStatic ? 'Ubah ke Dinamis (Pas)' : 'Ubah ke Statis (Manual)',
                  style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                ),
              ),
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
          ],
          _buildNonCashProofRow(muted),
        ],
      );
    }

    if (_method == 'Transfer' || _method == 'Debit') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_method == 'Transfer') ...[
            _buildBankAccountsPicker(isDark, muted),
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
        OutlinedButton.icon(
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

  Widget _buildBankAccountsPicker(bool isDark, Color muted) {
    final accounts = widget.vm.settings.bankAccounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Pilih Rekening Tujuan Transfer (Ketuk Salin untuk kirim ke pelanggan):',
          style: TextStyle(fontSize: 11.3, color: muted, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < accounts.length; i++) ...[
          Builder(
            builder: (_) {
              final acc = accounts[i];
              final selected = _selectedBankIdx == i;
              final bankColor = acc.isBri
                  ? const Color(0xFF00529C)
                  : (acc.isMandiri ? const Color(0xFF0F4C81) : const Color(0xFF0284C7));
              final displayColor = isDark
                  ? Color.lerp(bankColor, Colors.white, 0.45)!
                  : bankColor;
              return Padding(
                padding: EdgeInsets.only(bottom: i == accounts.length - 1 ? 0 : 8),
                child: NfPressScale(
                  scale: 0.985,
                  onTap: () => setState(() => _selectedBankIdx = i),
                  child: AnimatedContainer(
                    duration: NfMotion.d(NfMotion.fast),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: selected
                          ? bankColor.withValues(alpha: isDark ? 0.24 : 0.09)
                          : (isDark ? NfColors.surfaceDark : const Color(0xFFF7F9FA)),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? displayColor
                            : muted.withValues(alpha: 0.22),
                        width: selected ? 1.8 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: bankColor.withValues(alpha: isDark ? 0.34 : 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.account_balance_rounded,
                            color: displayColor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: bankColor,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      acc.bankName,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  if (selected) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      'Tujuan Dipilih',
                                      style: TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: FontWeight.w900,
                                        color: displayColor,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                acc.formattedNumber,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.4,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Text(
                                'a.n. ${acc.accountHolder}',
                                style: TextStyle(
                                  fontSize: 11.2,
                                  color: muted,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: acc.accountNumber));
                            NfMotion.tap();
                            PosToast.show(
                              context,
                              'No. Rek ${acc.bankName} (${acc.accountNumber}) disalin!',
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            side: BorderSide(color: displayColor.withValues(alpha: 0.45)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                          icon: Icon(Icons.copy_rounded, size: 14, color: displayColor),
                          label: Text(
                            'Salin',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: displayColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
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
