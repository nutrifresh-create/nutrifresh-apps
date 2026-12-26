import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_receipt_modal.dart';

/// Modal Pembayaran Kasir Adaptif HP & Tablet (v2.7.0):
/// - Tombol 6 metode bayar compact (tinggi 46–48px) sehingga tidak mendominasi layar
/// - Area Nominal Total, Input Uang Diterima (titik ribuan otomatis + clear), Chip Uang Cepat & Kembalian dibuat BESAR & menonjol!
/// - Pada Tablet (`width >= 720`), otomatis tampil **2 kolom berdampingan** (Kiri: Total & Metode | Kanan: Nominal & Bayar).
/// - Dilengkapi Simpan/Bagikan PNG QRIS, Switcher Bank/Statis di Layar Penuh QRIS, & Validasi Pre-Checkout.
class PosPaymentModal extends StatefulWidget {
  const PosPaymentModal({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    final err = vm.validatePreCheckout();
    if (err != null) {
      PosToast.show(context, err, isWarning: true);
      return Future.value();
    }
    final screenW = MediaQuery.sizeOf(context).width;
    return NfMotion.showSmoothSheet<void>(
      context: context,
      maxWidth: screenW >= 720 ? 880 : null,
      builder: (_) => PosPaymentModal(vm: vm),
    );
  }

  @override
  State<PosPaymentModal> createState() => _PosPaymentModalState();
}

class _PosPaymentModalState extends State<PosPaymentModal> {
  String _method = 'Tunai';
  String _splitSecondChannel = 'qris'; // 'qris' | 'transfer' | 'debit'
  late String _transferBank;
  late String _qrisBank;
  bool _qrisStatic = false;
  bool _qrisVerified = false;
  bool _submitting = false;
  bool _sharingQris = false;
  bool _showSuccessVortex = false;
  PosTransaction? _completedTx;

  Uint8List? _proofBytes;
  final _picker = ImagePicker();
  final _qrisCaptureKey = GlobalKey();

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
    (id: 'Debit', label: 'Debit', icon: Icons.credit_card_rounded, color: Color(0xFF7C3AED)),
    (id: 'Piutang', label: 'Piutang', icon: Icons.receipt_long_rounded, color: Color(0xFFD97706)),
  ];

  @override
  void initState() {
    super.initState();
    final vm = widget.vm;
    _qrisBank = vm.settings.qrisActiveBank;
    _transferBank = vm.settings.transferActiveBank;
    _piutangNameCtrl.text = vm.customerName;
    _piutangPhoneCtrl.text = vm.customerPhone;
    _cashCtrl.text = formatIntThousands(vm.cartNetDue);
    _initSplitHalf();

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
    _splitQrisCtrl.text = formatIntThousands(halfQris);
    _splitCashCtrl.text = formatIntThousands(halfCash);
    _syncingSplit = false;
  }

  void _applySplitQris(int qrisVal) {
    final due = widget.vm.cartNetDue;
    final safeQ = qrisVal.clamp(0, due);
    final safeC = (due - safeQ).clamp(0, due);
    _syncingSplit = true;
    _splitQrisCtrl.text = formatIntThousands(safeQ);
    _splitCashCtrl.text = formatIntThousands(safeC);
    _syncingSplit = false;
    setState(() {});
  }

  void _setCashAmount(int val) {
    NfMotion.tap();
    final safe = val.clamp(0, 999999999);
    _cashCtrl.text = safe > 0 ? formatIntThousands(safe) : '';
    _cashCtrl.selection = TextSelection.collapsed(offset: _cashCtrl.text.length);
  }

  void _addCashDelta(int delta) {
    final cur = parseFormattedInt(_cashCtrl.text);
    _setCashAmount(cur + delta);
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

  Future<void> _shareQrisPng(int qrisAmount) async {
    if (_sharingQris) return;
    setState(() => _sharingQris = true);
    try {
      final boundary =
          _qrisCaptureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('QRIS belum siap ditangkap.');
      final img = await boundary.toImage(pixelRatio: 3.0);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('Gagal konversi PNG QRIS.');
      final bankLabel = _qrisBank == 'bri' ? 'BRI' : 'Mandiri';
      await nfSharePngBytes(
        bd.buffer.asUint8List(),
        fileName: 'QRIS_${bankLabel}_$qrisAmount.png',
        text: _qrisStatic
            ? 'QRIS $bankLabel ${widget.vm.settings.storeName} (Total ${formatRupiah(qrisAmount)})'
            : 'QRIS Dinamis $bankLabel ${widget.vm.settings.storeName} — Nominal Pas ${formatRupiah(qrisAmount)}',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal simpan PNG QRIS: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sharingQris = false);
    }
  }

  Future<void> _commit() async {
    if (_submitting) return;
    final vm = widget.vm;
    final cashVal = parseFormattedInt(_cashCtrl.text);
    final spNonCash = parseFormattedInt(_splitQrisCtrl.text);
    final spCash = parseFormattedInt(_splitCashCtrl.text);
    final spQris = (_method == 'Split' && _splitSecondChannel == 'qris') ? spNonCash : 0;
    final spTransfer = (_method == 'Split' && _splitSecondChannel != 'qris') ? spNonCash : 0;

    final chosenBank = vm.settings.bankAccountFor(_transferBank);
    final rawRef = _refCtrl.text.trim();
    String finalRef = rawRef;
    if (_method == 'Transfer' || (_method == 'Split' && _splitSecondChannel == 'transfer')) {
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

  void _openFullscreenQris(int amount) {
    final fullKey = GlobalKey();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final payload = QrisEngine.buildDynamicPayload(
            widget.vm.settings.payloadForBank(_qrisBank),
            amount,
            forceStatic: _qrisStatic,
          );
          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PosPillChip(
                        label: 'Mandiri',
                        selected: _qrisBank == 'mandiri',
                        color: const Color(0xFF0F766E),
                        compact: true,
                        onTap: () {
                          setState(() => _qrisBank = 'mandiri');
                          setDlg(() {});
                        },
                      ),
                      const SizedBox(width: 6),
                      PosPillChip(
                        label: 'BRI',
                        selected: _qrisBank == 'bri',
                        color: const Color(0xFF0284C7),
                        compact: true,
                        onTap: () {
                          setState(() => _qrisBank = 'bri');
                          setDlg(() {});
                        },
                      ),
                      const SizedBox(width: 6),
                      PosPillChip(
                        label: _qrisStatic ? 'Statis' : 'Dinamis',
                        selected: true,
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () {
                          setState(() => _qrisStatic = !_qrisStatic);
                          setDlg(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  RepaintBoundary(
                    key: fullKey,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: NfColors.hairlineLight),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'QRIS ${_qrisBank == 'bri' ? 'BRI' : 'Mandiri'} • ${widget.vm.settings.storeName}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _qrisStatic
                                ? 'QRIS Statis • Total ${formatRupiah(amount)}'
                                : 'Nominal Pas: ${formatRupiah(amount)}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_qrisStatic && widget.vm.settings.qrisStaticImg.isNotEmpty)
                            Image.network(
                              widget.vm.settings.qrisStaticImg,
                              width: 250,
                              height: 250,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => QrImageView(
                                data: payload,
                                size: 250,
                                backgroundColor: Colors.white,
                              ),
                            )
                          else
                            QrImageView(
                              data: payload,
                              size: 250,
                              backgroundColor: Colors.white,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            try {
                              final b = fullKey.currentContext?.findRenderObject()
                                  as RenderRepaintBoundary?;
                              if (b == null) return;
                              final img = await b.toImage(pixelRatio: 3.0);
                              final bd = await img.toByteData(format: ui.ImageByteFormat.png);
                              if (bd == null) return;
                              await nfSharePngBytes(
                                bd.buffer.asUint8List(),
                                fileName: 'QRIS_${_qrisBank}_$amount.png',
                                text: 'QRIS ${widget.vm.settings.storeName} (${formatRupiah(amount)})',
                              );
                            } catch (e) {
                              if (ctx.mounted) {
                                PosToast.show(ctx, 'Gagal simpan PNG: $e', isError: true);
                              }
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.download_rounded, size: 17),
                          label: const Text('PNG', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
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

  String _vortexLabel() {
    final tx = _completedTx;
    if (tx == null) return 'Transaksi Berhasil!';
    if (tx.isOfflinePending) return 'Tersimpan Offline!';
    if (tx.paymentMethod == 'Piutang') return 'Nota Piutang Disimpan!';
    return 'Transaksi Lunas!';
  }

  List<int> _buildSmartCashPills(int due) {
    final set = <int>{due};
    if (due < 10000) {
      set.addAll([10000, 20000, 50000]);
    } else if (due < 20000) {
      set.addAll([20000, 50000, 100000]);
    } else if (due < 50000) {
      final ceil10 = ((due / 10000).ceil() * 10000);
      set.addAll([if (ceil10 > due) ceil10, 50000, 100000]);
    } else {
      final ceil50 = ((due / 50000).ceil() * 50000);
      final ceil100 = ((due / 100000).ceil() * 100000);
      final next100 = ceil100 == due ? ceil100 + 50000 : ceil100 + 100000;
      set.addAll([ceil50, ceil100, next100]);
    }
    final list = set.where((v) => v >= due).toList()..sort();
    return list.take(5).toList();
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
        final cashVal = parseFormattedInt(_cashCtrl.text);
        final change = (cashVal - due).clamp(0, 999999999);
        final spQris = parseFormattedInt(_splitQrisCtrl.text);
        final spCash = parseFormattedInt(_splitCashCtrl.text);
        final splitValid = spQris > 0 && spCash > 0 && (spQris + spCash) == due;

        final qrisAmount = _method == 'Split' ? spQris : due;
        final qrisPayload = QrisEngine.buildDynamicPayload(
          vm.settings.payloadForBank(_qrisBank),
          qrisAmount,
          forceStatic: _qrisStatic,
        );

        final canSubmit = !((_method == 'Tunai' && cashVal < due) ||
            (_method == 'Split' && !splitValid));
        final willAutoPrint = vm.autoPrint && vm.savedPrinter != null;

        return LayoutBuilder(
          builder: (_, constraints) {
            final isTablet = constraints.maxWidth >= 680;
            return Stack(
              children: [
                DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: isTablet ? 0.88 : 0.88,
                  maxChildSize: 0.95,
                  minChildSize: 0.58,
                  builder: (_, scrollCtrl) => Column(
                    children: [
                      // Drag handle
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Container(
                          width: 42,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: muted.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),

                      // Body: Tablet 2-Kolom | HP 1-Kolom
                      Expanded(
                        child: isTablet
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Kolom Kiri Tablet: Hero Total + 6 Metode Bayar Compact
                                  Expanded(
                                    flex: 44,
                                    child: ListView(
                                      padding: const EdgeInsets.fromLTRB(18, 6, 10, 16),
                                      children: [
                                        _buildHeroTotalCard(vm, due, isTablet: true),
                                        const SizedBox(height: 14),
                                        _buildCompactMethodSelector(
                                          isDark: isDark,
                                          crossAxisCount: 2,
                                        ),
                                      ],
                                    ),
                                  ),
                                  VerticalDivider(
                                    width: 1,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.06),
                                  ),
                                  // Kolom Kanan Tablet: Nominal Besar + Kembalian / QRIS / Transfer
                                  Expanded(
                                    flex: 56,
                                    child: ListView(
                                      controller: scrollCtrl,
                                      padding: EdgeInsets.fromLTRB(14, 6, 18, bottomInset + 16),
                                      children: [
                                        PosCard(
                                          padding: const EdgeInsets.all(16),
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
                                            isTablet: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                    child: _buildHeroTotalCard(vm, due, isTablet: false),
                                  ),
                                  Expanded(
                                    child: ListView(
                                      controller: scrollCtrl,
                                      padding: EdgeInsets.fromLTRB(16, 2, 16, bottomInset + 16),
                                      children: [
                                        _buildCompactMethodSelector(
                                          isDark: isDark,
                                          crossAxisCount: 3,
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
                                              isTablet: false,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ),

                      // Tombol Konfirmasi STICKY di bawah
                      Container(
                        padding: EdgeInsets.fromLTRB(18, 10, 18, bottomInset > 0 ? 10 : 14),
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
                                : (willAutoPrint
                                    ? 'Selesaikan & Cetak Struk (${formatRupiah(due)})'
                                    : 'Selesaikan Pembayaran (${formatRupiah(due)})'),
                            icon: willAutoPrint
                                ? Icons.print_rounded
                                : Icons.check_circle_rounded,
                            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                            height: 54,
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
                      label: _vortexLabel(),
                      onComplete: _onVortexDone,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildHeroTotalCard(PosViewModel vm, int due, {required bool isTablet}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: isTablet ? 16 : 13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B4F4A), Color(0xFF0F766E), Color(0xFF15803D)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F766E).withValues(alpha: 0.26),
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
                'TOTAL TAGIHAN (${vm.cartGoodsCount} ITEM)',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 10.6,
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
                      fontSize: 10.6,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          NfRollingPrice(
            amount: due,
            style: TextStyle(
              color: Colors.white,
              fontSize: isTablet ? 32 : 30,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              _heroMetaPill(Icons.person_rounded, _buyerSummaryLabel(vm)),
              _heroMetaPill(Icons.storefront_rounded, vm.salesChannel),
              if (vm.cartShippingFee > 0)
                _heroMetaPill(
                  Icons.two_wheeler_rounded,
                  '${vm.cartShippingItem?.name ?? 'Ongkir'} +${formatShortRupiah(vm.cartShippingFee)}',
                  highlight: true,
                ),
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
    );
  }

  /// 6 Tombol Metode Bayar COMPACT dengan tinggi tetap (`46px`) — tidak pernah membengkak di Tablet!
  Widget _buildCompactMethodSelector({
    required bool isDark,
    required int crossAxisCount,
  }) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 7,
        crossAxisSpacing: 7,
        mainAxisExtent: 46,
      ),
      itemCount: _methods.length,
      itemBuilder: (_, i) {
        final m = _methods[i];
        final active = _method == m.id;
        return NfPressScale(
          scale: 0.96,
          onTap: () {
            NfMotion.tap();
            setState(() => _method = m.id);
          },
          child: AnimatedContainer(
            duration: NfMotion.d(NfMotion.fast),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              gradient: active
                  ? LinearGradient(
                      colors: [
                        Color.lerp(m.color, Colors.white, 0.14)!,
                        m.color,
                      ],
                    )
                  : null,
              color: active ? null : (isDark ? NfColors.cardDark : Colors.white),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active
                    ? Colors.transparent
                    : m.color.withValues(alpha: isDark ? 0.30 : 0.22),
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: m.color.withValues(alpha: 0.24),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  m.icon,
                  size: 17,
                  color: active ? Colors.white : m.color,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    m.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: active
                          ? Colors.white
                          : (isDark ? NfColors.inkDark : NfColors.inkLight),
                    ),
                  ),
                ),
              ],
            ),
          ),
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
    required bool isTablet,
  }) {
    if (_method == 'Tunai') {
      final quickPills = _buildSmartCashPills(due);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Input Uang Diterima BESAR dengan auto titik ribuan + tombol Clear
          TextField(
            controller: _cashCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            decoration: InputDecoration(
              labelText: 'Uang Tunai Diterima (Rp)',
              prefixText: 'Rp ',
              prefixStyle: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              suffixIcon: _cashCtrl.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Kosongkan',
                      icon: const Icon(Icons.close_rounded, size: 22),
                      onPressed: () => _setCashAmount(0),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          // Pecahan Uang Cepat yang BESAR & nyaman ditekan di HP maupun Tablet!
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final amt in quickPills)
                NfPressScale(
                  scale: 0.96,
                  onTap: () => _setCashAmount(amt),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: cashVal == amt
                          ? const Color(0xFF15803D)
                          : const Color(0xFF15803D).withValues(alpha: isDark ? 0.18 : 0.09),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF15803D).withValues(alpha: cashVal == amt ? 1 : 0.30),
                      ),
                    ),
                    child: Text(
                      amt == due ? 'Uang Pas' : formatRupiah(amt),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: cashVal == amt
                            ? Colors.white
                            : (isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Baris Tambah Cepat (+10rb, +20rb, +50rb, +100rb) agar kasir tidak wajib buka keyboard
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final delta in const [10000, 20000, 50000, 100000])
                PosPillChip(
                  label: '+${formatShortRupiah(delta).replaceFirst('Rp ', '')}',
                  selected: false,
                  color: const Color(0xFF0F766E),
                  compact: true,
                  onTap: () => _addCashDelta(delta),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // Kotak Kembalian BESAR & MENONJOL
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: (cashVal >= due ? const Color(0xFF15803D) : NfColors.danger)
                  .withValues(alpha: isDark ? 0.20 : 0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: (cashVal >= due ? const Color(0xFF15803D) : NfColors.danger)
                    .withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  cashVal >= due ? 'Kembalian Pelanggan' : 'Kurang Bayar',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                ),
                NfRollingPrice(
                  amount: cashVal >= due ? change : (due - cashVal),
                  style: TextStyle(
                    fontSize: 25,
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
                    inputFormatters: const [NfThousandsInputFormatter()],
                    onChanged: (v) {
                      if (_syncingSplit) return;
                      final q = parseFormattedInt(v);
                      _syncingSplit = true;
                      _splitCashCtrl.text = formatIntThousands((due - q).clamp(0, due));
                      _syncingSplit = false;
                      setState(() {});
                    },
                    decoration: InputDecoration(
                      labelText: 'Porsi $secondLabel (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _splitCashCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [NfThousandsInputFormatter()],
                    onChanged: (v) {
                      if (_syncingSplit) return;
                      final c = parseFormattedInt(v);
                      _syncingSplit = true;
                      _splitQrisCtrl.text = formatIntThousands((due - c).clamp(0, due));
                      _syncingSplit = false;
                      setState(() {});
                    },
                    decoration: InputDecoration(
                      labelText: 'Porsi Tunai (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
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
            const SizedBox(height: 10),
            if (qrisPayload.isNotEmpty)
              Center(
                child: GestureDetector(
                  onTap: () => _openFullscreenQris(qrisAmount),
                  child: RepaintBoundary(
                    key: _qrisCaptureKey,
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
                                width: isTablet ? 200 : 180,
                                height: isTablet ? 200 : 180,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => QrImageView(
                                  data: qrisPayload,
                                  size: isTablet ? 200 : 180,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            )
                          else
                            QrImageView(
                              data: qrisPayload,
                              size: isTablet ? 200 : 180,
                              backgroundColor: Colors.white,
                            ),
                          const SizedBox(height: 4),
                          Text(
                            _qrisStatic
                                ? 'Mode Statis • Ketuk Perbesar'
                                : 'Dinamis ${formatRupiah(qrisAmount)} • Ketuk Perbesar',
                            style: const TextStyle(
                              color: Color(0xFF0F766E),
                              fontSize: 11.4,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _qrisStatic = !_qrisStatic),
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: Text(
                    _qrisStatic ? 'Ke Dinamis (Pas)' : 'Ke Statis',
                    style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: _sharingQris ? null : () => _shareQrisPng(qrisAmount),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 15),
                  label: Text(
                    _sharingQris ? 'Menyiapkan...' : 'Simpan / WA PNG',
                    style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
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
    final acc = widget.vm.settings.bankAccountFor(_transferBank);
    final bankColor = acc.isBri
        ? const Color(0xFF00529C)
        : (acc.isMandiri ? const Color(0xFF003D79) : const Color(0xFF0284C7));
    final displayColor = isDark
        ? Color.lerp(bankColor, Colors.white, 0.45)!
        : bankColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.vm.settings.bankAccounts.length > 1) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PosPillChip(
                label: 'Bank BRI',
                icon: Icons.account_balance_rounded,
                selected: _transferBank == 'bri',
                color: const Color(0xFF00529C),
                compact: true,
                onTap: () => setState(() => _transferBank = 'bri'),
              ),
              const SizedBox(width: 8),
              PosPillChip(
                label: 'Bank Mandiri',
                icon: Icons.account_balance_rounded,
                selected: _transferBank == 'mandiri',
                color: const Color(0xFF0F766E),
                compact: true,
                onTap: () => setState(() => _transferBank = 'mandiri'),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.fast),
          child: Container(
            key: ValueKey('bank_${acc.accountNumber}'),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: bankColor.withValues(alpha: isDark ? 0.24 : 0.08),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: displayColor, width: 1.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: bankColor.withValues(alpha: isDark ? 0.34 : 0.14),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.account_balance_rounded,
                    color: displayColor,
                    size: 21,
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
                          const SizedBox(width: 6),
                          Text(
                            'Rekening Tujuan',
                            style: TextStyle(
                              fontSize: 10.2,
                              fontWeight: FontWeight.w900,
                              color: displayColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        acc.formattedNumber,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                          fontFeatures: [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'a.n. ${acc.accountHolder}',
                        style: TextStyle(
                          fontSize: 11.4,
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
