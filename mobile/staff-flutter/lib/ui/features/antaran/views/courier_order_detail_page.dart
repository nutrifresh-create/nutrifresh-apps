import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'staff_courier_nav_page.dart';

/// Halaman Detail Antaran Penuh (Peta Antar In-App, QRIS COD Mandiri/BRI Dinamis/Statis,
/// Multi-Tujuan, Foto Bukti Serah Terima, Live Chat + Foto, & Ambil Alih Kepala Toko).
class CourierOrderDetailPage extends StatefulWidget {
  const CourierOrderDetailPage({
    super.key,
    required this.orderId,
    required this.vm,
  });

  final String orderId;
  final StaffViewModel vm;

  static Future<void> open(
    BuildContext context, {
    required String orderId,
    required StaffViewModel vm,
  }) {
    return Navigator.of(context).push<void>(
      NfMotion.glideRoute<void>(
        CourierOrderDetailPage(orderId: orderId, vm: vm),
      ),
    );
  }

  @override
  State<CourierOrderDetailPage> createState() => _CourierOrderDetailPageState();
}

class _CourierOrderDetailPageState extends State<CourierOrderDetailPage> {
  final _picker = ImagePicker();
  final _chatCtrl = TextEditingController();
  Uint8List? _proofBytes;
  bool _busy = false;
  bool _sendingChat = false;

  @override
  void dispose() {
    _chatCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickProofPhoto(ImageSource source) async {
    if (source == ImageSource.camera) {
      final ok = await StaffPermissionHelper.ensureCamera(
        context,
        subtitle: 'Kamera dibutuhkan untuk memotret bukti serah terima barang ke pelanggan.',
      );
      if (!ok || !mounted) return;
    }
    try {
      final f = await _picker.pickImage(
        source: source,
        maxWidth: 720,
        imageQuality: 65,
      );
      if (f == null) return;
      final b = await f.readAsBytes();
      if (mounted) setState(() => _proofBytes = b);
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal mengambil foto: $e', isError: true);
    }
  }

  Future<void> _sendChat(CourierOrder ord, {Uint8List? img}) async {
    final txt = _chatCtrl.text.trim();
    if (txt.isEmpty && img == null) return;
    if (_sendingChat) return;
    setState(() => _sendingChat = true);
    try {
      await widget.vm.sendCourierChat(ord, message: txt, imageBytes: img);
      _chatCtrl.clear();
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal kirim pesan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sendingChat = false);
    }
  }

  Future<void> _pickAndSendChatPhoto(CourierOrder ord) async {
    final ok = await StaffPermissionHelper.ensureCamera(
      context,
      subtitle: 'Kamera dibutuhkan untuk mengambil foto kondisi pesanan / lokasi rumah pelanggan.',
    );
    if (!ok || !mounted) return;
    try {
      final f = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 720,
        imageQuality: 62,
      );
      if (f == null) return;
      final b = await f.readAsBytes();
      await _sendChat(ord, img: b);
    } catch (_) {}
  }

  void _openQrisModal(CourierOrder ord) {
    NfMotion.tap();
    final st = widget.vm.settings;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CourierQrisModal(
        order: ord,
        settings: st,
      ),
    );
  }

  Future<void> _openInAppMap(CourierOrder ord, {CourierDest? dest}) async {
    NfMotion.tap();
    final doneFromMap = await StaffCourierNavPage.open(
      context,
      order: ord,
      vm: widget.vm,
      targetDest: dest,
    );
    if (doneFromMap == true && mounted) {
      NfToast.show(context, 'Ambil foto bukti (opsional) lalu tekan Sudah Diterima.');
    }
  }

  Future<void> _runBusy(Future<void> Function() task, String okMsg) async {
    if (_busy) return;
    NfMotion.tap();
    setState(() => _busy = true);
    try {
      await task();
      if (mounted && okMsg.isNotEmpty) NfToast.show(context, okMsg);
    } catch (e) {
      if (mounted) NfToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.cardDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return AnimatedBuilder(
      animation: widget.vm,
      builder: (context, _) {
        final ord = widget.vm.findOrderById(widget.orderId);
        if (ord == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Detail Antaran')),
            body: const Center(child: Text('Data pesanan tidak ditemukan.')),
          );
        }

        final me = widget.vm.profile;
        final isMine = me != null && ord.isOwnedBy(me);
        final canLeadTakeover = widget.vm.isLeadOrOwner && ord.isOnDelivery && !isMine;
        final chatList = ord.chat.length > 10
            ? ord.chat.sublist(ord.chat.length - 10)
            : ord.chat;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Antaran #${ord.orderCode}',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
                Text(
                  '${ord.customerName}${ord.courierName.isNotEmpty ? ' • Kurir: ${ord.courierName}' : ''}',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(
                  child: _OrderStatusChip(order: ord),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
            children: [
              // 1. Peringatan VOID atau Kartu Pembayaran / COD + QRIS
              if (ord.isCancelledOrVoid)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: NfColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: NfColors.danger.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '❌ PESANAN DIBATALKAN / VOID',
                        style: TextStyle(
                          color: NfColors.danger,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (ord.voidReason.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('Alasan: ${ord.voidReason}', style: const TextStyle(fontSize: 12)),
                        ),
                      if (ord.voidedBy.isNotEmpty)
                        Text('Oleh: ${ord.voidedBy}', style: TextStyle(fontSize: 11.2, color: muted)),
                      if (ord.wasDeliveredBeforeVoid)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            '⚠️ Pesanan ini sempat diantar sebelum dibatalkan. Koordinasikan dengan kasir.',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: NfColors.danger),
                          ),
                        ),
                    ],
                  ),
                )
              else if (ord.isUnpaidCod)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF2B1C0B) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.payments_rounded, color: Color(0xFFD97706)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'TAGIH COD DI LOKASI',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                                Text(
                                  formatStaffRupiah(ord.codDueAmount),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                                if (ord.dpAmount > 0)
                                  Text(
                                    'Total ${formatStaffRupiah(ord.grandTotal)} − DP ${formatStaffRupiah(ord.dpAmount)}',
                                    style: TextStyle(fontSize: 11, color: muted),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: () => _openQrisModal(ord),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 19),
                        label: const Text(
                          'Tampilkan QRIS Nominal Pas',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: Color(0xFF15803D)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ord.paymentStatus.toLowerCase() == 'lunas'
                                  ? 'SUDAH LUNAS — Tidak Perlu Tagih Uang'
                                  : 'NON-TUNAI (${ord.paymentMethod})',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF15803D),
                              ),
                            ),
                            Text(
                              'Total: ${formatStaffRupiah(ord.grandTotal)}',
                              style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),

              // 2. KARTU ALAMAT, KONTAK & TOMBOL PETA ANTAR IN-APP!
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on_rounded, color: Color(0xFFDC2626), size: 20),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            ord.customerName +
                                (ord.institution.isNotEmpty ? ' • ${ord.institution}' : ''),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (ord.isParcel)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'PO PARSEL',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF0284C7)),
                            ),
                          ),
                      ],
                    ),
                    if (ord.deliveryDate.isNotEmpty || ord.deliveryTime.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Jadwal Kirim: ${ord.deliveryDate} ${ord.deliveryTime}'.trim(),
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0284C7)),
                      ),
                    ],
                    const SizedBox(height: 6),
                    if (ord.destinations.isEmpty)
                      Text(
                        ord.address.isNotEmpty ? ord.address : 'Alamat belum diisi.',
                        style: TextStyle(fontSize: 12.8, height: 1.4, color: muted),
                      )
                    else ...[
                      const Text(
                        'Daftar Tujuan Multi-Alamat:',
                        style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      for (final d in ord.destinations) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: d.delivered
                                ? const Color(0xFF16A34A).withValues(alpha: 0.08)
                                : (isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF6F8F5)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: hairline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Titik ${d.index + 1} (${d.qty}x)${d.recipientName.isNotEmpty ? ' • ${d.recipientName}' : ''}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                              ),
                              Text(d.address, style: TextStyle(fontSize: 11.5, color: muted)),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _openInAppMap(ord, dest: d),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 32),
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                    ),
                                    icon: const Icon(Icons.map_rounded, size: 15),
                                    label: const Text('Peta', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                                  ),
                                  const SizedBox(width: 8),
                                  if (d.delivered)
                                    const Chip(
                                      label: Text('Terkirim ✓', style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
                                      visualDensity: VisualDensity.compact,
                                    )
                                  else if (ord.isOnDelivery)
                                    FilledButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _runBusy(
                                                () => widget.vm.markMultiDestDelivered(
                                                  ord,
                                                  d.index,
                                                  proofBytes: _proofBytes,
                                                ),
                                                'Titik ${d.index + 1} ditandai terkirim!',
                                              ),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF0F766E),
                                        minimumSize: const Size(0, 32),
                                        padding: const EdgeInsets.symmetric(horizontal: 12),
                                      ),
                                      child: const Text('Tandai Terkirim', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    // Tombol Utama: Peta Navigasi Di Dalam Aplikasi (tanpa keluar ke GMaps!)
                    FilledButton.icon(
                      onPressed: () => _openInAppMap(ord),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      icon: const Icon(Icons.navigation_rounded, size: 19),
                      label: const Text(
                        'Buka Peta & Rute Antar Di Aplikasi',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (ord.customerPhone.isNotEmpty) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => nfOpenExternalUrl(context, 'tel:${ord.customerPhone}'),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                              ),
                              icon: const Icon(Icons.call_rounded, size: 16),
                              label: const Text('Telepon', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                final ph = normalizeWaPhoneId(ord.customerPhone);
                                final txt = Uri.encodeComponent(
                                  'Halo Kak ${ord.customerName}, saya kurir NutriFresh untuk pesanan #${ord.orderCode}.',
                                );
                                nfOpenExternalUrl(context, 'https://wa.me/$ph?text=$txt');
                              },
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                              ),
                              icon: const Icon(Icons.chat_rounded, size: 16),
                              label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 3. Rincian Pesanan & Foto Paket
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Rincian Pesanan', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    for (final it in ord.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${formatOrderItemQty(it.qty, it.unit)} × ${it.name}${it.note.isNotEmpty ? ' (${it.note})' : ''}',
                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              formatStaffRupiah(it.subtotal),
                              style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 16),
                    if (ord.shippingFee > 0)
                      _SummaryRow('Ongkos Kirim', formatStaffRupiah(ord.shippingFee), muted: muted),
                    if (ord.discountRp > 0)
                      _SummaryRow('Diskon / Voucher', '-${formatStaffRupiah(ord.discountRp)}', muted: muted),
                    _SummaryRow('Total Akhir', formatStaffRupiah(ord.grandTotal), bold: true),
                    if (ord.displayPhotoUrl.isNotEmpty || ord.deliveryProofUrl.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (ord.displayPhotoUrl.isNotEmpty)
                            Expanded(
                              child: _MiniPhotoTile(
                                url: ord.displayPhotoUrl,
                                label: 'Foto Paket / Timbang',
                              ),
                            ),
                          if (ord.displayPhotoUrl.isNotEmpty && ord.deliveryProofUrl.isNotEmpty)
                            const SizedBox(width: 8),
                          if (ord.deliveryProofUrl.isNotEmpty)
                            Expanded(
                              child: _MiniPhotoTile(
                                url: ord.deliveryProofUrl,
                                label: 'Bukti Serah Terima',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              if (ord.isWaitingCodDeposit) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Text(
                    '💰 Pesanan sudah terkirim! Silakan segera setorkan uang COD kepada Kasir di POS agar status berubah menjadi Lunas.',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF92400E)),
                  ),
                ),
              ],

              // 4. Obrolan Pesanan (Kurir <-> Pelanggan)
              if (!ord.isDone && !ord.isCancelledOrVoid) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Chat Pesanan (Pelanggan)',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      if (chatList.isEmpty)
                        Text('Belum ada chat pada pesanan ini.', style: TextStyle(fontSize: 11.8, color: muted))
                      else
                        for (final m in chatList)
                          Align(
                            alignment: m.isCourier ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                              constraints: const BoxConstraints(maxWidth: 280),
                              decoration: BoxDecoration(
                                color: m.isCourier
                                    ? const Color(0xFF0F766E)
                                    : (isDark ? Colors.white10 : const Color(0xFFF1F5F3)),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.name} • ${formatIsoTimeWib(m.at)}',
                                    style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w800,
                                      color: m.isCourier ? Colors.white70 : muted,
                                    ),
                                  ),
                                  if (m.imageUrl.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(m.imageUrl, height: 110, fit: BoxFit.cover),
                                    ),
                                  ],
                                  if (m.text.isNotEmpty)
                                    Text(
                                      m.text,
                                      style: TextStyle(
                                        fontSize: 12.2,
                                        color: m.isCourier ? Colors.white : null,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          IconButton(
                            onPressed: _sendingChat ? null : () => _pickAndSendChatPhoto(ord),
                            icon: const Icon(Icons.camera_alt_outlined, size: 20),
                            tooltip: 'Kirim Foto',
                          ),
                          Expanded(
                            child: TextField(
                              controller: _chatCtrl,
                              decoration: InputDecoration(
                                hintText: 'Ketik pesan ke pelanggan...',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(99)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            onPressed: _sendingChat ? null : () => _sendChat(ord),
                            style: IconButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                            icon: const Icon(Icons.send_rounded, size: 18, color: Colors.white),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          bottomNavigationBar: _buildStickyFooter(
            context,
            ord: ord,
            isMine: isMine,
            canLeadTakeover: canLeadTakeover,
            cardBg: cardBg,
            hairline: hairline,
          ),
        );
      },
    );
  }

  Widget? _buildStickyFooter(
    BuildContext context, {
    required CourierOrder ord,
    required bool isMine,
    required bool canLeadTakeover,
    required Color cardBg,
    required Color hairline,
  }) {
    if (ord.isDone || ord.isCancelledOrVoid || ord.isWaitingCodDeposit) return null;
    final bot = MediaQuery.paddingOf(context).bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + bot),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(top: BorderSide(color: hairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ord.orderStatus == 'Disetujui — Siap Kirim')
            const Text(
              '⏳ Menunggu serah terima paket dari Kasir POS.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
            )
          else if (ord.isOjolDelivery) ...[
            Text(
              '🛵 Diantar Ojol: ${ord.courierName.isNotEmpty ? ord.courierName : ord.ojolProvider}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
            ),
            if (ord.trackingUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => nfOpenExternalUrl(context, ord.trackingUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Buka Link Lacak Driver Ojol'),
              ),
            ],
          ] else if (ord.isReadyForPickup)
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _runBusy(
                        () => widget.vm.startDelivery(ord),
                        'Antaran dimulai! Live GPS aktif & pelanggan diberi tahu.',
                      ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF6D28D9),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Icons.two_wheeler_rounded),
              label: const Text(
                'Ambil & Mulai Antar Sekarang',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            )
          else if (ord.isOnDelivery && isMine) ...[
            Row(
              children: [
                if (_proofBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(_proofBytes!, width: 42, height: 42, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _pickProofPhoto(ImageSource.camera),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 16),
                    label: Text(
                      _proofBytes != null ? 'Ganti Foto Bukti' : 'Foto Bukti (Opsional)',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  onPressed: _busy ? null : () => _pickProofPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  tooltip: 'Pilih dari Galeri',
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _runBusy(
                            () => widget.vm.pingCourierArrived(ord),
                            'Notif "Kurir Sudah Sampai" terkirim ke pelanggan!',
                          ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('📍 Sampai', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _runBusy(
                        () => widget.vm.markOrderDelivered(ord, proofBytes: _proofBytes),
                        ord.isUnpaidCod
                            ? 'Terkirim! Silakan setor uang COD ke kasir.'
                            : 'Pesanan selesai & terkirim!',
                      ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF15803D),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(
                ord.isUnpaidCod
                    ? 'Sudah Diterima & Uang COD Diterima'
                    : 'Sudah Diterima Pembeli',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ] else if (ord.isOnDelivery && !isMine) ...[
            Text(
              '🛵 Sedang diantar oleh ${ord.courierName}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            if (canLeadTakeover) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _runBusy(
                          () => widget.vm.startDelivery(ord),
                          'Antaran berhasil diambil alih.',
                        ),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text(
                  'Ambil Alih Antaran (Kepala Toko)',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _CourierQrisModal extends StatefulWidget {
  const _CourierQrisModal({required this.order, required this.settings});
  final CourierOrder order;
  final StaffStoreSettings settings;

  @override
  State<_CourierQrisModal> createState() => _CourierQrisModalState();
}

class _CourierQrisModalState extends State<_CourierQrisModal> {
  late String _bank = widget.settings.qrisActiveBank == 'bri' ? 'bri' : 'mandiri';
  bool _staticMode = false;

  String get _basePayload {
    if (_bank == 'bri') {
      return widget.settings.qrisBriPayload.isNotEmpty
          ? widget.settings.qrisBriPayload
          : QrisEngine.defaultBriPayload;
    }
    if (widget.settings.qrisMandiriPayload.isNotEmpty) {
      return widget.settings.qrisMandiriPayload;
    }
    if (widget.settings.qrisPayload.isNotEmpty) {
      return widget.settings.qrisPayload;
    }
    return QrisEngine.defaultMandiriPayload;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amount = widget.order.codDueAmount;
    final payload = _staticMode
        ? _basePayload
        : QrisEngine.buildDynamicPayload(_basePayload, amount);

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: isDark ? NfColors.cardDark : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'QRIS Pembayaran NutriFresh',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
          ),
          Text(
            _staticMode
                ? 'Mode Statis (Pembeli ketik nominal manual)'
                : 'Nominal Otomatis: ${formatStaffRupiah(amount)}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F766E),
            ),
          ),
          const SizedBox(height: 12),
          // Bank Switcher (Mandiri | BRI) — memperbaiki bug web/staff.html!
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              StaffPillChip(
                label: 'QRIS Mandiri',
                selected: _bank == 'mandiri',
                color: const Color(0xFF0F766E),
                icon: Icons.qr_code_2_rounded,
                onTap: () => setState(() => _bank = 'mandiri'),
              ),
              const SizedBox(width: 8),
              StaffPillChip(
                label: 'QRIS BRI',
                selected: _bank == 'bri',
                color: const Color(0xFF0284C7),
                icon: Icons.qr_code_2_rounded,
                onTap: () => setState(() => _bank = 'bri'),
              ),
            ],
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
              size: 225,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => setState(() => _staticMode = !_staticMode),
            icon: const Icon(Icons.tune_rounded, size: 17),
            label: Text(
              _staticMode
                  ? 'Mode: Statis (Manual) — Ketuk ke Dinamis'
                  : 'Mode: Dinamis (Nominal Pas) — Ketuk ke Statis',
              style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Tutup QRIS', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderStatusChip extends StatelessWidget {
  const _OrderStatusChip({required this.order});
  final CourierOrder order;

  @override
  Widget build(BuildContext context) {
    final Color c = order.isCancelledOrVoid
        ? NfColors.danger
        : (order.isOnDelivery
            ? const Color(0xFF0284C7)
            : (order.isReadyForPickup
                ? const Color(0xFF6D28D9)
                : (order.isWaitingCodDeposit
                    ? const Color(0xFFD97706)
                    : const Color(0xFF15803D))));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        order.orderStatus,
        style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w900, color: c),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.val, {this.bold = false, this.muted});
  final String label;
  final String val;
  final bool bold;
  final Color? muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 13.5 : 12,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                color: bold ? null : muted,
              ),
            ),
          ),
          Text(
            val,
            style: TextStyle(
              fontSize: bold ? 14.5 : 12.2,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              color: bold ? const Color(0xFF0F766E) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniPhotoTile extends StatelessWidget {
  const _MiniPhotoTile({required this.url, required this.label});
  final String url;
  final String label;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        showDialog<void>(
          context: context,
          barrierColor: Colors.black87,
          builder: (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            child: InteractiveViewer(child: Image.network(url)),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(url, height: 90, width: double.infinity, fit: BoxFit.cover),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
