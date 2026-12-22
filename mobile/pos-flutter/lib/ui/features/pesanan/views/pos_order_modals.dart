import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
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
    final reasonCtrl = TextEditingController(
      text: 'Nominal atau bukti transfer belum terbaca, mohon unggah ulang bukti yang jelas.',
    );
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Tolak Bukti Pembayaran?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Alasan penolakan (otomatis dikirim ke chat pelanggan)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(reasonCtrl.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: NfColors.danger),
            child: const Text('Tolak Bukti', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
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

/// 4. Modal Buat PO Parsel Baru langsung dari Tab Pesanan POS.
class PosCreatePoSheet extends StatefulWidget {
  const PosCreatePoSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosCreatePoSheet(vm: vm),
    );
  }

  @override
  State<PosCreatePoSheet> createState() => _PosCreatePoSheetState();
}

class _PosCreatePoSheetState extends State<PosCreatePoSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _instCtrl = TextEditingController();
  final _titleCtrl = TextEditingController(text: 'Parsel Buah Segar Medium');
  final _qtyCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController(text: '150000');
  final _addrCtrl = TextEditingController();
  final _cardCtrl = TextEditingController();
  final _dpCtrl = TextEditingController();

  DateTime _delivDate = DateTime.now().add(const Duration(days: 1));
  String _delivTime = '09:00';
  String _delivMode = 'Diantar';
  String _payStatus = 'Belum Bayar';
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    _titleCtrl.dispose();
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _addrCtrl.dispose();
    _cardCtrl.dispose();
    _dpCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final title = _titleCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final price = int.tryParse(_priceCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (name.isEmpty || title.isEmpty || qty <= 0 || price <= 0) {
      PosToast.show(context, 'Lengkapi nama pemesan, nama paket, qty & harga.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final dp = int.tryParse(_dpCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      await widget.vm.createParcelPo(
        customerName: name,
        customerPhone: _phoneCtrl.text.trim(),
        institution: _instCtrl.text.trim(),
        deliveryDate: todayStrWib(_delivDate),
        deliveryTime: _delivTime,
        parcelTitle: title,
        qty: qty,
        unitPrice: price,
        deliveryMode: _delivMode,
        address: _addrCtrl.text.trim(),
        cardMessage: _cardCtrl.text.trim(),
        paymentStatus: _payStatus,
        dpAmount: dp,
      );
      if (!mounted) return;
      NfMotion.success();
      PosToast.show(context, 'PO Parsel a.n $name berhasil dicatat!');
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
    final qty = int.tryParse(_qtyCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 1;
    final price = int.tryParse(_priceCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    final total = qty * price;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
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
                  title: 'Catat PO Parsel Baru',
                  subtitle: 'Total Estimasi: ${formatRupiah(total)}',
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
                        decoration: const InputDecoration(labelText: 'Instansi (opsional)', isDense: true),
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
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Paket Parsel *', isDense: true),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _qtyCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Jumlah (Qty)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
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
                const SizedBox(height: 12),
                NfSlidingSegment(
                  options: const ['Diantar', 'Diambil'],
                  labels: const ['Diantar Kurir/Ojol', 'Diambil di Toko'],
                  selected: _delivMode,
                  accentColor: const Color(0xFF7C3AED),
                  onSelect: (v) => setState(() => _delivMode = v),
                ),
                if (_delivMode == 'Diantar') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addrCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Alamat Tujuan Pengiriman', isDense: true),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _cardCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Isi Kartu Ucapan (opsional)', isDense: true),
                ),
                const SizedBox(height: 12),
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
                label: 'Simpan PO Parsel (${formatRupiah(total)})',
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
