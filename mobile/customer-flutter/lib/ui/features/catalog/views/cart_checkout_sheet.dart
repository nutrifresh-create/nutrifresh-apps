import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../domain/models/member_account.dart';
import '../view_models/shop_view_model.dart';

/// Bottom sheet / layar kaca Keranjang & Checkout lengkap:
/// - Kelola qty / hapus item
/// - Kirim ke Rumah vs Ambil di Toko
/// - Voucher Member
/// - Pembayaran **QRIS Dinamis Mandiri & BRI** (render offline via `qr_flutter`), COD, & Transfer
/// - Submit langsung ke RPC produksi `nf_submit_online_order`.
class CartCheckoutSheet extends StatefulWidget {
  const CartCheckoutSheet({
    super.key,
    required this.shopVm,
    this.member,
  });

  final ShopViewModel shopVm;
  final MemberAccount? member;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    MemberAccount? member,
  }) {
    NfMotion.light();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => CartCheckoutSheet(shopVm: shopVm, member: member),
    );
  }

  @override
  State<CartCheckoutSheet> createState() => _CartCheckoutSheetState();
}

class _CartCheckoutSheetState extends State<CartCheckoutSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addrCtrl;

  String _deliveryMode = 'Kirim ke Rumah';
  String _paymentMethod = 'QRIS';
  late String _qrisBank;
  String? _createdOrderCode;
  int _createdTotal = 0;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.member?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.member?.phone ?? '');
    _addrCtrl = TextEditingController(text: widget.member?.address ?? '');
    _qrisBank = widget.shopVm.settings.qrisActiveBank == 'bri' ? 'bri' : 'mandiri';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  String _activeQrisPayload(int amount) {
    final s = widget.shopVm.settings;
    final base = _qrisBank == 'bri' ? s.qrisBriPayload : s.qrisMandiriPayload;
    return QrisEngine.buildDynamicPayload(base, amount);
  }

  Future<void> _submitOrder() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMsg = null);
    final estTotal = widget.shopVm.cartEstimatedTotal;
    try {
      final code = await widget.shopVm.submitCheckout(
        customerName: _nameCtrl.text,
        customerPhone: _phoneCtrl.text,
        deliveryMode: _deliveryMode,
        address: _addrCtrl.text,
        paymentMethod: _paymentMethod,
      );
      if (!mounted) return;
      NfMotion.success();
      setState(() {
        _createdOrderCode = code;
        _createdTotal = estTotal;
      });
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
    if (rawWa.isEmpty) return;
    final waPhone = rawWa.startsWith('0') ? '62${rawWa.substring(1)}' : rawWa;
    final text = Uri.encodeComponent(
      'Halo NutriFresh, saya baru memesan kode $_createdOrderCode '
      '(${formatRupiah(_createdTotal)}, $_paymentMethod, $_deliveryMode). Mohon diproses ya.',
    );
    final uri = Uri.parse('https://wa.me/$waPhone?text=$text');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(top: 12, bottom: bottomInset),
      child: NfGlassSurface(
        blur: 28,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        tintColor: isDark
            ? NfColors.surfaceDark.withValues(alpha: 0.94)
            : NfColors.ivory.withValues(alpha: 0.96),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.88,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          builder: (context, scrollCtrl) {
            return ListenableBuilder(
              listenable: widget.shopVm,
              builder: (context, _) {
                if (_createdOrderCode != null) {
                  return _buildSuccessView(scrollCtrl, isDark);
                }
                final cart = widget.shopVm.cart;
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                      child: Row(
                        children: [
                          Text(
                            'Keranjang & Checkout',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: cart.isEmpty
                          ? Center(
                              child: Text(
                                'Keranjang masih kosong.',
                                style: TextStyle(
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : ListView(
                              controller: scrollCtrl,
                              physics: const BouncingScrollPhysics(),
                              padding:
                                  const EdgeInsets.fromLTRB(20, 4, 20, 24),
                              children: [
                                for (final item in cart) ...[
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? NfColors.elevatedDark
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${item.displayQty} • ${formatRupiah(item.subtotal)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: isDark
                                                      ? NfColors.mint
                                                      : NfColors.pine,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        NfPressScale(
                                          onTap: () => widget.shopVm
                                              .stepCartItem(item.productId, -1),
                                          child: const Padding(
                                            padding: EdgeInsets.all(6),
                                            child: Icon(
                                              Icons.remove_circle_outline,
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                        NfPressScale(
                                          onTap: () => widget.shopVm
                                              .stepCartItem(item.productId, 1),
                                          child: const Padding(
                                            padding: EdgeInsets.all(6),
                                            child: Icon(
                                              Icons.add_circle_outline,
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                _buildSegment(
                                  options: const [
                                    'Kirim ke Rumah',
                                    'Ambil di Toko',
                                  ],
                                  selected: _deliveryMode,
                                  isDark: isDark,
                                  onSelect: (v) =>
                                      setState(() => _deliveryMode = v),
                                ),
                                const SizedBox(height: 16),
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
                                if (_deliveryMode == 'Kirim ke Rumah') ...[
                                  const SizedBox(height: 12),
                                  NfUnderlineField(
                                    controller: _addrCtrl,
                                    label: 'Alamat Lengkap & Patokan',
                                    icon: Icons.location_on_outlined,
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
                                  'Metode Pembayaran',
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                _buildSegment(
                                  options: const ['QRIS', 'COD', 'Transfer'],
                                  selected: _paymentMethod,
                                  isDark: isDark,
                                  onSelect: (v) =>
                                      setState(() => _paymentMethod = v),
                                ),
                                if (_paymentMethod == 'QRIS') ...[
                                  const SizedBox(height: 14),
                                  _buildQrisCard(
                                    widget.shopVm.cartEstimatedTotal,
                                    isDark,
                                  ),
                                ],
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
                                    const Text(
                                      'Total Estimasi',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      formatRupiah(
                                        widget.shopVm.cartEstimatedTotal,
                                      ),
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? NfColors.mint
                                            : NfColors.forest,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                NfPrimaryButton(
                                  label: 'Kirim Pesanan Sekarang',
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

  Widget _buildQrisCard(int amount, bool isDark) {
    final payload = _activeQrisPayload(amount);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? NfColors.elevatedDark : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: Column(
        children: [
          _buildSegment(
            options: const ['mandiri', 'bri'],
            labels: const ['QRIS Mandiri', 'QRIS BRI'],
            selected: _qrisBank,
            isDark: isDark,
            onSelect: (v) => setState(() => _qrisBank = v),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: QrImageView(
              data: payload,
              version: QrVersions.auto,
              size: 168,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Scan nominal pas ${formatRupiah(amount)} (${_qrisBank == 'bri' ? 'BRI' : 'Mandiri'})',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isDark ? NfColors.mint : NfColors.forest,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessView(ScrollController scrollCtrl, bool isDark) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
      children: [
        Icon(
          Icons.check_circle_rounded,
          size: 56,
          color: isDark ? NfColors.mint : NfColors.leaf,
        ),
        const SizedBox(height: 12),
        Text(
          'Pesanan Berhasil Dikirim',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Kode Pesanan: $_createdOrderCode',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: isDark ? NfColors.mint : NfColors.forest,
          ),
        ),
        const SizedBox(height: 18),
        if (_paymentMethod == 'QRIS') _buildQrisCard(_createdTotal, isDark),
        const SizedBox(height: 20),
        if (widget.shopVm.settings.waNumber.isNotEmpty) ...[
          NfPrimaryButton(
            label: 'Konfirmasi via WhatsApp',
            onPressed: _openWhatsAppConfirmation,
          ),
          const SizedBox(height: 10),
        ],
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Selesai & Kembali ke Katalog'),
        ),
      ],
    );
  }

  Widget _buildSegment({
    required List<String> options,
    List<String>? labels,
    required String selected,
    required bool isDark,
    required ValueChanged<String> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++)
            Expanded(
              child: NfPressScale(
                onTap: () => onSelect(options[i]),
                child: AnimatedContainer(
                  duration: NfMotion.fast,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selected == options[i]
                        ? (isDark ? NfColors.forest : Colors.white)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    labels != null ? labels[i] : options[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected == options[i]
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: selected == options[i]
                          ? (isDark ? Colors.white : NfColors.forest)
                          : (isDark
                              ? NfColors.mutedDark
                              : NfColors.mutedLight),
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
