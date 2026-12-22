import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// 1. Modal Pratinjau Foto Bukti Bayar / Foto Timbang / Bukti Antar (Zoomable + Verifikasi / Tolak).
class PosProofPreviewSheet extends StatefulWidget {
  const PosProofPreviewSheet({
    super.key,
    required this.title,
    required this.imageUrl,
    this.order,
    this.vm,
    this.showVerifyActions = false,
  });

  final String title;
  final String imageUrl;
  final PosOnlineOrder? order;
  final PosViewModel? vm;
  final bool showVerifyActions;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String imageUrl,
    PosOnlineOrder? order,
    PosViewModel? vm,
    bool showVerifyActions = false,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosProofPreviewSheet(
        title: title,
        imageUrl: imageUrl,
        order: order,
        vm: vm,
        showVerifyActions: showVerifyActions,
      ),
    );
  }

  @override
  State<PosProofPreviewSheet> createState() => _PosProofPreviewSheetState();
}

class _PosProofPreviewSheetState extends State<PosProofPreviewSheet> {
  bool _busy = false;

  Future<void> _verify() async {
    final vm = widget.vm;
    final ord = widget.order;
    if (vm == null || ord == null || _busy) return;
    setState(() => _busy = true);
    try {
      await vm.verifyPaymentProof(ord);
      if (!mounted) return;
      NfMotion.success();
      PosToast.show(context, 'Pembayaran #${ord.orderCode} diverifikasi LUNAS!');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
  }

  Future<void> _reject() async {
    final vm = widget.vm;
    final ord = widget.order;
    if (vm == null || ord == null || _busy) return;
    final reason = await showPosInputSheet(
      context,
      title: 'Tolak Bukti Pembayaran?',
      subtitle: 'Alasan penolakan otomatis dikirim ke chat pelanggan',
      labelText: 'Alasan penolakan',
      initialValue: 'Nominal atau bukti transfer belum terbaca, mohon unggah ulang bukti yang jelas.',
      confirmLabel: 'Tolak Bukti',
      icon: Icons.cancel_rounded,
      color: NfColors.danger,
      maxLines: 3,
      requiredValue: true,
    );
    if (reason == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await vm.rejectPaymentProof(ord, reason);
      if (!mounted) return;
      PosToast.show(context, 'Bukti ditolak & alasan sudah dikirim ke pelanggan.', isWarning: true);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      minChildSize: 0.50,
      builder: (_, __) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: PosSectionHeader(
                        title: widget.title,
                        subtitle: widget.order != null
                            ? '#${widget.order!.orderCode} • ${formatRupiah(widget.order!.grandTotal)}'
                            : null,
                        color: const Color(0xFF4F46E5),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Container(
              color: Colors.black,
              width: double.infinity,
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Center(
                  child: Image.network(
                    widget.imageUrl,
                    fit: BoxFit.contain,
                    loadingBuilder: (_, child, prog) => prog == null
                        ? child
                        : const NfFruitMorphLoader(
                            size: 36,
                            color: Color(0xFF34D399),
                            labelColor: Colors.white70,
                            label: 'Memuat foto...',
                          ),
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Foto tidak dapat dimuat.',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.showVerifyActions && widget.order != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _reject,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NfColors.danger,
                          side: BorderSide(color: NfColors.danger.withValues(alpha: 0.5)),
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Tolak Bukti', style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: PosGradientButton(
                        label: 'Verifikasi Lunas',
                        icon: Icons.verified_rounded,
                        colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                        height: 48,
                        loading: _busy,
                        onTap: _verify,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 2. Modal Kirim / Ganti Kurir (Kurir Internal NutriFresh vs Ojol Maxim/Grab/GoSend/Lalamove).
class PosDispatchDeliverySheet extends StatefulWidget {
  const PosDispatchDeliverySheet({
    super.key,
    required this.vm,
    required this.order,
    this.po,
    this.isReassign = false,
  });

  final PosViewModel vm;
  final PosOnlineOrder order;
  final PosParcelOrder? po;
  final bool isReassign;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosOnlineOrder order,
    PosParcelOrder? po,
    bool isReassign = false,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosDispatchDeliverySheet(
        vm: vm,
        order: order,
        po: po,
        isReassign: isReassign,
      ),
    );
  }

  @override
  State<PosDispatchDeliverySheet> createState() => _PosDispatchDeliverySheetState();
}

class _PosDispatchDeliverySheetState extends State<PosDispatchDeliverySheet> {
  String _channel = 'staff'; // 'staff' | 'ojol'
  PosEmployee? _selectedStaff; // null = broadcast semua kurir cabang
  String _ojolProvider = 'Maxim';
  final _driverCtrl = TextEditingController();
  final _trackCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.order.deliveryChannel == 'ojol') {
      _channel = 'ojol';
      if (widget.order.ojolProvider.isNotEmpty) {
        _ojolProvider = widget.order.ojolProvider;
      }
      _trackCtrl.text = widget.order.trackingUrl;
    }
  }

  @override
  void dispose() {
    _driverCtrl.dispose();
    _trackCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.vm.dispatchOrderToDelivery(
        ord: widget.order,
        po: widget.po,
        channel: _channel,
        courierName: _selectedStaff?.name ?? 'Kurir NutriFresh',
        courierEmail: _selectedStaff?.email ?? '',
        ojolProvider: _ojolProvider,
        driverNote: _driverCtrl.text.trim(),
        trackingUrl: _trackCtrl.text.trim(),
      );
      if (!mounted) return;
      NfMotion.success();
      PosToast.show(
        context,
        _channel == 'ojol'
            ? 'Pesanan dikirim via $_ojolProvider & pelanggan dikabari!'
            : (_selectedStaff != null
                ? 'Tugas antar dikirim ke ${_selectedStaff!.name}!'
                : 'Pesanan siap diambil oleh Kurir Internal cabang!'),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final staffList = widget.vm.employees.where((e) => !e.isDummyTerminalAccount).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.92,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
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
                PosSectionHeader(
                  title: widget.isReassign ? 'Ganti Kurir Pengantar' : 'Kirim ke Kurir / Ojol',
                  subtitle: '#${widget.order.orderCode} • ${widget.order.customerName}',
                  color: const Color(0xFF4F46E5),
                ),
                const SizedBox(height: 12),
                NfSlidingSegment(
                  options: const ['staff', 'ojol'],
                  labels: const ['Kurir Internal', 'Ojol (Maxim/Grab/GoSend)'],
                  selected: _channel,
                  accentColor: const Color(0xFF4F46E5),
                  onSelect: (v) => setState(() => _channel = v),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(18, 14, 18, bottom + 18),
              children: [
                if (_channel == 'staff') ...[
                  Text(
                    'Pilih kurir spesifik atau biarkan "Semua Kurir Cabang" agar notifikasi masuk ke seluruh aplikasi Staff.',
                    style: TextStyle(fontSize: 11.8, color: muted, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  PosCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        ListTile(
                          leading: PosSquircleIcon(
                            icon: Icons.groups_rounded,
                            color: _selectedStaff == null ? const Color(0xFF15803D) : const Color(0xFF4F46E5),
                            size: 38,
                            iconSize: 19,
                          ),
                          title: const Text(
                            'Semua Kurir Cabang (Siapa Cepat Ambil)',
                            style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text('Notifikasi masuk ke seluruh tim cabang', style: TextStyle(fontSize: 11, color: muted)),
                          trailing: _selectedStaff == null
                              ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D))
                              : null,
                          onTap: () => setState(() => _selectedStaff = null),
                        ),
                        for (final emp in staffList) ...[
                          const Divider(height: 1, indent: 60),
                          ListTile(
                            leading: PosSquircleIcon(
                              icon: Icons.two_wheeler_rounded,
                              color: _selectedStaff?.id == emp.id ? const Color(0xFF15803D) : const Color(0xFF0284C7),
                              size: 38,
                              iconSize: 19,
                            ),
                            title: Text(emp.name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800)),
                            subtitle: Text(emp.role, style: TextStyle(fontSize: 11, color: muted)),
                            trailing: _selectedStaff?.id == emp.id
                                ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D))
                                : null,
                            onTap: () => setState(() => _selectedStaff = emp),
                          ),
                        ],
                      ],
                    ),
                  ),
                ] else ...[
                  Text(
                    'Pilih Layanan Ojek Online',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in const ['Maxim', 'GrabExpress', 'GoSend', 'Lalamove'])
                        PosPillChip(
                          label: p,
                          icon: Icons.delivery_dining_rounded,
                          selected: _ojolProvider == p,
                          color: const Color(0xFFEA580C),
                          compact: true,
                          onTap: () => setState(() => _ojolProvider = p),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _driverCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Driver / Plat Nomor (opsional)',
                      prefixIcon: Icon(Icons.badge_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _trackCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Link Live Tracking Ojol (opsional)',
                      prefixIcon: Icon(Icons.link_rounded, size: 20),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: PosGradientButton(
                label: _channel == 'ojol'
                    ? 'Kirim via $_ojolProvider'
                    : 'Lepas ke Kurir Internal',
                icon: Icons.send_rounded,
                colors: const [Color(0xFF4F46E5), Color(0xFF0F766E)],
                height: 50,
                loading: _saving,
                onTap: _submit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 3. Modal Live Chat Pesanan Online & PO Parsel (Teks + Foto + Push Notifikasi).
class PosOrderChatSheet extends StatefulWidget {
  const PosOrderChatSheet({
    super.key,
    required this.vm,
    required this.orderId,
  });

  final PosViewModel vm;
  final String orderId;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required String orderId,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosOrderChatSheet(vm: vm, orderId: orderId),
    );
  }

  @override
  State<PosOrderChatSheet> createState() => _PosOrderChatSheetState();
}

class _PosOrderChatSheetState extends State<PosOrderChatSheet> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _picker = ImagePicker();
  bool _sending = false;

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _send({Uint8List? photoBytes}) async {
    final ord = firstOrNullOf(
      widget.vm.onlineOrders.where((o) => o.id == widget.orderId),
    );
    if (ord == null || _sending) return;
    final txt = _msgCtrl.text.trim();
    if (txt.isEmpty && photoBytes == null) return;

    setState(() => _sending = true);
    try {
      await widget.vm.sendOrderChat(ord, message: txt, photoBytes: photoBytes);
      _msgCtrl.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) {
        PosToast.show(context, 'Gagal mengirim pesan: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendPhoto(ImageSource src) async {
    final f = await _picker.pickImage(source: src, maxWidth: 760, imageQuality: 72);
    if (f == null) return;
    final b = await f.readAsBytes();
    await _send(photoBytes: b);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return AnimatedBuilder(
      animation: widget.vm,
      builder: (_, __) {
        final ord = firstOrNullOf(
          widget.vm.onlineOrders.where((o) => o.id == widget.orderId),
        );
        final msgs = ord?.orderChat ?? const <PosOrderChatMessage>[];

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
          maxChildSize: 0.94,
          minChildSize: 0.50,
          builder: (_, __) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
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
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: PosSectionHeader(
                            title: 'Chat ${ord?.customerName ?? 'Pelanggan'}',
                            subtitle: ord != null ? '#${ord.orderCode} • ${ord.orderStatus}' : null,
                            color: const Color(0xFF4F46E5),
                          ),
                        ),
                        IconButton(
                          onPressed: () => widget.vm.refreshOrdersOnly(),
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: msgs.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: PosEmptyCard(
                            icon: Icons.chat_bubble_outline_rounded,
                            title: 'Belum ada chat pada pesanan ini',
                            subtitle: 'Kirim pesan teks atau foto timbang buah langsung ke aplikasi pelanggan.',
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        itemCount: msgs.length,
                        itemBuilder: (_, i) {
                          final m = msgs[i];
                          final mine = m.isFromStore;
                          return Align(
                            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                              ),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: mine
                                    ? const Color(0xFF0F766E)
                                    : (isDark ? NfColors.cardDark : const Color(0xFFF1F5F2)),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(mine ? 16 : 4),
                                  bottomRight: Radius.circular(mine ? 4 : 16),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.sender,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: mine ? const Color(0xFFBBF7D0) : const Color(0xFF4F46E5),
                                    ),
                                  ),
                                  if (m.imageUrl.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    GestureDetector(
                                      onTap: () => PosProofPreviewSheet.show(
                                        context,
                                        title: 'Foto Chat • ${m.sender}',
                                        imageUrl: m.imageUrl,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          m.imageUrl,
                                          height: 150,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (m.text.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      m.text,
                                      style: TextStyle(
                                        fontSize: 12.6,
                                        height: 1.35,
                                        color: mine
                                            ? Colors.white
                                            : (isDark ? NfColors.inkDark : NfColors.inkLight),
                                      ),
                                    ),
                                  ],
                                  if (m.at.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      NfTime.formatTime(m.at),
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        color: mine ? Colors.white70 : muted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(12, 8, 12, bottom + 12),
                decoration: BoxDecoration(
                  color: isDark ? NfColors.surfaceDark : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _sending ? null : () => _sendPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_rounded, color: Color(0xFF0F766E)),
                        tooltip: 'Kirim Foto Kamera',
                      ),
                      IconButton(
                        onPressed: _sending ? null : () => _sendPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_rounded, color: Color(0xFF0284C7)),
                        tooltip: 'Kirim Foto Galeri',
                      ),
                      Expanded(
                        child: TextField(
                          controller: _msgCtrl,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Tulis pesan ke pelanggan...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: _sending ? null : () => _send(),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          shape: const CircleBorder(),
                          padding: const EdgeInsets.all(12),
                        ),
                        child: _sending
                            ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8, color: Colors.white)
                            : const Icon(Icons.send_rounded, size: 18),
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

/// 4. Modal Buat & Ubah PO Parsel langsung dari Tab Pesanan POS (WA Auto-Parser, Paket Cepat & Multi-Tujuan).
class PosCreatePoSheet extends StatefulWidget {
  const PosCreatePoSheet({super.key, required this.vm, this.existingPo});
  final PosViewModel vm;
  final PosParcelOrder? existingPo;

  static Future<void> show(
    BuildContext context,
    PosViewModel vm, {
    PosParcelOrder? existingPo,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosCreatePoSheet(vm: vm, existingPo: existingPo),
    );
  }

  @override
  State<PosCreatePoSheet> createState() => _PosCreatePoSheetState();
}

class _PoItemDraft {
  _PoItemDraft({
    String title = 'Parsel Buah Segar Medium',
    int qty = 1,
    int price = 150000,
    String card = '',
  })  : titleCtrl = TextEditingController(text: title),
        qtyCtrl = TextEditingController(text: '$qty'),
        priceCtrl = TextEditingController(text: formatIntThousands(price)),
        cardCtrl = TextEditingController(text: card);

  final TextEditingController titleCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController cardCtrl;

  int get qty => parseFormattedInt(qtyCtrl.text);
  int get price => parseFormattedInt(priceCtrl.text);
  int get subtotal => qty * price;

  void dispose() {
    titleCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
    cardCtrl.dispose();
  }
}

class _PoDestDraft {
  _PoDestDraft({
    String recipient = '',
    String address = '',
    int qty = 1,
    this.delivered = false,
  })  : recipientCtrl = TextEditingController(text: recipient),
        addrCtrl = TextEditingController(text: address),
        qtyCtrl = TextEditingController(text: '$qty');

  final TextEditingController recipientCtrl;
  final TextEditingController addrCtrl;
  final TextEditingController qtyCtrl;
  final bool delivered;

  void dispose() {
    recipientCtrl.dispose();
    addrCtrl.dispose();
    qtyCtrl.dispose();
  }
}

class _PosCreatePoSheetState extends State<PosCreatePoSheet> {
  final _waPasteCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _instCtrl = TextEditingController();
  final _dpCtrl = TextEditingController();

  final List<_PoItemDraft> _itemDrafts = [];
  final List<_PoDestDraft> _destDrafts = [];

  DateTime _delivDate = DateTime.now().add(const Duration(days: 1));
  String _delivTime = '09:00';
  String _delivMode = 'Diantar';
  String _payStatus = 'Belum Bayar';
  int _repeatDays = 1;
  bool _saving = false;

  bool get _isEdit => widget.existingPo != null;

  static const _quickPackages = [
    (title: 'Parsel Buah 150rb', price: 150000),
    (title: 'Parsel Buah 200rb', price: 200000),
    (title: 'Parsel Buah 300rb', price: 300000),
    (title: 'Parsel Buah 500rb', price: 500000),
    (title: 'Hampers Premium 750rb', price: 750000),
  ];

  static const _quickAddons = [
    '+ Pita & Kartu',
    '+ Balon',
    '+ Boneka',
    '+ Coklat',
  ];

  @override
  void initState() {
    super.initState();
    final ex = widget.existingPo;
    if (ex != null) {
      _nameCtrl.text = ex.customerName;
      _phoneCtrl.text = ex.customerPhone;
      _instCtrl.text = ex.institution;
      final parsedDt = DateTime.tryParse(ex.deliveryDate);
      if (parsedDt != null) _delivDate = parsedDt;
      if (ex.deliveryTime.trim().isNotEmpty) _delivTime = ex.deliveryTime.trim();
      _delivMode = ex.hasDelivery ? 'Diantar' : 'Diambil';
      _payStatus = ex.paymentStatus.isEmpty ? 'Belum Bayar' : ex.paymentStatus;
      if (ex.dpAmount > 0) _dpCtrl.text = formatIntThousands(ex.dpAmount);
      if (ex.items.isNotEmpty) {
        for (final it in ex.items) {
          _itemDrafts.add(_PoItemDraft(
            title: it.title,
            qty: it.qty,
            price: it.unitPrice,
            card: it.cardMessage,
          ));
        }
        final firstDests = ex.items.first.destinations;
        for (final d in firstDests) {
          if (d.address.toUpperCase() == 'DIAMBIL DI TOKO') continue;
          _destDrafts.add(_PoDestDraft(
            recipient: d.recipientName,
            address: d.address,
            qty: d.qty,
            delivered: d.delivered,
          ));
        }
      }
    }
    if (_itemDrafts.isEmpty) _itemDrafts.add(_PoItemDraft());
    if (_destDrafts.isEmpty) _destDrafts.add(_PoDestDraft());
  }

  @override
  void dispose() {
    _waPasteCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    _dpCtrl.dispose();
    for (final it in _itemDrafts) {
      it.dispose();
    }
    for (final d in _destDrafts) {
      d.dispose();
    }
    super.dispose();
  }

  /// Auto-Parser teks chat WhatsApp pelanggan -> langsung isi Nama, WA, Instansi,
  /// Tanggal, Jam, Qty, Harga, Alamat & Ucapan secara otomatis!
  void _parseFromWaText() {
    final raw = _waPasteCtrl.text.trim();
    if (raw.isEmpty) {
      PosToast.show(context, 'Tempel teks chat WhatsApp terlebih dahulu.', isWarning: true);
      return;
    }
    final lines = raw.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final lowerAll = raw.toLowerCase();

    // 1. Nomor WA
    final phoneM = RegExp(r'(\+?62|0)8[\d\s\-]{8,14}').firstMatch(raw);
    if (phoneM != null) {
      _phoneCtrl.text = phoneM.group(0)!.replaceAll(RegExp(r'[^\d+]'), '');
    }

    // 2. Jam kirim
    final timeM = RegExp(r'(?:jam|pukul)?\s*(\d{1,2})[:.](\d{2})').firstMatch(lowerAll);
    if (timeM != null) {
      final hh = (int.tryParse(timeM.group(1)!) ?? 9).clamp(0, 23);
      final mm = (int.tryParse(timeM.group(2)!) ?? 0).clamp(0, 59);
      _delivTime = '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
    } else {
      final hourOnly = RegExp(r'(?:jam|pukul)\s*(\d{1,2})\b').firstMatch(lowerAll);
      if (hourOnly != null) {
        final hh = (int.tryParse(hourOnly.group(1)!) ?? 9).clamp(0, 23);
        _delivTime = '${hh.toString().padLeft(2, '0')}:00';
      }
    }

    // 3. Tanggal kirim (hari ini / besok / lusa / dd-mm)
    final now = DateTime.now();
    if (lowerAll.contains('hari ini')) {
      _delivDate = now;
    } else if (lowerAll.contains('lusa')) {
      _delivDate = now.add(const Duration(days: 2));
    } else if (lowerAll.contains('besok')) {
      _delivDate = now.add(const Duration(days: 1));
    } else {
      final dm = RegExp(r'\b(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{2,4}))?\b').firstMatch(raw);
      if (dm != null) {
        final d = int.tryParse(dm.group(1)!) ?? now.day;
        final m = int.tryParse(dm.group(2)!) ?? now.month;
        final yRaw = dm.group(3);
        final y = yRaw != null ? (yRaw.length == 2 ? 2000 + (int.tryParse(yRaw) ?? 26) : (int.tryParse(yRaw) ?? now.year)) : now.year;
        _delivDate = DateTime(y, m.clamp(1, 12), d.clamp(1, 31));
      }
    }

    // 4. Mode kirim
    if (lowerAll.contains('ambil') && !lowerAll.contains('antar')) {
      _delivMode = 'Diambil';
    } else if (lowerAll.contains('antar') || lowerAll.contains('kirim')) {
      _delivMode = 'Diantar';
    }

    // 5. Harga & Qty pada item pertama
    final priceM = RegExp(r'(?:rp\.?\s*)?(\d{2,4})\s*(k|rb|ribu)\b', caseSensitive: false).firstMatch(raw);
    if (priceM != null) {
      final pVal = (int.tryParse(priceM.group(1)!) ?? 150) * 1000;
      _itemDrafts.first.priceCtrl.text = formatIntThousands(pVal);
    }
    final qtyM = RegExp(r'\b(\d{1,3})\s*(?:pcs|paket|box|parsel|parcel|keranjang|buah|x)\b', caseSensitive: false).firstMatch(raw);
    if (qtyM != null) {
      _itemDrafts.first.qtyCtrl.text = qtyM.group(1)!;
    }

    // 6. Baris berlabel (Nama, Instansi, Alamat, Ucapan, Paket)
    for (final line in lines) {
      final parts = line.split(':');
      if (parts.length < 2) continue;
      final key = parts.first.trim().toLowerCase();
      final val = parts.sublist(1).join(':').trim();
      if (val.isEmpty) continue;
      if (key.contains('nama') || key.contains('pemesan') || key.contains('dari')) {
        if (_nameCtrl.text.isEmpty) _nameCtrl.text = val;
      } else if (key.contains('instansi') || key.contains('kantor') || key.contains('pt') || key.contains('perusahaan')) {
        _instCtrl.text = val;
      } else if (key.contains('alamat') || key.contains('tujuan') || key.contains('kirim ke')) {
        _destDrafts.first.addrCtrl.text = val;
      } else if (key.contains('ucapan') || key.contains('kartu')) {
        _itemDrafts.first.cardCtrl.text = val;
      } else if (key.contains('paket') || key.contains('parsel') || key.contains('pesanan')) {
        _itemDrafts.first.titleCtrl.text = val;
      }
    }
    if (_nameCtrl.text.isEmpty && lines.isNotEmpty) {
      _nameCtrl.text = lines.first.replaceFirst(RegExp(r'^(halo|assalamualaikum|kak|min)[,\s]*', caseSensitive: false), '').trim();
    }

    setState(() {});
    NfMotion.success();
    PosToast.show(context, 'Data chat WA berhasil diisi otomatis — cek kembali sebelum simpan!');
  }

  int get _grandTotal => _itemDrafts.fold<int>(0, (sum, it) => sum + it.subtotal);

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      PosToast.show(context, 'Nama pemesan wajib diisi.', isWarning: true);
      return;
    }
    final builtItems = <PosParcelOrderItem>[];
    final dests = _delivMode == 'Diambil'
        ? [
            PosParcelDestination(
              recipientName: name,
              recipientPhone: normalizePhoneId(_phoneCtrl.text),
              address: 'DIAMBIL DI TOKO',
              qty: 1,
            ),
          ]
        : _destDrafts
            .where((d) => d.addrCtrl.text.trim().isNotEmpty || d.recipientCtrl.text.trim().isNotEmpty)
            .map((d) => PosParcelDestination(
                  recipientName: d.recipientCtrl.text.trim().isEmpty ? name : d.recipientCtrl.text.trim(),
                  recipientPhone: normalizePhoneId(_phoneCtrl.text),
                  address: d.addrCtrl.text.trim(),
                  qty: parseFormattedInt(d.qtyCtrl.text, 1).clamp(1, 999),
                  delivered: d.delivered,
                ))
            .toList();

    for (final d in _itemDrafts) {
      final t = d.titleCtrl.text.trim();
      if (t.isEmpty || d.qty <= 0 || d.price <= 0) {
        PosToast.show(context, 'Lengkapi nama paket, qty (>0) & harga tiap item.', isWarning: true);
        return;
      }
      builtItems.add(PosParcelOrderItem(
        title: t,
        qty: d.qty,
        unitPrice: d.price,
        subtotal: d.subtotal,
        deliveryMode: _delivMode,
        cardMessage: d.cardCtrl.text.trim(),
        destinations: dests.isNotEmpty
            ? dests
            : [
                PosParcelDestination(
                  recipientName: name,
                  recipientPhone: normalizePhoneId(_phoneCtrl.text),
                  address: _delivMode == 'Diambil' ? 'DIAMBIL DI TOKO' : '',
                  qty: d.qty,
                  cardMessage: d.cardCtrl.text.trim(),
                ),
              ],
      ));
    }

    setState(() => _saving = true);
    try {
      final dp = parseFormattedInt(_dpCtrl.text);
      if (_isEdit) {
        await widget.vm.updateParcelPo(
          existing: widget.existingPo!,
          customerName: name,
          customerPhone: _phoneCtrl.text.trim(),
          institution: _instCtrl.text.trim(),
          deliveryDate: todayStrWib(_delivDate),
          deliveryTime: _delivTime,
          items: builtItems,
          paymentStatus: _payStatus,
          dpAmount: dp,
        );
        if (!mounted) return;
        NfMotion.success();
        PosToast.show(context, 'Perubahan PO #${widget.existingPo!.orderCode} berhasil disimpan!');
        Navigator.of(context).pop();
      } else {
        final created = await widget.vm.createParcelPoAdvanced(
          customerName: name,
          customerPhone: _phoneCtrl.text.trim(),
          institution: _instCtrl.text.trim(),
          firstDeliveryDate: _delivDate,
          deliveryTime: _delivTime,
          items: builtItems,
          paymentStatus: _payStatus,
          dpAmount: dp,
          repeatDays: _repeatDays,
        );
        if (!mounted) return;
        NfMotion.success();
        PosToast.show(
          context,
          created.length > 1
              ? '${created.length} jadwal PO Parsel berturut-turut a.n $name dicatat!'
              : 'PO Parsel a.n $name berhasil dicatat!',
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final total = _grandTotal;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.58,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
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
                PosSectionHeader(
                  title: _isEdit
                      ? 'Ubah PO Parsel #${widget.existingPo!.orderCode}'
                      : 'Catat PO Parsel (Multi-Item & WA Parser)',
                  subtitle: 'Total Estimasi: ${formatRupiah(total)}${!_isEdit && _repeatDays > 1 ? ' × $_repeatDays hari' : ''}',
                  color: const Color(0xFF7C3AED),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 18),
              children: [
                // 1. WA CHAT AUTO-PARSER
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  tintColor: isDark
                      ? Color.lerp(NfColors.cardDark, const Color(0xFF15803D), 0.16)
                      : Color.lerp(Colors.white, const Color(0xFF15803D), 0.06),
                  borderColor: const Color(0xFF15803D).withValues(alpha: 0.25),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.auto_fix_high_rounded, size: 17, color: Color(0xFF15803D)),
                          SizedBox(width: 6),
                          Text(
                            'Tempel Chat WA -> Isi Otomatis',
                            style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: Color(0xFF15803D)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _waPasteCtrl,
                        maxLines: 3,
                        style: const TextStyle(fontSize: 11.8),
                        decoration: const InputDecoration(
                          hintText: 'Contoh:\nNama: Bu Rina\nWA: 0812...\nPaket: 3 parsel 200rb besok jam 09:00\nAlamat: Jl. Gatot Subroto...',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: _parseFromWaText,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: const Text('Isi Otomatis dari WA', style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 2. DATA PEMESAN & JADWAL
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Pemesan *', isDense: true),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'No. WhatsApp', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _instCtrl,
                        decoration: const InputDecoration(labelText: 'Instansi / PT (opsional)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _delivDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) setState(() => _delivDate = picked);
                        },
                        icon: const Icon(Icons.event_rounded, size: 17),
                        label: Text(formatShortDateId(_delivDate), style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final t = await showTimePicker(
                            context: context,
                            initialTime: const TimeOfDay(hour: 9, minute: 0),
                          );
                          if (t != null) {
                            setState(() {
                              _delivTime =
                                  '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
                            });
                          }
                        },
                        icon: const Icon(Icons.schedule_rounded, size: 17),
                        label: Text('$_delivTime WIB', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
                if (!_isEdit) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('Ulangi Jadwal:', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted)),
                      const SizedBox(width: 8),
                      for (final d in const [1, 2, 3, 5]) ...[
                        PosPillChip(
                          label: d == 1 ? '1 Hari' : '$d Hari',
                          selected: _repeatDays == d,
                          color: const Color(0xFF7C3AED),
                          compact: true,
                          onTap: () => setState(() => _repeatDays = d),
                        ),
                        const SizedBox(width: 5),
                      ],
                    ],
                  ),
                ],

                const SizedBox(height: 14),
                // 3. PAKET CEPAT & ADDONS + MULTI-ITEM PARSEL
                Text('Pilih Cepat Paket Parsel:', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pkg in _quickPackages)
                      PosPillChip(
                        label: pkg.title,
                        selected: _itemDrafts.isNotEmpty && _itemDrafts.last.price == pkg.price,
                        color: const Color(0xFF7C3AED),
                        compact: true,
                        onTap: () {
                          setState(() {
                            _itemDrafts.last.titleCtrl.text = pkg.title;
                            _itemDrafts.last.priceCtrl.text = formatIntThousands(pkg.price);
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final addon in _quickAddons)
                      PosPillChip(
                        label: addon,
                        selected: false,
                        color: const Color(0xFF0F766E),
                        compact: true,
                        onTap: () {
                          final cur = _itemDrafts.last.titleCtrl.text.trim();
                          if (!cur.contains(addon)) {
                            setState(() {
                              _itemDrafts.last.titleCtrl.text = '$cur $addon'.trim();
                            });
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Daftar Paket Parsel (${_itemDrafts.length} Item)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => _itemDrafts.add(_PoItemDraft(title: 'Parsel Buah Segar'))),
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                      label: const Text('Tambah Item', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                for (var idx = 0; idx < _itemDrafts.length; idx++) ...[
                  PosCard(
                    padding: const EdgeInsets.all(11),
                    radius: 15,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('Paket #${idx + 1}', style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED))),
                            ),
                            if (_itemDrafts.length > 1)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final removed = _itemDrafts.removeAt(idx);
                                  removed.dispose();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
                              ),
                          ],
                        ),
                        TextField(
                          controller: _itemDrafts[idx].titleCtrl,
                          decoration: const InputDecoration(labelText: 'Nama Paket Parsel *', isDense: true),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _itemDrafts[idx].qtyCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'Qty', isDense: true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _itemDrafts[idx].priceCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [NfThousandsInputFormatter()],
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Harga / Parsel (Rp)',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _itemDrafts[idx].cardCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(labelText: 'Isi Kartu Ucapan (opsional)', isDense: true),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                const SizedBox(height: 6),
                // 4. PENGIRIMAN & MULTI-TUJUAN
                NfSlidingSegment(
                  options: const ['Diantar', 'Diambil'],
                  labels: const ['Diantar Kurir/Ojol', 'Diambil di Toko'],
                  selected: _delivMode,
                  accentColor: const Color(0xFF7C3AED),
                  onSelect: (v) => setState(() => _delivMode = v),
                ),
                if (_delivMode == 'Diantar') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Alamat Tujuan (${_destDrafts.length} Alamat)',
                          style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => setState(() => _destDrafts.add(_PoDestDraft())),
                        icon: const Icon(Icons.add_location_alt_outlined, size: 17),
                        label: const Text('Tambah Alamat', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  for (var i = 0; i < _destDrafts.length; i++) ...[
                    PosCard(
                      padding: const EdgeInsets.all(10),
                      radius: 14,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: _destDrafts[i].recipientCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Penerima #${i + 1} (kosong = pemesan)',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _destDrafts[i].qtyCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(labelText: 'Qty', isDense: true),
                                ),
                              ),
                              if (_destDrafts.length > 1)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    final rem = _destDrafts.removeAt(i);
                                    rem.dispose();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close_rounded, size: 18, color: NfColors.danger),
                                ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          TextField(
                            controller: _destDrafts[i].addrCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(labelText: 'Alamat Tujuan Pengiriman', isDense: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                  ],
                ],

                const SizedBox(height: 10),
                Text('Status Pembayaran', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final s in const ['Belum Bayar', 'DP', 'Lunas'])
                      PosPillChip(
                        label: s,
                        selected: _payStatus == s,
                        color: const Color(0xFF15803D),
                        compact: true,
                        onTap: () => setState(() => _payStatus = s),
                      ),
                  ],
                ),
                if (_payStatus == 'DP') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _dpCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [NfThousandsInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Nominal DP Diterima (Rp)',
                      prefixText: 'Rp ',
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: PosGradientButton(
                label: _isEdit
                    ? 'Simpan Perubahan PO (${formatRupiah(total)})'
                    : (_repeatDays > 1
                        ? 'Simpan $_repeatDays Jadwal PO (${formatRupiah(total)}/hari)'
                        : 'Simpan PO Parsel (${formatRupiah(total)})'),
                icon: Icons.card_giftcard_rounded,
                colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                height: 50,
                loading: _saving,
                onTap: _save,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
