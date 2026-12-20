import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'product_detail_page.dart';

/// Bottom sheet **Keranjang & Checkout 2 Langkah** selaras penuh dengan `web/index.html`:
/// - **Langkah 1 (Isi Keranjang):** Bar gratis ongkir / Maxim-Ojol, `Hapus Semua`, foto buah, `weightPref` chip,
///   tap baris untuk edit, swipe-to-delete + Undo, & sticky footer **Lanjut Pengiriman →**.
/// - **Langkah 2 (Pengiriman & Bayar):** Mode `Kirim ke Rumah | Ambil di Toko`, simpan draft nama/WA tamu,
///   buku alamat ber-pin + estimasi ongkir otomatis & peringatan luar jangkauan, voucher ber-validasi `minSpend`,
///   rincian Subtotal/Voucher/Ongkir, tombol utama **Buat Pesanan (Tunggu Timbang)** + sekunder **Pesan via WhatsApp**.
class CartCheckoutSheet extends StatefulWidget {
  const CartCheckoutSheet({
    super.key,
    required this.shopVm,
    this.member,
    this.onOpenOrdersTab,
    this.onRequestRelogin,
  });

  final ShopViewModel shopVm;
  final MemberAccount? member;
  final VoidCallback? onOpenOrdersTab;
  final VoidCallback? onRequestRelogin;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    MemberAccount? member,
    VoidCallback? onOpenOrdersTab,
    VoidCallback? onRequestRelogin,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      builder: (_) => CartCheckoutSheet(
        shopVm: shopVm,
        member: member,
        onOpenOrdersTab: onOpenOrdersTab,
        onRequestRelogin: onRequestRelogin,
      ),
    );
  }

  @override
  State<CartCheckoutSheet> createState() => _CartCheckoutSheetState();
}

class _CartCheckoutSheetState extends State<CartCheckoutSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  int _step = 0; // 0 = Isi Keranjang, 1 = Pengiriman & Bayar
  String _deliveryMode = 'Kirim ke Rumah';
  String _paymentMethod = 'QRIS';
  String? _createdOrderCode;
  String? _createdReceiptToken;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _initIdentity();
  }

  Future<void> _initIdentity() async {
    if (widget.member != null) {
      _nameCtrl.text = widget.member!.name;
      _phoneCtrl.text = widget.member!.phone;
      return;
    }
    final draft = await widget.shopVm.readGuestDraft();
    if (!mounted) return;
    _nameCtrl.text = draft['name'] ?? '';
    _phoneCtrl.text = draft['phone'] ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _editCartItem(CartItem item) {
    final prod = widget.shopVm.findProduct(item.productId) ??
        CatalogProduct(
          id: item.productId,
          name: item.name,
          category: item.category,
          unit: item.unit,
          price: item.price,
          stock: 99999,
          imgUrl: item.imgUrl,
          bundleQty: item.bundleQty,
          bundlePrice: item.bundlePrice,
        );
    ProductDetailPage.showQuickSheet(
      context,
      product: prod,
      mood: NfCategoryMood.fromKey(prod.moodKey),
      existingItem: item,
      onSaveToCart: (updated) => widget.shopVm.upsertCartItem(updated),
      onRemoveFromCart: () => _deleteWithUndo(item),
    );
  }

  void _deleteWithUndo(CartItem item) {
    NfMotion.light();
    widget.shopVm.removeCartItem(item.productId);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${item.name} dihapus dari keranjang.'),
          action: SnackBarAction(
            label: 'Urungkan',
            textColor: NfColors.mint,
            onPressed: () => widget.shopVm.upsertCartItem(item),
          ),
        ),
      );
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Semua?'),
        content: const Text('Kosongkan seluruh isi keranjang belanja saat ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NfColors.danger),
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

  Future<void> _submitOrder({bool openWaAfter = false}) async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMsg = null);

    if (widget.member == null) {
      widget.shopVm.saveGuestDraft(_nameCtrl.text, _phoneCtrl.text);
    }

    final selAddr = widget.shopVm.selectedAddress;
    if (_deliveryMode == 'Kirim ke Rumah' && selAddr == null) {
      await _openAddressBook();
      if (!mounted) return;
      if (widget.shopVm.selectedAddress == null) {
        setState(
          () => _errorMsg =
              'Pilih atau tambahkan alamat pengiriman terlebih dahulu.',
        );
        return;
      }
    }

    final addrText = _deliveryMode == 'Kirim ke Rumah'
        ? (widget.shopVm.selectedAddress?.fullFormatted ?? '')
        : 'Ambil di Toko';

    final cartSnapshot = List<CartItem>.from(widget.shopVm.cart);
    final totalSnapshot = widget.shopVm.cartEstimatedTotal;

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
        await launchUrl(
          Uri.parse(
            'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
          ),
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (e) {
      if (!mounted) return;
      NfMotion.light();
      setState(() {
        _errorMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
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
    await launchUrl(
      Uri.parse('https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=$text'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final solidAccent = widget.shopVm.activeMood.accent;
    final accent = isDark ? NfColors.mint : solidAccent;

    return Padding(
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
                  return _buildSuccessView(scrollCtrl, isDark, solidAccent, accent);
                }
                final vm = widget.shopVm;
                final cart = vm.cart;

                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
                      child: Row(
                        children: [
                          if (_step == 1 && cart.isNotEmpty)
                            IconButton(
                              onPressed: () => setState(() => _step = 0),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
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
                                if (cart.isNotEmpty)
                                  Text(
                                    '${cart.length} item • Ketuk buah untuk ubah berat/catatan',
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
                                'Hapus Semua',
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
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                        child: NfSlidingSegment(
                          options: const ['0', '1'],
                          labels: const ['1. Isi Keranjang', '2. Pengiriman & Bayar'],
                          selected: '$_step',
                          height: 36,
                          fontSize: 11.5,
                          accentColor: solidAccent,
                          onSelect: (v) => setState(() => _step = int.parse(v)),
                        ),
                      ),
                    const Divider(height: 1),
                    Expanded(
                      child: cart.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.shopping_bag_outlined,
                                    size: 54,
                                    color: (isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight)
                                        .withValues(alpha: 0.6),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Keranjang masih kosong',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: solidAccent,
                                    ),
                                    onPressed: () => Navigator.of(context).pop(),
                                    child: const Text('Mulai Belanja'),
                                  ),
                                ],
                              ),
                            )
                          : AnimatedSwitcher(
                              duration: NfMotion.d(const Duration(milliseconds: 280)),
                              switchInCurve: NfMotion.glide,
                              switchOutCurve: NfMotion.exit,
                              transitionBuilder: (child, anim) => FadeTransition(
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
                                  ? _buildStep1List(scrollCtrl, vm, isDark, cardBg, solidAccent, accent)
                                  : _buildStep2Checkout(scrollCtrl, vm, isDark, cardBg, solidAccent, accent),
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
    final rem = freeMin > 0 ? freeMin - vm.cartSubtotal : 0;
    final pct = freeMin > 0 ? (vm.cartSubtotal / freeMin).clamp(0.0, 1.0) : 0.0;

    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        // Bar progres gratis ongkir / info Ojol
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: solidAccent.withValues(alpha: isDark ? 0.22 : 0.09),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                freeMin <= 0
                    ? (vm.activeBranch.deliveryChannel == 'ojol'
                        ? 'Ongkir Maxim / Ojol dibayar langsung ke driver.'
                        : 'Gratis ongkir / tarif kurir toko dihitung di langkah berikutnya.')
                    : (rem <= 0
                        ? 'Selamat! Gratis ongkir toko sudah aktif.'
                        : 'Tambah ${formatRupiah(rem)} lagi untuk Gratis Ongkir!'),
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
          Padding(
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
                child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              ),
              onDismissed: (_) => _deleteWithUndo(item),
              child: Material(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _editCartItem(item),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(13),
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
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                '${item.displayQty} • ${formatRupiah(item.subtotal)}',
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                              if (item.unit.toLowerCase() == 'gram')
                                Text(
                                  item.weightPref,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                ),
                              if (item.itemNote.isNotEmpty)
                                Text(
                                  'Catatan: ${item.itemNote}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.8,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Column(
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniStepBtn(
                                  icon: Icons.remove_rounded,
                                  onTap: () => vm.stepCartItem(item.productId, -1),
                                ),
                                const SizedBox(width: 5),
                                _MiniStepBtn(
                                  icon: Icons.add_rounded,
                                  onTap: () => vm.stepCartItem(item.productId, 1),
                                ),
                              ],
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 24),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => _deleteWithUndo(item),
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
        Center(
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.add_rounded, size: 17),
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

    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        NfSlidingSegment(
          options: const ['Kirim ke Rumah', 'Ambil di Toko'],
          selected: _deliveryMode,
          accentColor: solidAccent,
          onSelect: (v) => setState(() => _deliveryMode = v),
        ),
        const SizedBox(height: 14),
        NfUnderlineField(
          controller: _nameCtrl,
          label: 'Nama Pemesan',
          icon: Icons.person_outline_rounded,
        ),
        const SizedBox(height: 10),
        NfUnderlineField(
          controller: _phoneCtrl,
          label: 'Nomor WhatsApp',
          icon: Icons.phone_outlined,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        if (_deliveryMode == 'Kirim ke Rumah') ...[
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _openAddressBook,
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: selAddr == null
                      ? NfColors.amber
                      : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.location_on_rounded,
                    color: selAddr == null ? NfColors.amber : accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selAddr != null
                              ? '${selAddr.label}${selAddr.hasPin ? ' • Pin Aktif' : ' • Perlu Pin'}'
                              : 'Pilih Alamat Pengiriman',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          selAddr?.address ?? 'Ketuk untuk buka peta & pilih alamat.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.8,
                            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                          ),
                        ),
                        if (quote != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            quote.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: quote.isOutOfRange ? NfColors.danger : accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          ),
        ],
        if (vm.vouchers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Voucher Member',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final v in vm.vouchers)
                Builder(
                  builder: (_) {
                    final eligible = v.minSpend <= 0 || vm.cartSubtotal >= v.minSpend;
                    final selected =
                        vm.selectedVoucher?.voucherCode == v.voucherCode;
                    return ChoiceChip(
                      label: Text(
                        '${v.title} (-${formatRupiah(v.discountRp)})${eligible ? '' : ' • Min ${formatRupiah(v.minSpend)}'}',
                        style: const TextStyle(fontSize: 11.2),
                      ),
                      selected: selected,
                      onSelected: eligible
                          ? (sel) => vm.selectVoucher(sel ? v : null)
                          : null,
                    );
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Rencana Metode Bayar',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        NfSlidingSegment(
          options: const ['QRIS', 'Transfer', 'COD'],
          selected: _paymentMethod,
          accentColor: solidAccent,
          onSelect: (v) => setState(() => _paymentMethod = v),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NfColors.amber.withValues(alpha: isDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: NfColors.amber.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.scale_rounded, size: 18, color: NfColors.amber),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  _paymentMethod == 'COD'
                      ? 'Bayar tunai saat buah diterima setelah total final ditimbang toko.'
                      : 'Pembayaran dilakukan setelah buah ditimbang. QRIS / rekening transfer muncul di tab Pesanan begitu total final siap.',
                  style: TextStyle(
                    fontSize: 11.8,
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
        const SizedBox(height: 14),
        // Ringkasan harga transparan
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              _PriceRow('Subtotal Buah', formatRupiah(vm.cartSubtotal)),
              if (vm.voucherDiscount > 0)
                _PriceRow(
                  'Voucher ${vm.selectedVoucher?.voucherCode ?? ''}',
                  '-${formatRupiah(vm.voucherDiscount)}',
                  color: accent,
                ),
              if (quote != null && !quote.isOjol && !quote.isOutOfRange)
                _PriceRow(
                  'Estimasi Ongkir Toko',
                  quote.fee == 0 ? 'Gratis' : formatRupiah(quote.fee),
                ),
            ],
          ),
        ),
        if (_errorMsg != null) ...[
          const SizedBox(height: 10),
          Text(
            _errorMsg!,
            style: const TextStyle(
              color: NfColors.danger,
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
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
      child: Row(
        children: [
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
              Text(
                formatRupiah(vm.cartEstimatedTotal),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: NfPrimaryButton(
              label: _step == 0
                  ? 'Lanjut Pengiriman →'
                  : 'Kirim (Tunggu Timbang)',
              height: 46,
              accentColor: solidAccent,
              isLoading: vm.isSubmittingOrder,
              onPressed: _step == 0
                  ? () {
                      NfMotion.tap();
                      setState(() => _step = 1);
                    }
                  : () => _submitOrder(openWaAfter: false),
            ),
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
        Icon(Icons.check_circle_rounded, size: 68, color: accent),
        const SizedBox(height: 12),
        Text(
          'Pesanan Terkirim!',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Kode #$_createdOrderCode',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: accent,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Toko sedang menimbang buah Anda. Begitu total final siap, QRIS / rekening transfer akan muncul di tab Pesanan.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
        ),
        const SizedBox(height: 22),
        NfPrimaryButton(
          label: 'Pantau di Tab Pesanan',
          accentColor: solidAccent,
          onPressed: () {
            Navigator.of(context).pop();
            widget.onOpenOrdersTab?.call();
          },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _openWhatsAppConfirmation,
          icon: const Icon(Icons.chat_outlined, size: 18),
          label: const Text('Tanya Toko via WhatsApp'),
        ),
      ],
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 15),
      ),
    );
  }
}
