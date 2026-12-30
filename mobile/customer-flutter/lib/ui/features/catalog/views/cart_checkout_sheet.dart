import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'product_detail_page.dart';

/// Sheet **Keranjang & Checkout Modern 2 Langkah** (`PopScope` back bertahap + Undo langsung di dalam keranjang):
/// - Tanpa tombol ganda `1. Isi Keranjang | 2. Pengiriman & Bayar` — diganti progress bar tipis 2 segmen + `←` Kembali.
/// - **Langkah 1:** Daftar buah bersih, foto tajam, stepper `−/+`, ubah berat/catatan, swipe hapus + **Undo bar in-sheet**.
/// - **Langkah 2:** Kartu terpisah jelas untuk orang awam (`Cara Kirim`, `Penerima & Alamat`, `Voucher & Kode Promo`,
///   `Rencana Pembayaran`, `Ringkasan Biaya`) + tombol WhatsApp sekunder.
class CartCheckoutSheet extends StatefulWidget {
  const CartCheckoutSheet({
    super.key,
    required this.shopVm,
    this.member,
    this.onOpenOrdersTab,
    this.onRequestRelogin,
    this.onRequireMemberAuth,
  });

  final ShopViewModel shopVm;
  final MemberAccount? member;
  final VoidCallback? onOpenOrdersTab;
  final VoidCallback? onRequestRelogin;
  final Future<MemberAccount?> Function({
    AuthMode initialMode,
    String? contextTitle,
    String? contextBanner,
    String? fallbackWaLabel,
    VoidCallback? onFallbackWa,
  })? onRequireMemberAuth;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    MemberAccount? member,
    VoidCallback? onOpenOrdersTab,
    VoidCallback? onRequestRelogin,
    Future<MemberAccount?> Function({
      AuthMode initialMode,
      String? contextTitle,
      String? contextBanner,
      String? fallbackWaLabel,
      VoidCallback? onFallbackWa,
    })? onRequireMemberAuth,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      builder: (_) => CartCheckoutSheet(
        shopVm: shopVm,
        member: member,
        onOpenOrdersTab: onOpenOrdersTab,
        onRequestRelogin: onRequestRelogin,
        onRequireMemberAuth: onRequireMemberAuth,
      ),
    );
  }

  @override
  State<CartCheckoutSheet> createState() => _CartCheckoutSheetState();
}

class _CartCheckoutSheetState extends State<CartCheckoutSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _voucherCtrl = TextEditingController();

  int _step = 0; // 0 = Keranjang, 1 = Pengiriman & Bayar
  MemberAccount? _activeMember;
  String _deliveryMode = 'Kirim ke Rumah';
  String _paymentMethod = 'QRIS'; // 'QRIS' | 'Transfer Bank' | 'Cash / Tunai'
  String? _createdOrderCode;
  String? _createdReceiptToken;
  bool _notifGrantedOnSuccess = true;
  String? _errorMsg;
  bool _showWaFallback = false;
  String? _voucherFeedback;
  bool _voucherOk = false;
  bool _checkingVoucher = false;

  CartItem? _lastDeleted;
  Timer? _undoTimer;
  final Set<String> _collapsingIds = {};

  @override
  void initState() {
    super.initState();
    _initIdentity();
  }

  Future<void> _initIdentity() async {
    _activeMember = widget.member;
    if (_activeMember != null) {
      _nameCtrl.text = _activeMember!.name;
      _phoneCtrl.text = _activeMember!.phone;
      return;
    }
    final draft = await widget.shopVm.readGuestDraft();
    if (!mounted) return;
    _nameCtrl.text = draft['name'] ?? '';
    _phoneCtrl.text = draft['phone'] ?? '';
  }

  /// Model 1: Buka Masuk / Daftar Cepat (10 detik) saat Tamu menekan Lanjut Checkout,
  /// sambil tetap menyediakan tombol cadangan "Pesan Cepat via WhatsApp Toko".
  Future<void> _handleProceedToCheckout(ShopViewModel vm) async {
    NfMotion.tap();
    if (_activeMember != null || widget.onRequireMemberAuth == null) {
      setState(() => _step = 1);
      return;
    }
    final estTotal = vm.selectedCartEstimatedTotal;
    final estPts = vm.settings.estimateEarnedPoints(estTotal);
    final worthRp = vm.settings.worthRpForPoints(estPts);
    final banner = estPts > 0
        ? 'Daftar / Masuk gratis 10 detik untuk lanjut checkout, lacak pesanan live, & langsung dapat +$estPts Poin${worthRp > 0 ? ' (senilai ${formatRupiah(worthRp)})' : ''}!'
        : 'Daftar / Masuk gratis 10 detik agar pesanan Anda terlacak real-time, alamat tersimpan otomatis, & dapat poin tiap belanja!';

    final mem = await widget.onRequireMemberAuth!(
      initialMode: AuthMode.register,
      contextTitle: 'Daftar / Masuk untuk Lanjut',
      contextBanner: banner,
      fallbackWaLabel: 'Atau Pesan Cepat via WhatsApp Toko',
      onFallbackWa: () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        }
        _openCartDirectlyOnWa(vm);
      },
    );
    if (!mounted || mem == null) return;
    setState(() {
      _activeMember = mem;
      _nameCtrl.text = mem.name;
      _phoneCtrl.text = mem.phone;
      _step = 1;
    });
  }

  Future<void> _openCartDirectlyOnWa(ShopViewModel vm) async {
    final items = vm.selectedCartItems;
    if (items.isEmpty) return;
    final lines = items
        .map((e) => '• ${e.displayQty} ${e.name} (${formatRupiah(e.subtotal)})')
        .join('\n');
    final msg =
        'Halo NutriFresh, saya ingin memesan buah segar:\n$lines\n\nEstimasi: ${formatRupiah(vm.selectedCartEstimatedTotal)}\nMohon dibantu proses ya.';
    await nfOpenExternalUrl(
      context,
      'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _voucherCtrl.dispose();
    super.dispose();
  }

  void _goBackStep() {
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() => _step = 0);
  }

  void _editCartItem(CartItem item) {
    final prod = widget.shopVm.findProduct(item.productId);
    if (prod == null || prod.stock <= 0) {
      NfToast.show(
        context,
        'Stok "${item.name}" sedang habis di cabang ini. Hapus item atau pindah cabang.',
        isError: true,
      );
      return;
    }
    ProductDetailPage.showQuickSheet(
      context,
      product: prod,
      mood: NfCategoryMood.fromKey(prod.moodKey),
      existingItem: item,
      onSaveToCart: (updated) => widget.shopVm.upsertCartItem(updated),
      onRemoveFromCart: () => _deleteWithUndo(item),
    );
  }

  void _deleteWithUndo(CartItem item, {bool animateCollapse = true}) {
    NfMotion.light();
    if (!animateCollapse || NfMotion.reducedMotion) {
      widget.shopVm.removeCartItem(item.productId);
      _undoTimer?.cancel();
      setState(() => _lastDeleted = item);
      _undoTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _lastDeleted = null);
      });
      return;
    }
    if (_collapsingIds.contains(item.productId)) return;
    setState(() => _collapsingIds.add(item.productId));
    Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      _collapsingIds.remove(item.productId);
      widget.shopVm.removeCartItem(item.productId);
      _undoTimer?.cancel();
      setState(() => _lastDeleted = item);
      _undoTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _lastDeleted = null);
      });
    });
  }

  Future<void> _restoreDeleted() async {
    final item = _lastDeleted;
    if (item == null) return;
    _undoTimer?.cancel();
    NfMotion.tap();
    setState(() => _lastDeleted = null);
    await widget.shopVm.upsertCartItem(item);
  }

  Future<void> _applyManualVoucher() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _checkingVoucher = true;
      _voucherFeedback = null;
    });
    final err = await widget.shopVm.applyManualVoucherCode(
      _voucherCtrl.text,
      phone: _phoneCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _checkingVoucher = false;
      if (err == null) {
        final code = _voucherCtrl.text.trim().toUpperCase();
        _voucherOk = true;
        _voucherFeedback = 'Voucher "$code" berhasil dipakai!';
        _voucherCtrl.clear();
        NfMotion.success();
        NfToast.show(
          context,
          'Voucher $code diterapkan!',
          isSuccess: true,
        );
      } else {
        _voucherOk = false;
        _voucherFeedback = err;
        NfMotion.light();
      }
    });
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Kosongkan Keranjang?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Semua buah di keranjang saat ini akan dihapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NfColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Kosongkan'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.shopVm.clearCart();
      if (mounted) setState(() => _step = 0);
    }
  }

  Future<void> _openAddressBook() async {
    await AddressBookSheet.show(
      context,
      shopVm: widget.shopVm,
      memberPhone: _phoneCtrl.text.trim().isNotEmpty
          ? _phoneCtrl.text.trim()
          : (widget.member?.phone ?? ''),
      onRequestRelogin: widget.onRequestRelogin,
    );
  }

  int _grandEstimatedTotal(ShopViewModel vm) {
    final base = vm.selectedCartEstimatedTotal;
    if (_deliveryMode != 'Kirim ke Rumah') return base;
    final quote = vm.activeShippingQuote;
    if (quote == null || quote.isOjol || quote.isOutOfRange) return base;
    return base + quote.fee;
  }

  Future<void> _openWaFallbackDirect() async {
    final vm = widget.shopVm;
    final addrText = _deliveryMode == 'Kirim ke Rumah'
        ? (vm.selectedAddress?.fullFormatted ?? '-')
        : 'Ambil di Toko';
    final chosen = vm.selectedCartItems.isNotEmpty ? vm.selectedCartItems : vm.cart;
    final itemsText = chosen
        .map((e) => '• ${e.displayQty} ${e.name} (${formatRupiah(e.subtotal)})')
        .join('\n');
    final msg = 'Halo NutriFresh (${vm.activeBranch.shortName}), saya ingin memesan:\n$itemsText\n\n'
        'Pemesan: ${_nameCtrl.text.trim()} (${_phoneCtrl.text.trim()})\n'
        'Estimasi: ${formatRupiah(_grandEstimatedTotal(vm))}\n'
        'Pengiriman: $_deliveryMode ($addrText)\n'
        'Rencana Bayar: $_paymentMethod';
    await nfOpenExternalUrl(
      context,
      'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  Future<void> _submitOrder({bool openWaAfter = false}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _errorMsg = null;
      _showWaFallback = false;
    });

    if (_activeMember == null) {
      widget.shopVm.saveGuestDraft(_nameCtrl.text, _phoneCtrl.text);
    }

    var selAddr = widget.shopVm.selectedAddress;
    if (_deliveryMode == 'Kirim ke Rumah' && (selAddr == null || !selAddr.hasPin)) {
      await _openAddressBook();
      if (!mounted) return;
      selAddr = widget.shopVm.selectedAddress;
      if (selAddr == null) {
        setState(
          () => _errorMsg =
              'Pilih atau tambahkan alamat pengiriman terlebih dahulu.',
        );
        return;
      }
      if (!selAddr.hasPin) {
        setState(
          () => _errorMsg =
              'Tentukan titik pin di peta pada alamat "${selAddr!.label}" agar kurir & estimasi ongkir akurat.',
        );
        return;
      }
    }

    final addrText = _deliveryMode == 'Kirim ke Rumah'
        ? (widget.shopVm.selectedAddress?.fullFormatted ?? '')
        : 'Ambil di Toko';

    final cartSnapshot = List<CartItem>.from(widget.shopVm.selectedCartItems);
    final totalSnapshot = _grandEstimatedTotal(widget.shopVm);

    try {
      final res = await widget.shopVm.submitCheckout(
        customerName: _nameCtrl.text,
        customerPhone: _phoneCtrl.text,
        deliveryMode: _deliveryMode,
        address: addrText,
        paymentMethod: _paymentMethod,
      );
      if (!mounted) return;
      final code = res['code'] ?? '';
      final tok = res['token'] ?? '';
      NfMotion.success();
      setState(() {
        _createdOrderCode = code;
        _createdReceiptToken = tok;
      });
      if (!kIsWeb) {
        unawaited(() async {
          final ok = await NfPermissionHelper.isNotificationGranted();
          if (mounted) setState(() => _notifGrantedOnSuccess = ok);
        }());
      }
      if (openWaAfter && code.isNotEmpty) {
        final itemsText = cartSnapshot
            .map((e) => '• ${e.displayQty} ${e.name} (${formatRupiah(e.subtotal)})')
            .join('\n');
        final resiLink = tok.isNotEmpty
            ? '\nResi: https://nutrifresh.my.id/?resi=$code&k=$tok'
            : '';
        final msg = 'Halo NutriFresh, saya memesan (#$code):\n$itemsText\n\n'
            'Estimasi: ${formatRupiah(totalSnapshot)}\n'
            'Pengiriman: $_deliveryMode ($addrText)\n'
            'Bayar: $_paymentMethod$resiLink';
        await nfOpenExternalUrl(
          context,
          'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
          fallbackError: 'Pesanan masuk! Namun WhatsApp gagal dibuka.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      NfMotion.light();
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _errorMsg = msg;
        _showWaFallback = true;
      });
      NfToast.show(context, msg, isError: true);
    }
  }

  Future<void> _openWhatsAppConfirmation() async {
    final code = _createdOrderCode ?? '';
    final tok = _createdReceiptToken ?? '';
    final resiLink = tok.isNotEmpty
        ? '\nResi: https://nutrifresh.my.id/?resi=$code&k=$tok'
        : '';
    final text = Uri.encodeComponent(
      'Halo NutriFresh, saya baru mengirim pesanan kode #$code '
      '($_paymentMethod, $_deliveryMode). Mohon info setelah buah ditimbang ya.$resiLink',
    );
    await nfOpenExternalUrl(
      context,
      'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=$text',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : const Color(0xFFF6F8F5);
    const solidAccent = NfColors.forest;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    return PopScope(
      canPop: _step == 0 || _createdOrderCode != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step == 1 && _createdOrderCode == null) {
          _goBackStep();
        }
      },
      child: Padding(
        padding: EdgeInsets.only(top: 18, bottom: bottomInset),
        child: Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 30,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.90,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            builder: (context, scrollCtrl) {
              return ListenableBuilder(
                listenable: widget.shopVm,
                builder: (context, _) {
                  if (_createdOrderCode != null) {
                    return _buildSuccessView(
                      scrollCtrl,
                      isDark,
                      solidAccent,
                      accent,
                    );
                  }
                  final vm = widget.shopVm;
                  final cart = vm.cart;
                  final showUndo = _lastDeleted != null;

                  return Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      // Header bersih: tanpa pil ganda 1 & 2, cukup tombol <- & progress bar tipis!
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
                        child: Row(
                          children: [
                            if (_step == 1 && cart.isNotEmpty)
                              IconButton(
                                tooltip: 'Kembali ke keranjang',
                                onPressed: _goBackStep,
                                icon: const Icon(Icons.arrow_back_rounded),
                              )
                            else
                              const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _step == 0
                                        ? 'Keranjang Belanja'
                                        : 'Pengiriman & Bayar',
                                    style: Theme.of(context).textTheme.titleLarge,
                                  ),
                                  NfRollingText(
                                    text: _step == 0
                                        ? (cart.isEmpty
                                            ? 'Belum ada buah dipilih'
                                            : '${vm.selectedCartItemCount}/${cart.length} dipilih • Ketuk buah untuk ubah')
                                        : 'Langkah 2 dari 2 • Cek alamat & cara bayar',
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (cart.isNotEmpty && _step == 0)
                              TextButton(
                                onPressed: _confirmClearAll,
                                child: const Text(
                                  'Kosongkan',
                                  style: TextStyle(
                                    color: NfColors.danger,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ),
                      if (cart.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: AnimatedContainer(
                                  duration: NfMotion.d(NfMotion.medium),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    color: solidAccent,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: AnimatedContainer(
                                  duration: NfMotion.d(NfMotion.medium),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    color: _step == 1
                                        ? solidAccent
                                        : (isDark
                                            ? Colors.white.withValues(alpha: 0.14)
                                            : NfColors.hairlineLight),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Divider(height: 1),
                      Expanded(
                        child: cart.isEmpty && !showUndo
                            ? _buildEmptyState(scrollCtrl, isDark, solidAccent)
                            : AnimatedSwitcher(
                                duration:
                                    NfMotion.d(const Duration(milliseconds: 280)),
                                switchInCurve: NfMotion.glide,
                                switchOutCurve: NfMotion.exit,
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                  opacity: anim,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: Offset(_step == 1 ? 0.05 : -0.05, 0),
                                      end: Offset.zero,
                                    ).animate(anim),
                                    child: child,
                                  ),
                                ),
                                child: _step == 0
                                    ? KeyedSubtree(
                                        key: const ValueKey('cart_step_0'),
                                        child: _buildStep1List(
                                          scrollCtrl,
                                          vm,
                                          isDark,
                                          cardBg,
                                          solidAccent,
                                          accent,
                                        ),
                                      )
                                    : KeyedSubtree(
                                        key: const ValueKey('cart_step_1'),
                                        child: _buildStep2Checkout(
                                          scrollCtrl,
                                          vm,
                                          isDark,
                                          cardBg,
                                          solidAccent,
                                          accent,
                                        ),
                                      ),
                              ),
                      ),
                      // Bar Undo LANGSUNG di dalam keranjang — terangkat aman di atas gesture bar HP!
                      AnimatedSize(
                        duration: NfMotion.d(NfMotion.medium),
                        curve: NfMotion.glide,
                        child: !showUndo
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  cart.isEmpty
                                      ? MediaQuery.paddingOf(context).bottom + 34
                                      : 12,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    9,
                                    10,
                                    9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF141C18),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.14),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.24),
                                        blurRadius: 18,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.restore_from_trash_rounded,
                                        color: Color(0xFF4ADE80),
                                        size: 18,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          '"${_lastDeleted!.name}" dihapus',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.4,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(99),
                                        onTap: _restoreDeleted,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF4ADE80)
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                            border: Border.all(
                                              color: const Color(0xFF4ADE80)
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: const Text(
                                            'Urungkan',
                                            style: TextStyle(
                                              color: Color(0xFF86EFAC),
                                              fontWeight: FontWeight.w900,
                                              fontSize: 12.0,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      if (_step == 1 && _errorMsg != null && cart.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: NfColors.danger.withValues(
                                alpha: isDark ? 0.24 : 0.10,
                              ),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: NfColors.danger.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  size: 17,
                                  color: NfColors.danger,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMsg!,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFFFCA5A5)
                                          : NfColors.danger,
                                      fontSize: 11.6,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (_showWaFallback) ...[
                                  const SizedBox(width: 6),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: _openWaFallbackDirect,
                                    child: Text(
                                      'Kirim WA',
                                      style: TextStyle(
                                        color: isDark
                                            ? NfColors.mint
                                            : NfColors.forest,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (cart.isNotEmpty)
                        _buildStickyFooter(vm, isDark, solidAccent, accent),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    ScrollController scrollCtrl,
    bool isDark,
    Color solidAccent,
  ) {
    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(28, 72, 28, 40),
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: solidAccent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.shopping_bag_outlined,
                size: 36,
                color: isDark ? NfColors.mint : solidAccent,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Keranjang masih kosong',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Yuk pilih buah segar atau jus favorit Anda.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: solidAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Mulai Belanja'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep1List(
    ScrollController scrollCtrl,
    ShopViewModel vm,
    bool isDark,
    Color cardBg,
    Color solidAccent,
    Color accent,
  ) {
    final freeMin = vm.effectiveFreeShippingMinOrder;
    final rem = freeMin > 0 ? freeMin - vm.selectedCartSubtotal : 0;
    final pct = freeMin > 0
        ? (vm.selectedCartSubtotal / freeMin).clamp(0.0, 1.0)
        : 0.0;

    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        // Info ongkir ringkas
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: solidAccent.withValues(alpha: isDark ? 0.24 : 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: solidAccent.withValues(alpha: isDark ? 0.35 : 0.16),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.local_shipping_outlined, size: 19, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      freeMin <= 0
                          ? (vm.activeBranch.deliveryChannel == 'ojol'
                              ? 'Pengantaran Maxim / Ojol — ongkir dibayar ke driver'
                              : 'Ongkir kurir toko dihitung otomatis di langkah berikutnya')
                          : (rem <= 0
                              ? 'Gratis Ongkir toko sudah aktif!'
                              : 'Tambah ${formatRupiah(rem)} lagi untuk Gratis Ongkir'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    if (freeMin > 0) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          height: 5,
                          color: Colors.black.withValues(alpha: 0.10),
                          alignment: Alignment.centerLeft,
                          child: AnimatedFractionallySizedBox(
                            duration: NfMotion.d(NfMotion.medium),
                            curve: NfMotion.glide,
                            widthFactor: pct,
                            child: Container(color: solidAccent),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (widget.member == null && vm.settings.pointsEnabled)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: NfColors.amber.withValues(alpha: isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Row(
              children: [
                Icon(Icons.stars_rounded, size: 18, color: NfColors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Masuk member untuk kumpulkan poin & pakai voucher potongan!',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        for (final item in vm.cart)
          Builder(
            builder: (_) {
              final isCollapsing = _collapsingIds.contains(item.productId);
              final isChecked = vm.isCartItemSelected(item.productId);
              return AnimatedSize(
                duration: NfMotion.d(const Duration(milliseconds: 240)),
                curve: NfMotion.glide,
                alignment: Alignment.topCenter,
                child: isCollapsing
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: 0.25,
                          child: Container(
                            height: 62,
                            decoration: BoxDecoration(
                              color: NfColors.danger.withValues(
                                alpha: isDark ? 0.24 : 0.14,
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: NfColors.danger,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Menghapus ${item.name}...',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: NfColors.danger,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Dismissible(
                          key: ValueKey('cart_${item.productId}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            decoration: BoxDecoration(
                              color: NfColors.danger,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.white,
                            ),
                          ),
                          onDismissed: (_) =>
                              _deleteWithUndo(item, animateCollapse: false),
                          child: AnimatedOpacity(
                            duration: NfMotion.d(NfMotion.fast),
                            opacity: isChecked ? 1.0 : 0.56,
                            child: Material(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(20),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => _editCartItem(item),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isChecked
                                          ? (isDark
                                              ? NfColors.hairlineDark
                                              : NfColors.hairlineLight)
                                          : (isDark
                                              ? NfColors.hairlineDark
                                                  .withValues(alpha: 0.5)
                                              : NfColors.hairlineLight
                                                  .withValues(alpha: 0.6)),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      NfSpringCheckbox(
                                        value: isChecked,
                                        activeColor: NfColors.emerald,
                                        onChanged: () => vm
                                            .toggleCartItemSelected(item.productId),
                                      ),
                                      const SizedBox(width: 4),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: SizedBox(
                                          width: 60,
                                          height: 60,
                                          child: NfFruitImage(
                                            url: item.imgUrl,
                                            fit: BoxFit.cover,
                                            accentColor: solidAccent,
                                            loaderSize: 20,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13.6,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            NfRollingPrice(
                                              amount: item.subtotal,
                                              style: TextStyle(
                                                fontSize: 13.2,
                                                fontWeight: FontWeight.w800,
                                                color: accent,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 2,
                                              children: [
                                                NfRollingText(
                                                  text: item.displayQty,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: isDark
                                                        ? NfColors.mutedDark
                                                        : NfColors.mutedLight,
                                                  ),
                                                ),
                                                if (item.unit.toLowerCase() ==
                                                    'gram')
                                                  Text(
                                                    '• ${item.weightPref}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: isDark
                                                          ? NfColors.mutedDark
                                                          : NfColors.mutedLight,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (item.itemNote.isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 2,
                                                ),
                                                child: Text(
                                                  'Catatan: ${item.itemNote}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 10.8,
                                                    fontStyle: FontStyle.italic,
                                                    color: isDark
                                                        ? NfColors.mutedDark
                                                        : NfColors.mutedLight,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        children: [
                                          Container(
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? NfColors.surfaceDark
                                                  : Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                              border: Border.all(
                                                color: isDark
                                                    ? NfColors.hairlineDark
                                                    : NfColors.hairlineLight,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                _MiniStepBtn(
                                                  icon: Icons.remove_rounded,
                                                  onTap: () {
                                                    final uLow =
                                                        item.unit.toLowerCase();
                                                    final isWv =
                                                        uLow == 'gram' ||
                                                            uLow == 'ml';
                                                    if ((isWv &&
                                                            item.qty <= 250) ||
                                                        (!isWv &&
                                                            item.qty <= 1)) {
                                                      _deleteWithUndo(item);
                                                    } else {
                                                      vm.stepCartItem(
                                                        item.productId,
                                                        -1,
                                                      );
                                                    }
                                                  },
                                                ),
                                                _MiniStepBtn(
                                                  icon: Icons.add_rounded,
                                                  onTap: () => vm.stepCartItem(
                                                    item.productId,
                                                    1,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          InkWell(
                                            onTap: () => _deleteWithUndo(item),
                                            child: const Text(
                                              'Hapus',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: NfColors.danger,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              );
            },
          ),
        Center(
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
            label: const Text('Tambah Buah Lainnya'),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Checkout(
    ScrollController scrollCtrl,
    ShopViewModel vm,
    bool isDark,
    Color cardBg,
    Color solidAccent,
    Color accent,
  ) {
    final selAddr = vm.selectedAddress;
    final quote = _deliveryMode == 'Kirim ke Rumah' ? vm.activeShippingQuote : null;
    final tileBg = isDark ? NfColors.elevatedDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;

    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
      children: [
        // 1. Cara Ambil / Kirim
        _CheckoutSectionCard(
          icon: Icons.local_shipping_outlined,
          title: 'Cara Ambil / Kirim',
          isDark: isDark,
          accent: solidAccent,
          child: Row(
            children: [
              Expanded(
                child: _ChoiceTile(
                  icon: Icons.home_outlined,
                  title: 'Kirim ke Rumah',
                  subtitle: vm.activeBranch.deliveryChannel == 'ojol'
                      ? 'Ojol / Maxim'
                      : 'Kurir toko',
                  selected: _deliveryMode == 'Kirim ke Rumah',
                  accent: solidAccent,
                  isDark: isDark,
                  onTap: () => setState(() => _deliveryMode = 'Kirim ke Rumah'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ChoiceTile(
                  icon: Icons.storefront_outlined,
                  title: 'Ambil di Toko',
                  subtitle: 'Gratis ongkir',
                  selected: _deliveryMode == 'Ambil di Toko',
                  accent: solidAccent,
                  isDark: isDark,
                  onTap: () => setState(() => _deliveryMode = 'Ambil di Toko'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Penerima & Alamat Antar
        _CheckoutSectionCard(
          icon: Icons.location_on_outlined,
          title: _deliveryMode == 'Kirim ke Rumah'
              ? 'Penerima & Alamat Antar'
              : 'Data Pengambil di Toko',
          isDark: isDark,
          accent: solidAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_deliveryMode == 'Kirim ke Rumah') ...[
                Material(
                  color: selAddr == null
                      ? NfColors.amber.withValues(alpha: isDark ? 0.16 : 0.08)
                      : cardBg,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _openAddressBook,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selAddr == null ? NfColors.amber : hairline,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 6,
                                  children: [
                                    Text(
                                      selAddr?.label ?? 'Pilih Alamat Antar',
                                      style: const TextStyle(
                                        fontSize: 13.2,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (selAddr != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selAddr.hasPin
                                              ? NfColors.leaf
                                                  .withValues(alpha: 0.16)
                                              : NfColors.amber
                                                  .withValues(alpha: 0.18),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          selAddr.hasPin
                                              ? 'Pin ✓'
                                              : 'Belum Pin',
                                          style: TextStyle(
                                            fontSize: 9.8,
                                            fontWeight: FontWeight.w800,
                                            color: selAddr.hasPin
                                                ? (isDark
                                                    ? NfColors.mint
                                                    : NfColors.forest)
                                                : const Color(0xFFB45309),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  selAddr?.address ??
                                      'Ketuk untuk memilih alamat atau geser pin di peta.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.8,
                                    height: 1.32,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                ),
                                if (quote != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    quote.label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: quote.isOutOfRange
                                          ? NfColors.danger
                                          : accent,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            selAddr == null ? 'Pilih' : 'Ubah',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _LabeledInput(
                label: 'Nama Penerima',
                controller: _nameCtrl,
                hint: 'Mis. Ibu Sari',
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              _LabeledInput(
                label: 'Nomor WhatsApp Aktif',
                controller: _phoneCtrl,
                hint: '0812xxxxxxxx',
                isDark: isDark,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Voucher & Kode Promo (Member vouchers + Manual code input!)
        _CheckoutSectionCard(
          icon: Icons.confirmation_number_outlined,
          title: 'Voucher & Kode Promo',
          isDark: isDark,
          accent: solidAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Kode Voucher / Promo (opsional)',
                style: TextStyle(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w700,
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: tileBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: hairline),
                      ),
                      alignment: Alignment.center,
                      child: TextField(
                        controller: _voucherCtrl,
                        textCapitalization: TextCapitalization.characters,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          if (!_checkingVoucher) _applyManualVoucher();
                        },
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          hintText: 'Contoh: FRESH10',
                          hintStyle: TextStyle(fontSize: 12.2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: solidAccent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(74, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _checkingVoucher ? null : _applyManualVoucher,
                    child: Text(_checkingVoucher ? '...' : 'Pakai'),
                  ),
                ],
              ),
              if (_voucherFeedback != null) ...[
                const SizedBox(height: 6),
                Text(
                  _voucherFeedback!,
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                    color: _voucherOk ? accent : NfColors.danger,
                  ),
                ),
              ],
              if (vm.selectedVoucher != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: solidAccent.withValues(alpha: isDark ? 0.24 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded, size: 16, color: accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          vm.selectedVoucher!.isFreeProduct
                              ? 'Dipakai: ${vm.selectedVoucher!.voucherCode} (Gratis Produk)'
                              : 'Dipakai: ${vm.selectedVoucher!.voucherCode} (-${formatRupiah(vm.voucherDiscount)})',
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => vm.selectVoucher(null),
                        child: const Icon(Icons.close_rounded, size: 16),
                      ),
                    ],
                  ),
                ),
              ],
              if (vm.vouchers.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  children: [
                    for (final v in vm.vouchers)
                      Builder(
                        builder: (_) {
                          final ok = v.minSpend <= 0 ||
                              vm.selectedCartSubtotal >= v.minSpend;
                          final sel = vm.selectedVoucher?.voucherCode ==
                              v.voucherCode;
                          return ChoiceChip(
                            label: Text(
                              v.isFreeProduct
                                  ? '${v.title} (Gratis Produk)${ok ? '' : ' • Min ${formatRupiah(v.minSpend)}'}'
                                  : '${v.title} (-${formatRupiah(v.discountRp)})${ok ? '' : ' • Min ${formatRupiah(v.minSpend)}'}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: sel,
                            onSelected: ok
                                ? (s) {
                                    vm.selectVoucher(s ? v : null);
                                    if (s) {
                                      NfMotion.success();
                                      NfToast.show(
                                        context,
                                        'Voucher ${v.voucherCode} dipakai!',
                                        isSuccess: true,
                                      );
                                    }
                                  }
                                : null,
                          );
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4. Rencana Pembayaran
        _CheckoutSectionCard(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Rencana Pembayaran',
          isDark: isDark,
          accent: solidAccent,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _PayChip(
                      icon: Icons.qr_code_2_rounded,
                      label: 'QRIS',
                      selected: _paymentMethod == 'QRIS',
                      accent: solidAccent,
                      isDark: isDark,
                      onTap: () => setState(() => _paymentMethod = 'QRIS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PayChip(
                      icon: Icons.account_balance_rounded,
                      label: 'Transfer',
                      selected: _paymentMethod == 'Transfer Bank',
                      accent: solidAccent,
                      isDark: isDark,
                      onTap: () =>
                          setState(() => _paymentMethod = 'Transfer Bank'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PayChip(
                      icon: Icons.payments_outlined,
                      label: 'COD / Tunai',
                      selected: _paymentMethod == 'Cash / Tunai',
                      accent: solidAccent,
                      isDark: isDark,
                      onTap: () =>
                          setState(() => _paymentMethod = 'Cash / Tunai'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: NfColors.amber.withValues(alpha: isDark ? 0.16 : 0.09),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: NfColors.amber.withValues(alpha: 0.30)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.scale_rounded,
                      size: 16,
                      color: NfColors.amber,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _paymentMethod == 'Cash / Tunai'
                            ? 'Bayar tunai saat buah diterima setelah toko menimbang.'
                            : 'Tidak perlu bayar sekarang! QRIS / rekening muncul di tab Pesanan setelah buah selesai ditimbang.',
                        style: TextStyle(
                          fontSize: 11.4,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF78350F),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 5. Ringkasan Biaya & Pesanan
        _CheckoutSectionCard(
          icon: Icons.receipt_long_outlined,
          title: 'Ringkasan Pesanan & Biaya',
          isDark: isDark,
          accent: solidAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final it in vm.selectedCartItems.take(4))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '• ${it.displayQty} ${it.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.4,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRupiah(it.subtotal),
                        style: const TextStyle(
                          fontSize: 11.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              if (vm.selectedCartItems.length > 4)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '+ ${vm.selectedCartItems.length - 4} item lainnya',
                    style: TextStyle(
                      fontSize: 10.8,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              const Divider(height: 12),
              _PriceRow(
                'Subtotal Buah (${vm.selectedCartItemCount} item)',
                formatRupiah(vm.selectedCartSubtotal),
              ),
              if (vm.voucherDiscount > 0)
                _PriceRow(
                  'Diskon Voucher (${vm.selectedVoucher?.voucherCode ?? ''})',
                  '-${formatRupiah(vm.voucherDiscount)}',
                  color: accent,
                ),
              if (quote != null && !quote.isOjol && !quote.isOutOfRange)
                _PriceRow(
                  'Estimasi Ongkir Toko',
                  quote.fee == 0 ? 'Gratis' : formatRupiah(quote.fee),
                ),
              if (quote != null && quote.isOjol)
                const _PriceRow('Ongkir Ojol / Maxim', 'Bayar ke driver'),
              const Divider(height: 14),
              _PriceRow(
                'Estimasi Total',
                formatRupiah(_grandEstimatedTotal(vm)),
                bold: true,
                color: accent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: vm.isSubmittingOrder
              ? null
              : () => _submitOrder(openWaAfter: true),
          icon: const Icon(Icons.chat_rounded, size: 17),
          label: const Text('Atau Pesan Lewat WhatsApp Toko'),
        ),
      ],
    );
  }

  Widget _buildStickyFooter(
    ShopViewModel vm,
    bool isDark,
    Color solidAccent,
    Color accent,
  ) {
    final estPts = vm.settings.estimateEarnedPoints(vm.selectedCartEstimatedTotal);
    final worthRp = vm.settings.worthRpForPoints(estPts);
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        MediaQuery.paddingOf(context).bottom + 12,
      ),
      decoration: BoxDecoration(
        color: isDark ? NfColors.surfaceDark : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_step == 0 &&
              _activeMember == null &&
              vm.selectedCartItemCount > 0 &&
              widget.onRequireMemberAuth != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: isDark
                    ? NfColors.emerald.withValues(alpha: 0.16)
                    : const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: NfColors.emerald.withValues(alpha: 0.30),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.stars_rounded,
                    size: 16,
                    color: NfColors.emerald,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      estPts > 0
                          ? 'Daftar Member gratis saat lanjut & dapat +$estPts Poin${worthRp > 0 ? ' (${formatRupiah(worthRp)})' : ''}!'
                          : 'Masuk / Daftar Member gratis 10 detik saat lanjut agar pesanan terlacak live.',
                      style: TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Row(
            children: [
              if (_step == 0) ...[
                NfSpringCheckbox(
                  value: vm.allCartSelected,
                  activeColor: NfColors.emerald,
                  onChanged: () => vm.toggleSelectAllCart(!vm.allCartSelected),
                ),
                const Text(
                  'Semua',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 10),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _step == 0 ? 'Subtotal' : 'Estimasi Total',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                  ),
                  NfRollingPrice(
                    amount: _step == 0
                        ? vm.selectedCartEstimatedTotal
                        : _grandEstimatedTotal(vm),
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NfPrimaryButton(
                  label: _step == 0
                      ? 'Lanjut (${vm.selectedCartItemCount}) →'
                      : 'Kirim Pesanan',
                  height: 46,
                  accentColor: solidAccent,
                  isLoading: vm.isSubmittingOrder,
                  onPressed: _step == 0
                      ? (vm.selectedCartItemCount > 0
                          ? () => _handleProceedToCheckout(vm)
                          : null)
                      : () => _submitOrder(openWaAfter: false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessView(
    ScrollController scrollCtrl,
    bool isDark,
    Color solidAccent,
    Color accent,
  ) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 18),
        const Center(
          child: NfStrokeCheckmark(
            size: 82,
            color: NfColors.emerald,
            filledBadge: true,
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 1,
          child: Text(
            'Pesanan Terkirim!',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: 6),
        NfStaggeredEntrance(
          index: 2,
          child: Text(
            'Kode #$_createdOrderCode',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ),
        const SizedBox(height: 10),
        NfStaggeredEntrance(
          index: 3,
          child: Text(
            'Toko sedang menimbang buah Anda. Begitu total final siap, QRIS / rekening transfer akan muncul di tab Pesanan.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (!kIsWeb && !_notifGrantedOnSuccess) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF152920)
                  : const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: NfColors.emerald.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.notifications_active_rounded,
                  color: NfColors.emerald,
                  size: 22,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Mau langsung dikabari begitu buah selesai ditimbang & QRIS siap?',
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: NfColors.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  onPressed: () async {
                    final ok = await NfPermissionHelper.ensureNotification(
                      context,
                      contextual: true,
                      recordDismiss: true,
                      title: 'Kabari Saat Buah Ditimbang?',
                      subtitle:
                          'Aktifkan notifikasi agar Anda langsung dapat info total final, QRIS siap bayar, dan kurir OTW untuk pesanan #$_createdOrderCode.',
                    );
                    if (mounted && ok) {
                      setState(() => _notifGrantedOnSuccess = true);
                    }
                  },
                  child: const Text(
                    'Aktifkan',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        NfStaggeredEntrance(
          index: 4,
          child: NfPrimaryButton(
            label: 'Pantau di Tab Pesanan',
            accentColor: solidAccent,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onOpenOrdersTab?.call();
            },
          ),
        ),
        const SizedBox(height: 10),
        NfStaggeredEntrance(
          index: 5,
          child: OutlinedButton.icon(
            onPressed: _openWhatsAppConfirmation,
            icon: const Icon(Icons.chat_outlined, size: 18),
            label: const Text('Tanya Toko via WhatsApp'),
          ),
        ),
      ],
    );
  }
}

class _CheckoutSectionCard extends StatelessWidget {
  const _CheckoutSectionCard({
    required this.icon,
    required this.title,
    required this.isDark,
    required this.accent,
    required this.child,
  });

  final IconData icon;
  final String title;
  final bool isDark;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? NfColors.elevatedDark.withValues(alpha: 0.65) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.25 : 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: isDark ? NfColors.mint : accent,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeText = isDark ? NfColors.mint : accent;
    return NfPressScale(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: AnimatedContainer(
        duration: NfMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.28 : 0.08)
              : (isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            width: selected ? 1.8 : 1,
            color: selected
                ? (isDark ? NfColors.mint : accent)
                : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: selected ? activeText : null),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: selected ? activeText : null,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.2,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PayChip extends StatelessWidget {
  const _PayChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeText = isDark ? NfColors.mint : accent;
    return NfPressScale(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: AnimatedContainer(
        duration: NfMotion.fast,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.28 : 0.09)
              : (isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5)),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            width: selected ? 1.8 : 1,
            color: selected
                ? (isDark ? NfColors.mint : accent)
                : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: selected ? activeText : null),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.8,
                fontWeight: FontWeight.w800,
                color: selected ? activeText : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledInput extends StatelessWidget {
  const _LabeledInput({
    required this.label,
    required this.controller,
    required this.hint,
    required this.isDark,
    this.keyboardType,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final bool isDark;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.2,
            fontWeight: FontWeight.w700,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          alignment: Alignment.center,
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              border: InputBorder.none,
              isDense: true,
              hintText: hint,
            ),
          ),
        ),
      ],
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(
    this.label,
    this.value, {
    this.color,
    this.bold = false,
  });
  final String label;
  final String value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: bold ? 13 : 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 14 : 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStepBtn extends StatelessWidget {
  const _MiniStepBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Icon(icon, size: 16),
      ),
    );
  }
}
