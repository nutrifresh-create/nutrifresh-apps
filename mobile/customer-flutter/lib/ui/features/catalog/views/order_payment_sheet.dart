import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/services/nf_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Bottom sheet pembayaran yang HANYA muncul saat pesanan selesai ditimbang ("Bayar Sekarang"):
/// - QRIS Dinamis menampilkan **HANYA 1 QRIS yang aktif di pengaturan POS** (tanpa toggle Mandiri/BRI!).
/// - Transfer Bank menampilkan **2 rekening resmi NutriFresh** dari foto toko dengan tombol salin cepat.
/// - Langsung menyediakan tombol Upload Bukti Bayar (Kamera/Galeri) & Konfirmasi WA.
class OrderPaymentSheet extends StatefulWidget {
  const OrderPaymentSheet({
    super.key,
    required this.order,
    required this.settings,
    this.shopVm,
    this.memberPhone = '',
  });

  final OnlineOrderSummary order;
  final StoreSettings settings;
  final ShopViewModel? shopVm;
  final String memberPhone;

  static Future<void> show(
    BuildContext context, {
    required OnlineOrderSummary order,
    required StoreSettings settings,
    ShopViewModel? shopVm,
    String memberPhone = '',
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.50),
      builder: (_) => OrderPaymentSheet(
        order: order,
        settings: settings,
        shopVm: shopVm,
        memberPhone: memberPhone,
      ),
    );
  }

  @override
  State<OrderPaymentSheet> createState() => _OrderPaymentSheetState();
}

class _OrderPaymentSheetState extends State<OrderPaymentSheet> {
  late String _tab; // 'qris' | 'transfer'
  final _picker = ImagePicker();
  final GlobalKey _qrisCaptureKey = GlobalKey();
  bool _uploading = false;
  bool _savingQris = false;
  bool _useStaticFallback = false;
  bool _choosingProofSource = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.order.paymentMethod.toLowerCase().contains('transfer')
        ? 'transfer'
        : 'qris';
  }

  Future<void> _saveOrShareQrisCard() async {
    if (_savingQris) return;
    setState(() => _savingQris = true);
    ui.Image? image;
    try {
      final ctx = _qrisCaptureKey.currentContext;
      final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      image = await boundary.toImage(pixelRatio: 3.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final safeCode = widget.order.orderCode
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      await nfSharePngBytes(
        data.buffer.asUint8List(),
        fileName: 'QRIS_NutriFresh_$safeCode.png',
        text:
            'QRIS NutriFresh #${widget.order.orderCode} • ${formatRupiah(widget.order.grandTotal)}',
      );
    } catch (e) {
      if (mounted) {
        NfToast.show(context, 'Gagal menyimpan QRIS: $e', isError: true);
      }
    } finally {
      image?.dispose();
      if (mounted) setState(() => _savingQris = false);
    }
  }

  void _openQrisLightbox(String payload, String bankLabel, int amount) {
    if (payload.isEmpty) return;
    NfMotion.tap();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'QRIS $bankLabel • #${widget.order.orderCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: NfColors.inkLight,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, color: NfColors.inkLight),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              QrImageView(
                data: payload,
                version: QrVersions.auto,
                size: (MediaQuery.sizeOf(ctx).width - 110).clamp(180.0, 260.0),
              ),
              const SizedBox(height: 10),
              Text(
                _useStaticFallback
                    ? 'QRIS Statis — masukkan nominal ${formatRupiah(amount)} secara manual'
                    : 'Nominal otomatis ${formatRupiah(amount)}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: NfColors.forest,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _uploadProofFromSource(ImageSource src) async {
    final vm = widget.shopVm;
    if (vm == null || _uploading) return;
    if (src == ImageSource.camera) {
      final ok = await NfPermissionHelper.ensureCamera(
        context,
        subtitle: 'Kamera dipakai untuk memotret struk transfer atau bukti pembayaran Anda.',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _uploading = true;
      _choosingProofSource = false;
    });
    try {
      final file = await _picker.pickImage(
        source: src,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 65,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await vm.uploadOrderProof(
        order: widget.order,
        bytes: bytes,
        phone: widget.memberPhone,
        paymentMethodOverride: _tab == 'transfer' ? 'Transfer Bank' : 'QRIS',
      );
      if (!mounted) return;
      NfMotion.success();
      Navigator.of(context).pop();
      NfToast.show(
        context,
        'Bukti pembayaran terkirim! Kasir segera memverifikasi.',
        isSuccess: true,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      final code = e.code.toLowerCase();
      if (code.contains('photo') || code.contains('gallery') || code.contains('denied')) {
        if (src == ImageSource.camera) {
          await NfPermissionHelper.ensureCamera(context);
        } else {
          await NfPermissionHelper.showPhotosRecovery(context);
        }
      } else {
        NfToast.show(context, 'Gagal mengunggah bukti: ${e.message ?? e.code}', isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      NfToast.show(context, 'Gagal mengunggah bukti: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    NfMotion.success();
    NfToast.show(context, '$label disalin: $value', isSuccess: true);
  }

  Future<void> _confirmViaWa() async {
    final phone = widget.settings.cleanWaDigits;
    final text = Uri.encodeComponent(
      'Halo NutriFresh, saya ingin mengirim bukti pembayaran untuk pesanan '
      '#${widget.order.orderCode} sejumlah ${formatRupiah(widget.order.grandTotal)}.',
    );
    await nfOpenExternalUrl(context, 'https://wa.me/$phone?text=$text');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final ord = widget.order;
    final amount = (ord.dpAmount > 0 && ord.dpAmount < ord.grandTotal)
        ? (ord.grandTotal - ord.dpAmount)
        : ord.grandTotal;
    final staticBase = widget.settings.activeQrisPayload.trim();
    final activePayload = _useStaticFallback
        ? staticBase
        : QrisEngine.buildDynamicPayload(staticBase, amount);
    final activeBankLbl = widget.settings.activeQrisBankLabel;

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pembayaran Pesanan',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          'Kode #${ord.orderCode}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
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
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: NfColors.forest.withValues(alpha: isDark ? 0.45 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total Final Tagihan',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      formatRupiah(amount),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isDark ? NfColors.mint : NfColors.forest,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Pilih tampilan QRIS (sesuai setting POS) atau Transfer Rekening dengan sliding pill halus
              NfSlidingSegment(
                options: const ['qris', 'transfer'],
                labels: const ['QRIS Dinamis', 'Transfer Bank'],
                selected: _tab,
                onSelect: (v) => setState(() => _tab = v),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: NfMotion.d(NfMotion.medium),
                switchInCurve: NfMotion.glide,
                switchOutCurve: NfMotion.exit,
                child: _tab == 'qris'
                    ? Column(
                        key: const ValueKey('tab_qris'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RepaintBoundary(
                            key: _qrisCaptureKey,
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: NfColors.hairlineLight,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Image.asset(
                                        'assets/images/logo.png',
                                        width: 24,
                                        height: 24,
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        'NUTRIFRESH',
                                        style: TextStyle(
                                          color: NfColors.forest,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5,
                                          letterSpacing: 1.1,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (widget.settings.qrisActiveBank == 'bri'
                                              ? const Color(0xFF1D4ED8)
                                              : NfColors.forest)
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      '${_useStaticFallback ? 'QRIS Statis' : 'QRIS Dinamis'} • $activeBankLbl',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: widget.settings.qrisActiveBank == 'bri'
                                            ? const Color(0xFF1D4ED8)
                                            : NfColors.forest,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (activePayload.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Text(
                                        'Payload QRIS belum tersedia. Gunakan Transfer Bank atau hubungi admin.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: NfColors.danger,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    )
                                  else
                                    GestureDetector(
                                      onTap: () => _openQrisLightbox(
                                        activePayload,
                                        activeBankLbl,
                                        amount,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(16),
                                          border: Border.all(
                                            color: NfColors.hairlineLight,
                                          ),
                                        ),
                                        child: QrImageView(
                                          data: activePayload,
                                          version: QrVersions.auto,
                                          size: 204,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _useStaticFallback
                                        ? 'Mode Statis — ketik nominal ${formatRupiah(amount)} di e-wallet/m-banking'
                                        : 'Nominal otomatis terkunci ${formatRupiah(amount)}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: NfColors.inkLight,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Pesanan #${ord.orderCode} • Ketuk QR untuk perbesar',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: NfColors.mutedLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: activePayload.isEmpty || _savingQris
                                      ? null
                                      : _saveOrShareQrisCard,
                                  icon: Icon(
                                    _savingQris
                                        ? Icons.hourglass_top_rounded
                                        : Icons.download_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _savingQris ? 'Menyiapkan...' : 'Simpan / Bagikan QR',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: activePayload.isEmpty
                                    ? null
                                    : () => _openQrisLightbox(
                                          activePayload,
                                          activeBankLbl,
                                          amount,
                                        ),
                                icon: const Icon(Icons.zoom_in_rounded, size: 17),
                                label: const Text('Perbesar'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: TextButton(
                              onPressed: () {
                                NfMotion.tap();
                                setState(
                                  () => _useStaticFallback = !_useStaticFallback,
                                );
                              },
                              child: Text(
                                _useStaticFallback
                                    ? 'Kembali ke QRIS Dinamis (nominal otomatis)'
                                    : 'M-Banking gagal scan? Coba QRIS Statis',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Builder(
                        key: const ValueKey('tab_transfer'),
                        builder: (_) {
                          final acc = widget.settings.activeBankAccount;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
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
                                          Row(
                                            children: [
                                              Text(
                                                acc.bankName,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: acc.isBri
                                                      ? (isDark
                                                          ? const Color(0xFF93C5FD)
                                                          : const Color(0xFF1D4ED8))
                                                      : (isDark
                                                          ? NfColors.mint
                                                          : NfColors.forest),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: (acc.isBri
                                                          ? const Color(0xFF1D4ED8)
                                                          : NfColors.forest)
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  'Rekening Aktif',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                    color: acc.isBri
                                                        ? (isDark
                                                            ? const Color(0xFF93C5FD)
                                                            : const Color(0xFF1D4ED8))
                                                        : (isDark
                                                            ? NfColors.mint
                                                            : NfColors.forest),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          SelectableText(
                                            acc.formattedNumber,
                                            style: const TextStyle(
                                              fontSize: 17.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'a.n. ${acc.accountHolder}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? NfColors.mutedDark
                                                  : NfColors.mutedLight,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    NfPressScale(
                                      onTap: () => _copyText(
                                        acc.accountNumber,
                                        'No. Rek ${acc.bankName}',
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? NfColors.forest
                                              : Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isDark
                                                ? NfColors.mint
                                                    .withValues(alpha: 0.4)
                                                : NfColors.hairlineLight,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.copy_rounded,
                                              size: 15,
                                              color: isDark
                                                  ? NfColors.mint
                                                  : NfColors.forest,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Salin',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                color: isDark
                                                    ? NfColors.mint
                                                    : NfColors.forest,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Transfer tepat ${formatRupiah(amount)}, lalu unggah bukti bayar di bawah ini agar kasir segera memproses.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              const SizedBox(height: 16),
              if (widget.shopVm != null) ...[
                // Swap inline di dalam sheet yang sama (SlavaUX Ep. 18 — tanpa menumpuk 2 sheet!)
                AnimatedSwitcher(
                  duration: NfMotion.fast,
                  child: _choosingProofSource
                      ? Container(
                          key: const ValueKey('pick_proof_inline'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark
                                ? NfColors.elevatedDark
                                : const Color(0xFFF6F8F5),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isDark
                                  ? NfColors.hairlineDark
                                  : NfColors.hairlineLight,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _uploading
                                        ? null
                                        : () => setState(
                                              () => _choosingProofSource = false,
                                            ),
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      size: 20,
                                    ),
                                  ),
                                  const Expanded(
                                    child: Text(
                                      'Pilih Sumber Bukti Bayar',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              NfPrimaryButton(
                                label: 'Pilih Screenshot dari Galeri',
                                height: 46,
                                isLoading: _uploading,
                                onPressed: () =>
                                    _uploadProofFromSource(ImageSource.gallery),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: _uploading
                                      ? null
                                      : () => _uploadProofFromSource(
                                            ImageSource.camera,
                                          ),
                                  icon: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Foto Bukti dari Kamera',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          key: const ValueKey('pay_actions_main'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            NfPrimaryButton(
                              label: 'Upload Bukti Bayar Sekarang',
                              isLoading: _uploading,
                              onPressed: () {
                                NfMotion.tap();
                                setState(() => _choosingProofSource = true);
                              },
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _confirmViaWa,
                              icon: const Icon(Icons.chat_rounded, size: 17),
                              label: const Text('Atau Konfirmasi via WhatsApp'),
                            ),
                          ],
                        ),
                ),
              ] else
                NfPrimaryButton(
                  label: 'Kirim Bukti Bayar via WhatsApp',
                  onPressed: _confirmViaWa,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
