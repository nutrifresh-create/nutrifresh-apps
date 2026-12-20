import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'product_detail_page.dart';

/// Bottom sheet Keranjang & Checkout ber-kontras tajam:
/// - Foto buah, tap baris untuk **edit** berat/catatan, tombol **hapus cepat** + swipe-to-delete (dengan Undo).
/// - Pilihan **Alamat Tersimpan** (dengan pencarian lokasi otomatis, bukan ketik manual berulang).
/// - Tanpa QRIS/Rekening prematur: pembayaran **Tunggu Timbang** — QRIS/Transfer baru muncul di tab **Pesanan** saat tagihan final keluar!
class CartCheckoutSheet extends StatefulWidget {
  const CartCheckoutSheet({
    super.key,
    required this.shopVm,
    this.member,
    this.onOpenOrdersTab,
  });

  final ShopViewModel shopVm;
  final MemberAccount? member;
  final VoidCallback? onOpenOrdersTab;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    MemberAccount? member,
    VoidCallback? onOpenOrdersTab,
  }) {
    NfMotion.light();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      builder: (_) => CartCheckoutSheet(
        shopVm: shopVm,
        member: member,
        onOpenOrdersTab: onOpenOrdersTab,
      ),
    );
  }

  @override
  State<CartCheckoutSheet> createState() => _CartCheckoutSheetState();
}

class _CartCheckoutSheetState extends State<CartCheckoutSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;

  String _deliveryMode = 'Kirim ke Rumah';
  String _paymentMethod = 'QRIS';
  String? _createdOrderCode;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.member?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.member?.phone ?? '');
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

  Future<void> _openAddressBook() async {
    await AddressBookSheet.show(
      context,
      shopVm: widget.shopVm,
      memberPhone: _phoneCtrl.text.trim().isNotEmpty
          ? _phoneCtrl.text.trim()
          : (widget.member?.phone ?? ''),
    );
  }

  Future<void> _submitOrder() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMsg = null);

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

    try {
      final code = await widget.shopVm.submitCheckout(
        customerName: _nameCtrl.text,
        customerPhone: _phoneCtrl.text,
        deliveryMode: _deliveryMode,
        address: addrText,
        paymentMethod: _paymentMethod,
      );
      if (!mounted) return;
      NfMotion.success();
      setState(() => _createdOrderCode = code);
    } catch (e) {
      if (!mounted) return;
      NfMotion.light();
      setState(() {
        _errorMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
    }
  }

  Future<void> _openWhatsAppConfirmation() async {
    final rawWa = widget.shopVm.settings.waNumber.replaceAll(RegExp(r'\D'), '');
    final waPhone = rawWa.isEmpty
        ? '6289508011241'
        : (rawWa.startsWith('0') ? '62${rawWa.substring(1)}' : rawWa);
    final text = Uri.encodeComponent(
      'Halo NutriFresh, saya baru mengirim pesanan kode #$_createdOrderCode '
      '($_paymentMethod, $_deliveryMode). Mohon info setelah buah ditimbang ya.',
    );
    await launchUrl(
      Uri.parse('https://wa.me/$waPhone?text=$text'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final accent = widget.shopVm.activeMood.accent;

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
                  return _buildSuccessView(scrollCtrl, isDark, accent);
                }
                final cart = widget.shopVm.cart;
                final selAddr = widget.shopVm.selectedAddress;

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
                      padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Keranjang Belanja',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                if (cart.isNotEmpty)
                                  Text(
                                    '${cart.length} item • Ketuk buah untuk ubah berat/catatan',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: cart.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.shopping_bag_outlined,
                                      size: 48,
                                      color: (isDark
                                              ? NfColors.mutedDark
                                              : NfColors.mutedLight)
                                          .withValues(alpha: 0.55),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Keranjang masih kosong',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Pilih buah segar di katalog terlebih dahulu.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView(
                              controller: scrollCtrl,
                              physics: const BouncingScrollPhysics(),
                              padding:
                                  const EdgeInsets.fromLTRB(18, 14, 18, 28),
                              children: [
                                // Daftar item keranjang dengan FOTO, EDIT (tap), HAPUS CEPAT (icon + swipe)
                                for (final item in cart)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Dismissible(
                                      key: ValueKey('cart_${item.productId}'),
                                      direction: DismissDirection.endToStart,
                                      background: Container(
                                        alignment: Alignment.centerRight,
                                        padding:
                                            const EdgeInsets.only(right: 20),
                                        decoration: BoxDecoration(
                                          color: NfColors.danger,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.delete_outline_rounded,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              'Hapus',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      onDismissed: (_) => _deleteWithUndo(item),
                                      child: Material(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(18),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          onTap: () => _editCartItem(item),
                                          child: Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              border: Border.all(
                                                color: isDark
                                                    ? NfColors.hairlineDark
                                                    : NfColors.hairlineLight,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(13),
                                                  child: Container(
                                                    width: 58,
                                                    height: 58,
                                                    color: isDark
                                                        ? NfColors.surfaceDark
                                                        : Colors.white,
                                                    child: item.imgUrl
                                                            .startsWith('http')
                                                        ? Image.network(
                                                            item.imgUrl,
                                                            fit: BoxFit.cover,
                                                            errorBuilder: (_,
                                                                    __, ___) =>
                                                                const Icon(
                                                              Icons.eco_rounded,
                                                              color:
                                                                  NfColors.sage,
                                                            ),
                                                          )
                                                        : const Icon(
                                                            Icons.eco_rounded,
                                                            color: NfColors.sage,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(width: 11),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        item.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          fontSize: 13.5,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        '${item.displayQty} • ${formatRupiah(item.subtotal)}',
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: isDark
                                                              ? NfColors.mint
                                                              : accent,
                                                        ),
                                                      ),
                                                      if (item.itemNote
                                                          .isNotEmpty) ...[
                                                        const SizedBox(
                                                            height: 2),
                                                        Text(
                                                          item.itemNote,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: isDark
                                                                ? NfColors
                                                                    .mutedDark
                                                                : NfColors
                                                                    .mutedLight,
                                                          ),
                                                        ),
                                                      ] else
                                                        Text(
                                                          'Ketuk untuk ubah',
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            color: isDark
                                                                ? NfColors
                                                                    .mutedDark
                                                                : NfColors
                                                                    .mutedLight,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.end,
                                                  children: [
                                                    InkWell(
                                                      onTap: () =>
                                                          _deleteWithUndo(item),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              99),
                                                      child: const Padding(
                                                        padding:
                                                            EdgeInsets.all(4),
                                                        child: Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                          size: 18,
                                                          color:
                                                              NfColors.danger,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        _MiniStepBtn(
                                                          icon: Icons
                                                              .remove_rounded,
                                                          isDark: isDark,
                                                          onTap: () => widget
                                                              .shopVm
                                                              .stepCartItem(
                                                            item.productId,
                                                            -1,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            width: 6),
                                                        _MiniStepBtn(
                                                          icon:
                                                              Icons.add_rounded,
                                                          isDark: isDark,
                                                          accent: accent,
                                                          filled: true,
                                                          onTap: () => widget
                                                              .shopVm
                                                              .stepCartItem(
                                                            item.productId,
                                                            1,
                                                          ),
                                                        ),
                                                      ],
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

                                const SizedBox(height: 10),
                                _buildSegment(
                                  options: const [
                                    'Kirim ke Rumah',
                                    'Ambil di Toko',
                                  ],
                                  selected: _deliveryMode,
                                  isDark: isDark,
                                  accent: accent,
                                  onSelect: (v) =>
                                      setState(() => _deliveryMode = v),
                                ),
                                const SizedBox(height: 16),

                                // Data Pemesan
                                NfUnderlineField(
                                  controller: _nameCtrl,
                                  label: 'Nama Pemesan',
                                  icon: Icons.person_outline_rounded,
                                ),
                                const SizedBox(height: 12),
                                NfUnderlineField(
                                  controller: _phoneCtrl,
                                  label: 'Nomor WhatsApp Aktif',
                                  icon: Icons.phone_android_rounded,
                                  keyboardType: TextInputType.phone,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                ),

                                // Alamat Tersimpan (BUKAN ketik manual berulang)
                                if (_deliveryMode == 'Kirim ke Rumah') ...[
                                  const SizedBox(height: 16),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Alamat Pengiriman',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      TextButton(
                                        onPressed: _openAddressBook,
                                        child: Text(
                                          selAddr == null
                                              ? '+ Tambah Alamat'
                                              : 'Ganti / Pilih',
                                        ),
                                      ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: _openAddressBook,
                                    borderRadius: BorderRadius.circular(18),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: selAddr != null
                                              ? accent.withValues(alpha: 0.45)
                                              : NfColors.amber
                                                  .withValues(alpha: 0.5),
                                        ),
                                      ),
                                      child: selAddr == null
                                          ? const Row(
                                              children: [
                                                Icon(
                                                  Icons
                                                      .add_location_alt_outlined,
                                                  color: NfColors.amber,
                                                ),
                                                SizedBox(width: 10),
                                                Expanded(
                                                  child: Text(
                                                    'Belum ada alamat tersimpan. Ketuk untuk mencari & menyimpan alamat Anda.',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Icon(
                                                  Icons.location_on_rounded,
                                                  color: isDark
                                                      ? NfColors.mint
                                                      : accent,
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Row(
                                                        children: [
                                                          Text(
                                                            selAddr.label,
                                                            style:
                                                                const TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              fontSize: 13,
                                                            ),
                                                          ),
                                                          if (selAddr
                                                              .isDefault) ...[
                                                            const SizedBox(
                                                                width: 6),
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                horizontal: 7,
                                                                vertical: 2,
                                                              ),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: accent,
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            99),
                                                              ),
                                                              child: const Text(
                                                                'Utama',
                                                                style:
                                                                    TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 9.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                      const SizedBox(height: 3),
                                                      Text(
                                                        selAddr.address,
                                                        style: const TextStyle(
                                                          fontSize: 12.5,
                                                          height: 1.35,
                                                        ),
                                                      ),
                                                      if (selAddr
                                                          .note.isNotEmpty) ...[
                                                        const SizedBox(
                                                            height: 2),
                                                        Text(
                                                          'Patokan: ${selAddr.note}',
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            color: isDark
                                                                ? NfColors
                                                                    .mutedDark
                                                                : NfColors
                                                                    .mutedLight,
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.chevron_right_rounded,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                    ),
                                  ),
                                ],

                                if (widget.shopVm.vouchers.isNotEmpty) ...[
                                  const SizedBox(height: 18),
                                  Text(
                                    'Voucher Member',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final v in widget.shopVm.vouchers)
                                        ChoiceChip(
                                          label: Text(
                                            '${v.title} (-${formatRupiah(v.discountRp)})',
                                          ),
                                          selected: widget.shopVm
                                                  .selectedVoucher
                                                  ?.voucherCode ==
                                              v.voucherCode,
                                          onSelected: (sel) =>
                                              widget.shopVm.selectVoucher(
                                            sel ? v : null,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],

                                const SizedBox(height: 18),
                                Text(
                                  'Rencana Metode Bayar',
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                _buildSegment(
                                  options: const ['QRIS', 'Transfer', 'COD'],
                                  selected: _paymentMethod,
                                  isDark: isDark,
                                  accent: accent,
                                  onSelect: (v) =>
                                      setState(() => _paymentMethod = v),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: NfColors.amber
                                        .withValues(alpha: isDark ? 0.16 : 0.10),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: NfColors.amber
                                          .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.scale_rounded,
                                        size: 18,
                                        color: NfColors.amber,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          _paymentMethod == 'COD'
                                              ? 'Bayar tunai saat buah diterima setelah total final ditimbang toko.'
                                              : 'Pembayaran dilakukan setelah buah ditimbang. QRIS / rekening transfer akan muncul di tab Pesanan begitu total final siap dibayar.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            height: 1.38,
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
                                if (_errorMsg != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    _errorMsg!,
                                    style: const TextStyle(
                                      color: NfColors.danger,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Estimasi Sementara',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          'Total pasti mengikuti timbangan toko',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: isDark
                                                ? NfColors.mutedDark
                                                : NfColors.mutedLight,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      formatRupiah(
                                        widget.shopVm.cartEstimatedTotal,
                                      ),
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? NfColors.mint : accent,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                NfPrimaryButton(
                                  label: 'Kirim Pesanan (Tunggu Timbang)',
                                  accentColor: accent,
                                  isLoading: widget.shopVm.isSubmittingOrder,
                                  onPressed: _submitOrder,
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildSuccessView(
    ScrollController scrollCtrl,
    bool isDark,
    Color accent,
  ) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(24, 34, 24, 28),
      children: [
        Icon(
          Icons.check_circle_rounded,
          size: 62,
          color: isDark ? NfColors.mint : NfColors.leaf,
        ),
        const SizedBox(height: 14),
        Text(
          'Pesanan Masuk Antrean Timbang',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Kode #$_createdOrderCode',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? NfColors.mint : accent,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Toko sedang memilih & menimbang buah segar Anda. Setelah total final keluar, tombol Bayar Sekarang (QRIS / Transfer / COD) akan muncul otomatis di tab Pesanan.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
        ),
        const SizedBox(height: 24),
        NfPrimaryButton(
          label: 'Pantau di Tab Pesanan',
          accentColor: accent,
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
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSegment({
    required List<String> options,
    required String selected,
    required bool isDark,
    required Color accent,
    required ValueChanged<String> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: NfPressScale(
                onTap: () => onSelect(opt),
                child: AnimatedContainer(
                  duration: NfMotion.fast,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selected == opt
                        ? (isDark ? accent : Colors.white)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: selected == opt && !isDark
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    opt,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          selected == opt ? FontWeight.w800 : FontWeight.w600,
                      color: selected == opt
                          ? (isDark ? Colors.white : accent)
                          : (isDark ? NfColors.mutedDark : NfColors.mutedLight),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniStepBtn extends StatelessWidget {
  const _MiniStepBtn({
    required this.icon,
    required this.isDark,
    required this.onTap,
    this.accent,
    this.filled = false,
  });

  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;
  final Color? accent;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final bg = filled
        ? (accent ?? NfColors.forest)
        : (isDark ? NfColors.surfaceDark : Colors.white);
    final fg = filled
        ? Colors.white
        : (isDark ? NfColors.inkDark : NfColors.inkLight);
    return NfPressScale(
      onTap: onTap,
      scale: 0.88,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(9),
          border: filled
              ? null
              : Border.all(
                  color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                ),
        ),
        child: Icon(icon, size: 16, color: fg),
      ),
    );
  }
}
