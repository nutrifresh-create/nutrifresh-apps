import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'live_courier_map_sheet.dart';
import 'order_payment_sheet.dart';
import 'receipt_sheet.dart';

/// Halaman Detail & Lacak Pesanan lengkap (v2.0):
/// - `NfFruitPullRefresh` (tanpa spinner lingkaran biasa).
/// - Stepper 5 langkah sejajar presisi, kurir, void reason, catatan toko.
/// - **Upload Bukti Transfer / QRIS** dari Kamera/Galeri (`image_picker` + Supabase Storage).
/// - **Lacak Posisi Kurir Live**, **Konfirmasi Terima Ojol**, **Resi Digital PNG**, **WA Toko**, & **Pesan Ulang**.
/// - **Live Chat 2 Arah** teks + kirim/tampilkan foto + auto-scroll ke bawah.
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage({
    super.key,
    required this.orderCode,
    required this.shopVm,
    required this.mood,
    this.memberPhone = '',
    this.senderName = '',
    this.onReordered,
    this.onReorderParcel,
  });

  final String orderCode;
  final ShopViewModel shopVm;
  final NfCategoryMood mood;
  final String memberPhone;
  final String senderName;
  final VoidCallback? onReordered;
  final VoidCallback? onReorderParcel;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  final _chatCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _picker = ImagePicker();
  bool _sending = false;
  bool _approving = false;
  bool _uploadingProof = false;
  bool _confirmingOjol = false;
  bool _cancelling = false;
  bool _submittingReview = false;
  bool _reordering = false;
  bool _reloadingMissing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.shopVm.markNotificationsReadByRef(widget.orderCode);
      }
    });
    if (_findOrder() == null) {
      _reloadingMissing = true;
      widget.shopVm
          .refreshOrders(phone: widget.memberPhone, silent: true)
          .whenComplete(() {
        if (mounted) setState(() => _reloadingMissing = false);
      });
    }
  }

  @override
  void dispose() {
    _chatCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  OnlineOrderSummary? _findOrder() {
    final target = widget.orderCode.trim().toLowerCase();
    for (final o in widget.shopVm.orders) {
      if (o.orderCode.trim().toLowerCase() == target ||
          o.orderId.trim().toLowerCase() == target) {
        return o;
      }
    }
    return null;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: NfMotion.medium,
          curve: NfMotion.glide,
        );
      }
    });
  }

  Future<ImageSource?> _pickSource() async {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Pilih Sumber Foto',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const Icon(Icons.camera_alt_rounded),
                  title: const Text('Ambil dari Kamera'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_rounded),
                  title: const Text('Pilih dari Galeri'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _uploadProof(OnlineOrderSummary ord) async {
    final src = await _pickSource();
    if (src == null || !mounted) return;
    if (src == ImageSource.camera) {
      final ok = await NfPermissionHelper.ensureCamera(
        context,
        subtitle: 'Kamera dipakai untuk memotret bukti pembayaran pesanan #${ord.orderCode}.',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _uploadingProof = true);
    try {
      final file = await _picker.pickImage(
        source: src,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 65,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await widget.shopVm.uploadOrderProof(
        order: ord,
        bytes: bytes,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfMotion.success();
      NfToast.show(
        context,
        'Bukti bayar terkirim! Toko segera memverifikasi.',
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
      if (mounted) setState(() => _uploadingProof = false);
    }
  }

  Future<void> _sendChatImage(OnlineOrderSummary ord) async {
    final src = await _pickSource();
    if (src == null || !mounted) return;
    if (src == ImageSource.camera) {
      final ok = await NfPermissionHelper.ensureCamera(
        context,
        subtitle: 'Kamera dipakai untuk mengambil foto pesanan yang akan dikirim ke kasir.',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _sending = true);
    try {
      final file = await _picker.pickImage(
        source: src,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 62,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final url = await widget.shopVm.uploadMediaImage(
        bytes: bytes,
        folder: 'chat_media',
      );
      await widget.shopVm.sendOrderChat(
        order: ord,
        message: '📷 Mengirim foto',
        senderName: widget.senderName,
        imageUrl: url,
      );
      if (!mounted) return;
      NfMotion.tap();
      _scrollToBottom();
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
        NfToast.show(context, 'Gagal mengirim foto: ${e.message ?? e.code}', isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      NfToast.show(context, 'Gagal mengirim foto: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendChat(OnlineOrderSummary ord) async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.shopVm.sendOrderChat(
        order: ord,
        message: text,
        senderName: widget.senderName,
      );
      if (!mounted) return;
      _chatCtrl.clear();
      NfMotion.tap();
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      NfToast.show(context, 'Gagal mengirim pesan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _approveCod(OnlineOrderSummary ord) async {
    if (_approving) return;
    setState(() => _approving = true);
    try {
      await widget.shopVm.approveCodOrder(ord, phone: widget.memberPhone);
      if (!mounted) return;
      NfMotion.success();
      NfToast.show(
        context,
        'Pesanan disetujui! Toko segera menyiapkan buah Anda.',
        isSuccess: true,
      );
    } catch (e) {
      if (!mounted) return;
      NfToast.show(context, 'Gagal menyetujui: $e', isError: true);
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  Future<void> _confirmOjol(OnlineOrderSummary ord) async {
    if (_confirmingOjol) return;
    setState(() => _confirmingOjol = true);
    try {
      final ok = await widget.shopVm.confirmOjolReceived(
        ord,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfToast.show(
        context,
        ok
            ? 'Terima kasih! Konfirmasi diterima — kasir segera menerbitkan resi.'
            : 'Gagal mengonfirmasi penerimaan.',
        isSuccess: ok,
        isError: !ok,
      );
    } finally {
      if (mounted) setState(() => _confirmingOjol = false);
    }
  }

  Future<void> _openWaHelp(OnlineOrderSummary ord) async {
    final msg = 'Halo NutriFresh, saya ingin menanyakan pesanan #${ord.orderCode} (${ord.status}).';
    await nfOpenExternalUrl(
      context,
      'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  Future<void> _showCancelSheet(OnlineOrderSummary ord) async {
    const reasons = [
      'Salah pilih buah / berat',
      'Ingin ubah alamat pengiriman',
      'Tidak jadi memesan',
      'Mau pesan ulang nanti',
    ];
    String chosen = reasons.first;
    final noteCtrl = TextEditingController();
    final confirm = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Batalkan Pesanan?',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Pilih alasan pembatalan pesanan #${ord.orderCode}:',
                        style: const TextStyle(fontSize: 12.2),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final r in reasons)
                            ChoiceChip(
                              label: Text(r, style: const TextStyle(fontSize: 11.5)),
                              selected: chosen == r,
                              onSelected: (_) => setS(() => chosen = r),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: noteCtrl,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: 'Catatan Tambahan (opsional)',
                          hintText: 'Contoh: Mau ganti alamat / jadwal kirim',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('Kembali'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: NfColors.danger,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('Batalkan'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    final finalReason = noteCtrl.text.trim().isNotEmpty
        ? '$chosen (${noteCtrl.text.trim()})'
        : chosen;
    WidgetsBinding.instance.addPostFrameCallback((_) => noteCtrl.dispose());
    if (confirm != true || !mounted || _cancelling) return;
    setState(() => _cancelling = true);
    try {
      final ok = await widget.shopVm.cancelOrderSelf(
        ord,
        reason: finalReason,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfMotion.light();
      NfToast.show(
        context,
        ok
            ? 'Pesanan #${ord.orderCode} berhasil dibatalkan.'
            : 'Permintaan pembatalan telah dikirim ke chat kasir.',
        isSuccess: ok,
      );
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _showReviewSheet(OnlineOrderSummary ord) async {
    const tags = ['Manis', 'Segar', 'Timbangan pas', 'Pengiriman cepat', 'Rapi'];
    int stars = 5;
    final selectedTags = <String>{'Segar'};
    final commentCtrl = TextEditingController();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Beri Rating & Ulasan Buah',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Bagaimana kesegaran buah di pesanan #${ord.orderCode}?',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 1; i <= 5; i++)
                            IconButton(
                              onPressed: () {
                                NfMotion.tap();
                                setS(() => stars = i);
                              },
                              icon: Icon(
                                i <= stars
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 36,
                                color: NfColors.amber,
                              ),
                            ),
                        ],
                      ),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final t in tags)
                            FilterChip(
                              label: Text(t, style: const TextStyle(fontSize: 11.5)),
                              selected: selectedTags.contains(t),
                              onSelected: (v) => setS(() {
                                if (v) {
                                  selectedTags.add(t);
                                } else {
                                  selectedTags.remove(t);
                                }
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: commentCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: 'Ulasan Singkat (opsional)',
                          hintText: 'Contoh: Buahnya segar, manis, timbangan pas',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      NfPrimaryButton(
                        label: 'Kirim Ulasan',
                        accentColor: NfColors.forest,
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    final comment = commentCtrl.text.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) => commentCtrl.dispose());
    if (saved != true || !mounted || _submittingReview) return;
    setState(() => _submittingReview = true);
    try {
      final bonus = await widget.shopVm.submitOrderReview(
        order: ord,
        rating: stars,
        tags: selectedTags.toList(),
        comment: comment,
        reviewerName: widget.senderName.isNotEmpty ? widget.senderName : 'Pelanggan',
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfMotion.success();
      NfToast.show(
        context,
        bonus > 0
            ? 'Terima kasih atas ulasannya! +$bonus poin bonus ditambahkan.'
            : 'Terima kasih atas ulasan Anda! Rating tersimpan di produk.',
        isSuccess: true,
      );
    } finally {
      if (mounted) setState(() => _submittingReview = false);
    }
  }

  void _openLightbox(String url, String title) {
    NfMotion.light();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          title: Text(title, style: const TextStyle(fontSize: 15)),
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: NfFruitImage(
              url: url,
              fit: BoxFit.contain,
              placeholderColor: Colors.transparent,
              accentColor: Colors.white,
              loaderSize: 40,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final solidAccent = widget.mood.accent;
    final accent = isDark ? NfColors.mint : solidAccent;

    return ListenableBuilder(
      listenable: widget.shopVm,
      builder: (context, _) {
        final ord = _findOrder();
        if (ord == null) {
          return Scaffold(
            appBar: AppBar(title: Text('#${widget.orderCode}')),
            body: Center(
              child: _reloadingMissing
                  ? NfFruitMorphLoader(
                      size: 42,
                      color: solidAccent,
                      label: 'Memuat detail pesanan...',
                    )
                  : const Text('Pesanan tidak ditemukan.'),
            ),
          );
        }

        final steps = ord.deliveryMode == 'Ambil di Toko'
            ? const ['Diterima', 'Ditimbang', 'Konfirmasi', 'Siap', 'Selesai']
            : const ['Diterima', 'Ditimbang', 'Konfirmasi', 'Diantar', 'Selesai'];
        final activeStep = ord.isCancelled ? -1 : ord.progressStepIndex;

        final photos = <(String, String)>[
          if (ord.weighPhotoUrl.isNotEmpty) ('Foto Timbangan', ord.weighPhotoUrl),
          if (ord.paymentProofUrl.isNotEmpty) ('Bukti Bayar', ord.paymentProofUrl),
          if (ord.deliveryProofUrl.isNotEmpty) ('Bukti Pengantaran', ord.deliveryProofUrl),
        ];

        return Scaffold(
          backgroundColor: isDark ? NfColors.obsidian : NfColors.ivory,
          appBar: AppBar(
            title: Text('Pesanan #${ord.orderCode}'),
            actions: [
              IconButton(
                tooltip: 'Resi Digital',
                onPressed: () => DigitalReceiptSheet.show(
                  context,
                  order: ord,
                  settings: widget.shopVm.settings,
                  shopVm: widget.shopVm,
                ),
                icon: const Icon(Icons.receipt_long_rounded),
              ),
              IconButton(
                tooltip: 'WA Toko',
                onPressed: () => _openWaHelp(ord),
                icon: const Icon(Icons.chat_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: NfFruitPullRefresh(
                  color: solidAccent,
                  onRefresh: () => widget.shopVm.refreshOrders(
                    phone: widget.memberPhone,
                    silent: true,
                  ),
                  child: ListView(
                    controller: _scrollCtrl,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    children: [
                      // 1. Kartu status + stepper presisi
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    ord.status,
                                    style: TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                      color: ord.isCancelled
                                          ? NfColors.danger
                                          : accent,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: solidAccent.withValues(
                                      alpha: isDark ? 0.25 : 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    ord.deliveryMode,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (ord.createdAt.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                NfTime.formatDateTime(ord.createdAt),
                                style: TextStyle(
                                  fontSize: 11.2,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              ),
                            ],
                            if (ord.isCancelled && ord.voidReason.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: NfColors.danger.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Alasan dibatalkan: ${ord.voidReason}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: NfColors.danger,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                            if (!ord.isCancelled) ...[
                              const SizedBox(height: 16),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (var i = 0; i < steps.length; i++)
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Container(
                                                  height: 3,
                                                  color: i == 0
                                                      ? Colors.transparent
                                                      : (i <= activeStep
                                                          ? solidAccent
                                                          : (isDark
                                                              ? Colors.white
                                                                  .withValues(
                                                                  alpha: 0.12,
                                                                )
                                                              : Colors.black
                                                                  .withValues(
                                                                  alpha: 0.10,
                                                                ))),
                                                ),
                                              ),
                                              AnimatedContainer(
                                                duration: NfMotion.d(
                                                  NfMotion.medium,
                                                ),
                                                width: 18,
                                                height: 18,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: i <= activeStep
                                                      ? solidAccent
                                                      : (isDark
                                                          ? NfColors.elevatedDark
                                                          : const Color(
                                                              0xFFE5E7EB,
                                                            )),
                                                ),
                                                child: i <= activeStep
                                                    ? const Icon(
                                                        Icons.check_rounded,
                                                        size: 11,
                                                        color: Colors.white,
                                                      )
                                                    : null,
                                              ),
                                              Expanded(
                                                child: Container(
                                                  height: 3,
                                                  color: i == steps.length - 1
                                                      ? Colors.transparent
                                                      : (i < activeStep
                                                          ? solidAccent
                                                          : (isDark
                                                              ? Colors.white
                                                                  .withValues(
                                                                  alpha: 0.12,
                                                                )
                                                              : Colors.black
                                                                  .withValues(
                                                                  alpha: 0.10,
                                                                ))),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            steps[i],
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: i <= activeStep
                                                  ? FontWeight.w800
                                                  : FontWeight.w500,
                                              color: i <= activeStep
                                                  ? accent
                                                  : (isDark
                                                      ? NfColors.mutedDark
                                                      : NfColors.mutedLight),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (ord.courierName.isNotEmpty) ...[
                              const Divider(height: 22),
                              Row(
                                children: [
                                  Icon(
                                    Icons.delivery_dining_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Kurir: ${ord.courierName}${ord.ojolProvider.isNotEmpty ? ' (${ord.ojolProvider})' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (ord.deliveryDate.isNotEmpty ||
                                ord.deliveryTime.isNotEmpty ||
                                ord.dpAmount > 0) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (ord.deliveryDate.isNotEmpty ||
                                      ord.deliveryTime.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: solidAccent.withValues(
                                          alpha: isDark ? 0.22 : 0.09,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        'Jadwal: ${[
                                          if (ord.deliveryDate.isNotEmpty)
                                            ord.deliveryDate,
                                          if (ord.deliveryTime.isNotEmpty)
                                            ord.deliveryTime,
                                        ].join(' • ')}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                  if (ord.dpAmount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: NfColors.amber.withValues(
                                          alpha: isDark ? 0.22 : 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        'DP Dibayar: ${formatRupiah(ord.dpAmount)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? const Color(0xFFFDE68A)
                                              : const Color(0xFF92400E),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (ord.destinations.length > 1) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? NfColors.elevatedDark
                                      : const Color(0xFFF6F8F5),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Tujuan Pengantaran Parsel (${ord.destinations.length} titik):',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: accent,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    for (final d in ord.destinations)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          children: [
                                            Icon(
                                              d['delivered'] == true
                                                  ? Icons.check_circle_rounded
                                                  : Icons.radio_button_unchecked_rounded,
                                              size: 14,
                                              color: d['delivered'] == true
                                                  ? NfColors.leaf
                                                  : (isDark
                                                      ? NfColors.mutedDark
                                                      : NfColors.mutedLight),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                '${d['qty'] ?? 1}× — ${d['address'] ?? '-'}',
                                                style: const TextStyle(fontSize: 11.4),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            if (ord.customerConfirmedAt.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: NfColors.leaf.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.verified_rounded,
                                      size: 16,
                                      color: NfColors.leaf,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        'Dikonfirmasi diterima (${NfTime.formatDateTime(ord.customerConfirmedAt)})',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (ord.address.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.location_on_outlined,
                                    size: 16,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      ord.address,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (ord.cashierNote.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: NfColors.amber
                                      .withValues(alpha: isDark ? 0.16 : 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Catatan Toko: ${ord.cashierNote}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                            if (ord.needsPayment) ...[
                              const SizedBox(height: 14),
                              if (ord.isCod)
                                NfPrimaryButton(
                                  label:
                                      'Setuju & ${ord.deliveryMode == 'Ambil di Toko' ? 'Siapkan di Toko' : 'Kirim (COD)'}',
                                  height: 46,
                                  accentColor: solidAccent,
                                  isLoading: _approving,
                                  onPressed: () => _approveCod(ord),
                                )
                              else ...[
                                NfPrimaryButton(
                                  label:
                                      'Bayar Sekarang (${formatRupiah(ord.grandTotal)})',
                                  height: 46,
                                  accentColor: const Color(0xFFB45309),
                                  onPressed: () => OrderPaymentSheet.show(
                                    context,
                                    order: ord,
                                    settings: widget.shopVm.settings,
                                    shopVm: widget.shopVm,
                                    memberPhone: widget.memberPhone,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                  ),
                                  onPressed: _uploadingProof
                                      ? null
                                      : () => _uploadProof(ord),
                                  icon: _uploadingProof
                                      ? const NfFruitMorphLoader(
                                          size: 16,
                                          strokeWidth: 1.6,
                                        )
                                      : const Icon(
                                          Icons.upload_file_rounded,
                                          size: 18,
                                        ),
                                  label: const Text(
                                    'Upload Bukti Transfer / QRIS',
                                  ),
                                ),
                              ],
                            ],
                            if (ord.isCourierDelivery) ...[
                              const SizedBox(height: 12),
                              NfPrimaryButton(
                                label: 'Lacak Posisi Kurir Live',
                                height: 44,
                                accentColor: const Color(0xFF0284C7),
                                onPressed: () => LiveCourierMapSheet.show(
                                  context,
                                  orderCode: ord.orderCode,
                                  shopVm: widget.shopVm,
                                  memberPhone: widget.memberPhone,
                                ),
                              ),
                            ],
                            if (ord.canConfirmOjolReceived) ...[
                              const SizedBox(height: 12),
                              if (ord.trackingUrl.startsWith('http'))
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(40),
                                  ),
                                  onPressed: () => nfOpenExternalUrl(
                                    context,
                                    ord.trackingUrl,
                                    fallbackError: 'Gagal membuka tautan lacak Ojol.',
                                  ),
                                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                                  label: const Text('Buka Tautan Lacak Ojol'),
                                ),
                              const SizedBox(height: 8),
                              NfPrimaryButton(
                                label: 'Pesanan Sudah Saya Terima',
                                height: 44,
                                accentColor: NfColors.leaf,
                                isLoading: _confirmingOjol,
                                onPressed: () => _confirmOjol(ord),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Tombol aksi cepat Resi & Pesan Ulang
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => DigitalReceiptSheet.show(
                                context,
                                order: ord,
                                settings: widget.shopVm.settings,
                                shopVm: widget.shopVm,
                              ),
                              icon: const Icon(Icons.receipt_long_rounded, size: 17),
                              label: const Text('Resi Digital'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _reordering
                                  ? null
                                  : () async {
                                      if (ord.isParcelPo) {
                                        widget.shopVm.reorderParcelOrder(ord);
                                        widget.onReorderParcel?.call();
                                        Navigator.of(context).pop();
                                        return;
                                      }
                                      setState(() => _reordering = true);
                                      try {
                                        final (added, skipped) = await widget.shopVm
                                            .reorderRegularItems(ord);
                                        if (!mounted) return;
                                        NfToast.show(
                                          context,
                                          added > 0
                                              ? '$added item ditambahkan ke keranjang${skipped > 0 ? ' ($skipped habis)' : ''}.'
                                              : 'Produk pesanan ini sedang tidak tersedia.',
                                          isSuccess: added > 0,
                                          isError: added == 0,
                                        );
                                        if (added > 0) {
                                          widget.onReordered?.call();
                                          Navigator.of(context).pop();
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() => _reordering = false);
                                        }
                                      }
                                    },
                              icon: const Icon(Icons.replay_rounded, size: 17),
                              label: const Text('Pesan Ulang'),
                            ),
                          ),
                        ],
                      ),

                      if (ord.isWaitingWeigh && !ord.isCancelled) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NfColors.danger,
                            side: const BorderSide(color: NfColors.danger),
                            minimumSize: const Size.fromHeight(42),
                          ),
                          onPressed: () => _showCancelSheet(ord),
                          icon: const Icon(Icons.cancel_outlined, size: 17),
                          label: const Text('Batalkan Pesanan'),
                        ),
                      ],

                      if (ord.isCompleted) ...[
                        const SizedBox(height: 12),
                        Builder(
                          builder: (_) {
                            final rev = widget.shopVm.reviewForOrder(ord.orderCode);
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: NfColors.amber.withValues(alpha: 0.45),
                                ),
                              ),
                              child: rev != null
                                  ? Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.star_rounded,
                                              color: NfColors.amber,
                                              size: 20,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Ulasan Anda: ${'★' * rev.rating} (${rev.rating}/5)',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (rev.tags.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            rev.tags.join(' • '),
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              color: accent,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                        if (rev.comment.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            rev.comment,
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                        ],
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        const Icon(
                                          Icons.rate_review_outlined,
                                          color: NfColors.amber,
                                        ),
                                        const SizedBox(width: 10),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Puas dengan buahnya?',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              Text(
                                                'Beri rating agar tampil di halaman buah',
                                                style: TextStyle(fontSize: 11.2),
                                              ),
                                            ],
                                          ),
                                        ),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: NfColors.amber,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                          ),
                                          onPressed: () => _showReviewSheet(ord),
                                          child: const Text('Nilai'),
                                        ),
                                      ],
                                    ),
                            );
                          },
                        ),
                      ],

                      // 2. Foto Timbangan & Bukti
                      if (photos.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Foto Timbangan & Bukti',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 118,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: photos.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, i) {
                              final (label, url) = photos[i];
                              return NfPressScale(
                                onTap: () => _openLightbox(url, label),
                                child: SizedBox(
                                  width: 132,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        NfFruitImage(
                                          url: url,
                                          fit: BoxFit.cover,
                                          accentColor: solidAccent,
                                          loaderSize: 24,
                                        ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 5,
                                            ),
                                            color: Colors.black
                                                .withValues(alpha: 0.56),
                                            child: Text(
                                              label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                              ),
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
                        ),
                      ],

                      // 3. Rincian item & total
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rincian Belanja (${ord.itemCount} item)',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            for (final it in ord.lineItems)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${it.qtyLabel} × ${it.name}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (it.note.isNotEmpty)
                                            Text(
                                              it.note,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isDark
                                                    ? NfColors.mutedDark
                                                    : NfColors.mutedLight,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      formatRupiah(it.subtotal),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const Divider(height: 16),
                            _TotalRow(
                              label: 'Subtotal Produk',
                              value: formatRupiah(ord.total + ord.discountRp),
                              isDark: isDark,
                            ),
                            if (ord.discountRp > 0) ...[
                              const SizedBox(height: 4),
                              _TotalRow(
                                label: 'Diskon Voucher ${ord.voucherCode}',
                                value: '-${formatRupiah(ord.discountRp)}',
                                isDark: isDark,
                              ),
                            ],
                            if (ord.shippingFee > 0) ...[
                              const SizedBox(height: 4),
                              _TotalRow(
                                label: 'Ongkos Kirim',
                                value: formatRupiah(ord.shippingFee),
                                isDark: isDark,
                              ),
                            ],
                            if (ord.dpAmount > 0 && ord.dpAmount < ord.grandTotal) ...[
                              const SizedBox(height: 4),
                              _TotalRow(
                                label: 'DP Sudah Dibayar',
                                value: '-${formatRupiah(ord.dpAmount)}',
                                isDark: isDark,
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    ord.needsPayment
                                        ? 'Total Final'
                                        : 'Total (${ord.paymentMethod})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  formatRupiah(ord.grandTotal),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // 4. Live Chat Toko / Kasir (teks + foto!)
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chat Toko (${ord.orderChat.length})',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            if (ord.orderChat.isEmpty)
                              Text(
                                'Ada pertanyaan soal timbangan, kematangan buah, atau pengantaran? Kirim pesan atau foto langsung ke kasir.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              )
                            else
                              for (final m in ord.orderChat)
                                Align(
                                  alignment: m.isCustomer
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          MediaQuery.sizeOf(context).width *
                                              0.72,
                                    ),
                                    decoration: BoxDecoration(
                                      color: m.isCustomer
                                          ? solidAccent
                                          : (isDark
                                              ? NfColors.elevatedDark
                                              : const Color(0xFFF1F5F9)),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (!m.isCustomer)
                                          Text(
                                            m.name,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: accent,
                                            ),
                                          ),
                                        if (m.imageUrl.isNotEmpty) ...[
                                          GestureDetector(
                                            onTap: () => _openLightbox(
                                              m.imageUrl,
                                              'Foto Chat',
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 6,
                                                top: 2,
                                              ),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                child: SizedBox(
                                                  width: 170,
                                                  height: 130,
                                                  child: NfFruitImage(
                                                    url: m.imageUrl,
                                                    fit: BoxFit.cover,
                                                    loaderSize: 22,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                        Text(
                                          m.text,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: m.isCustomer
                                                ? Colors.white
                                                : (isDark
                                                    ? Colors.white
                                                    : NfColors.inkLight),
                                          ),
                                        ),
                                        if (m.at.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 3),
                                            child: Text(
                                              NfTime.formatTime(m.at),
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                color: m.isCustomer
                                                    ? Colors.white70
                                                    : (isDark
                                                        ? NfColors.mutedDark
                                                        : NfColors.mutedLight),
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
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
                  ),
                  child: ord.isDoneOrCancelled
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 15,
                                color: isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  ord.isCancelled
                                      ? 'Pesanan dibatalkan — chat ditutup. Hubungi WA toko bila perlu bantuan.'
                                      : 'Pesanan selesai — chat ditutup. Hubungi WA toko bila ada kendala.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Row(
                          children: [
                            IconButton(
                              tooltip: 'Kirim Foto',
                              onPressed:
                                  _sending ? null : () => _sendChatImage(ord),
                              icon: const Icon(Icons.photo_camera_outlined),
                            ),
                            Expanded(
                              child: TextField(
                                controller: _chatCtrl,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _sendChat(ord),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: 'Tulis pesan ke toko...',
                                  filled: true,
                                  fillColor: isDark
                                      ? NfColors.elevatedDark
                                      : NfColors.ivory,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(99),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 44,
                              height: 44,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: solidAccent,
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.zero,
                                  shape: const CircleBorder(),
                                ),
                                onPressed: _sending ? null : () => _sendChat(ord),
                                child: _sending
                                    ? const NfFruitMorphLoader(
                                        size: 20,
                                        strokeWidth: 1.8,
                                        color: Colors.white,
                                      )
                                    : const Icon(Icons.send_rounded, size: 19),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    required this.isDark,
  });

  final String label;
  final String value;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
