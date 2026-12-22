import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_order_modals.dart';

/// Tab 2 (Gelombang 3 Penuh): Pesanan Online & PO Parsel Terpadu —
/// - Segmen GPU: Pesanan Online | PO Parsel
/// - Alur lengkap: Timbang di Kasir, Foto Timbang/Parsel, Verifikasi/Tolak Bukti Bayar,
///   Kirim & Ganti Kurir Internal/Ojol, Konfirmasi Setor COD, Live Chat Teks+Foto,
///   Peta Alamat, WA Pelanggan & Cetak Label/Stiker Thermal!
class PosPesananTabView extends StatefulWidget {
  const PosPesananTabView({
    super.key,
    required this.vm,
    required this.onGoToKasir,
  });

  final PosViewModel vm;
  final void Function({bool openPayment}) onGoToKasir;

  @override
  State<PosPesananTabView> createState() => _PosPesananTabViewState();
}

class _PosPesananTabViewState extends State<PosPesananTabView> {
  String _section = 'online'; // 'online' | 'po'
  String _onlineFilter = 'AKTIF'; // AKTIF | TIMBANG | BAYAR | ANTAR | SELESAI | BATAL
  String _poFilter = 'AKTIF'; // AKTIF | SELESAI | BATAL
  String _q = '';
  final _picker = ImagePicker();

  Future<void> _takeOrderPhoto(PosOnlineOrder ord, {bool isParcel = false}) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isParcel ? 'Unggah Foto Parsel Jadi' : 'Unggah Foto Timbangan Buah',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const PosSquircleIcon(icon: Icons.camera_alt_rounded, color: Color(0xFF0F766E)),
                title: const Text('Ambil dari Kamera', style: TextStyle(fontWeight: FontWeight.w800)),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const PosSquircleIcon(icon: Icons.photo_library_rounded, color: Color(0xFF0284C7)),
                title: const Text('Pilih dari Galeri', style: TextStyle(fontWeight: FontWeight.w800)),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (src == null || !mounted) return;
    final f = await _picker.pickImage(source: src, maxWidth: 760, imageQuality: 74);
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    try {
      await widget.vm.uploadOrderPhoto(ord, bytes, isParcel: isParcel);
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'Foto berhasil diunggah & dikirim ke pelanggan!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, 'Gagal unggah foto: $e', isError: true);
      }
    }
  }

  Future<void> _confirmCancel(PosOnlineOrder ord) async {
    final ctrl = TextEditingController(text: 'Stok sedang kosong / dibatalkan oleh toko');
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Batalkan #${ord.orderCode}?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        content: TextField(
          controller: ctrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Alasan pembatalan'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Kembali')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: NfColors.danger),
            child: const Text('Ya, Batalkan', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || !mounted) return;
    try {
      await widget.vm.cancelOnlineOrder(ord, reason);
      if (mounted) PosToast.show(context, 'Pesanan #${ord.orderCode} dibatalkan.', isWarning: true);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    }
  }

  Future<void> _handleSettle(PosOnlineOrder ord, {PosParcelOrder? po}) async {
    final vm = widget.vm;
    var codOk = false;
    if (ord.isWaitingCodDeposit) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('Konfirmasi Setoran COD Kurir', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          content: Text(
            'Pastikan uang tunai COD sebesar ${formatRupiah(po != null ? po.remainingDue : ord.grandTotal)} '
            'dari kurir (${ord.courierName.isNotEmpty ? ord.courierName : 'Kurir NutriFresh'}) '
            'sudah diterima langsung di laci kasir.\n\nLanjutkan ke pelunasan & terbitkan resi?',
            style: const TextStyle(fontSize: 13, height: 1.45),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Belum Setor')),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
              child: const Text('Uang COD Diterima', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      codOk = true;
    }

    try {
      vm.prepareOrderSettlementInKasir(ord, po: po, codConfirmed: codOk);
      widget.onGoToKasir(openPayment: true);
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isWarning: true);
      }
    }
  }

  Future<void> _updatePoPaymentDialog(PosParcelOrder po) async {
    final dpCtrl = TextEditingController(text: '${po.dpAmount > 0 ? po.dpAmount : (po.totalAmount ~/ 2)}');
    String selStatus = po.paymentStatus;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Pembayaran PO #${po.orderCode}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Total PO: ${formatRupiah(po.totalAmount)}', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in const ['Belum Bayar', 'DP', 'Lunas'])
                    PosPillChip(
                      label: s,
                      selected: selStatus == s,
                      color: const Color(0xFF15803D),
                      compact: true,
                      onTap: () => setS(() => selStatus = s),
                    ),
                ],
              ),
              if (selStatus == 'DP') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: dpCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Nominal DP (Rp)', prefixText: 'Rp '),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Batal')),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
              child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
    final dpVal = int.tryParse(dpCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    dpCtrl.dispose();
    if (ok != true || !mounted) return;
    try {
      await widget.vm.updateParcelPoPayment(po, paymentStatus: selStatus, dpAmount: dpVal);
      if (mounted) PosToast.show(context, 'Status bayar PO #${po.orderCode} diperbarui!');
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    }
  }

  Future<void> _markPoAssembledDialog(PosParcelOrder po) async {
    final takePhoto = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Parsel #${po.orderCode} Selesai Dirakit?', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
        content: const Text(
          'Tandai selesai dirakit & kabari pelanggan. Anda juga bisa langsung mengambil foto hasil parsel jadi.',
          style: TextStyle(fontSize: 12.8, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('no_photo'),
            child: const Text('Tanpa Foto'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop('camera'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            icon: const Icon(Icons.camera_alt_rounded, size: 16),
            label: const Text('Foto & Selesai', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
    if (takePhoto == null || !mounted) return;
    Uint8List? photoBytes;
    if (takePhoto == 'camera') {
      final picked = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 760,
        imageQuality: 74,
      );
      photoBytes = await picked?.readAsBytes();
    }
    if (!mounted) return;
    try {
      await widget.vm.markParcelPoAssembled(po, photoBytes: photoBytes);
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'PO #${po.orderCode} Selesai Dirakit & pelanggan dikabari!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    }
  }

  Color _statusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('batal') || s.contains('void')) return const Color(0xFFDC2626);
    if (s == 'selesai' || s.contains('lunas')) return const Color(0xFF15803D);
    if (s.contains('cod') || s.contains('verif') || s.contains('pembayaran')) {
      return const Color(0xFFD97706);
    }
    if (s.contains('diantar') || s.contains('kurir') || s.contains('ojol')) {
      return const Color(0xFF0284C7);
    }
    return const Color(0xFF4F46E5);
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.pesanan.accent;

    final activeOnline = vm.onlineOrders.where((o) => !o.isClosed).toList();
    final activePo = vm.parcelOrders.where((p) => !p.isClosed).toList();

    final weighCount = activeOnline.where((o) => o.needsWeighing).length;
    final payDispatchCount = activeOnline
        .where((o) => o.waitingPayment || o.readyToDispatch || o.isWaitingCourierOrInTransit || o.isOjolInTransit)
        .length;
    final settleCount = activeOnline.where((o) => o.canSettleNow).length;

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshOrdersOnly(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 120),
        children: [
          // Segmen GPU Terpadu: Pesanan Online | PO Parsel
          NfSlidingSegment(
            options: const ['online', 'po'],
            labels: [
              'Pesanan Online (${activeOnline.length})',
              'PO Parsel (${activePo.length})',
            ],
            selected: _section,
            accentColor: accent,
            onSelect: (v) => setState(() => _section = v),
          ),
          const SizedBox(height: 12),

          if (_section == 'online') ...[
            // 3 Kartu KPI sejajar sama tinggi
            NfStaggeredEntrance(
              index: 0,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: PosKpiTile(
                        label: 'Timbang',
                        value: '$weighCount',
                        icon: Icons.scale_rounded,
                        color: const Color(0xFF4F46E5),
                        subtitle: 'Order baru',
                        compact: true,
                        onTap: () => setState(() => _onlineFilter = 'TIMBANG'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PosKpiTile(
                        label: 'Proses/Antar',
                        value: '$payDispatchCount',
                        icon: Icons.delivery_dining_rounded,
                        color: const Color(0xFF0284C7),
                        subtitle: 'Bayar & kurir',
                        compact: true,
                        onTap: () => setState(() => _onlineFilter = 'ANTAR'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PosKpiTile(
                        label: 'Siap Resi',
                        value: '$settleCount',
                        icon: Icons.receipt_long_rounded,
                        color: const Color(0xFF15803D),
                        subtitle: 'COD / Lunas',
                        compact: true,
                        onTap: () => setState(() => _onlineFilter = 'AKTIF'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'Cari kode order, nama pelanggan, atau HP...',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in [
                    (id: 'AKTIF', label: 'Aktif (${activeOnline.length})', c: accent),
                    (id: 'TIMBANG', label: 'Timbang ($weighCount)', c: const Color(0xFF4F46E5)),
                    (id: 'BAYAR', label: 'Verif Bayar', c: const Color(0xFFD97706)),
                    (id: 'ANTAR', label: 'Kirim / Kurir', c: const Color(0xFF0284C7)),
                    (id: 'SELESAI', label: 'Selesai', c: const Color(0xFF15803D)),
                    (id: 'BATAL', label: 'Batal', c: const Color(0xFFDC2626)),
                  ]) ...[
                    PosPillChip(
                      label: f.label,
                      selected: _onlineFilter == f.id,
                      color: f.c,
                      compact: true,
                      onTap: () => setState(() => _onlineFilter = f.id),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            ..._buildOnlineOrderCards(vm, isDark, muted, accent),
          ] else ...[
            // Tab PO Parsel
            PosGradientButton(
              label: 'Catat PO Parsel Baru',
              icon: Icons.add_circle_outline_rounded,
              colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
              height: 46,
              onTap: () => PosCreatePoSheet.show(context, vm),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in [
                    (id: 'AKTIF', label: 'PO Aktif (${activePo.length})', c: const Color(0xFF7C3AED)),
                    (id: 'SELESAI', label: 'Selesai', c: const Color(0xFF15803D)),
                    (id: 'BATAL', label: 'Batal', c: const Color(0xFFDC2626)),
                  ]) ...[
                    PosPillChip(
                      label: f.label,
                      selected: _poFilter == f.id,
                      color: f.c,
                      compact: true,
                      onTap: () => setState(() => _poFilter = f.id),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            ..._buildParcelOrderCards(vm, isDark, muted),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildOnlineOrderCards(
    PosViewModel vm,
    bool isDark,
    Color muted,
    Color accent,
  ) {
    final filtered = vm.onlineOrders.where((o) {
      if (_q.isNotEmpty) {
        final hay = '${o.orderCode} ${o.customerName} ${o.customerPhone} ${o.address}'.toLowerCase();
        if (!hay.contains(_q)) return false;
      }
      switch (_onlineFilter) {
        case 'TIMBANG':
          return o.needsWeighing;
        case 'BAYAR':
          return o.waitingPayment || o.hasUnverifiedProof;
        case 'ANTAR':
          return o.readyToDispatch ||
              o.isWaitingCourierOrInTransit ||
              o.isOjolInTransit ||
              o.canSettleNow;
        case 'SELESAI':
          return o.isCompleted;
        case 'BATAL':
          return o.isCancelled;
        default:
          return !o.isClosed;
      }
    }).toList();

    if (filtered.isEmpty) {
      return [
        PosEmptyCard(
          icon: Icons.shopping_bag_outlined,
          title: 'Belum ada pesanan pada filter ini',
          subtitle: 'Pesanan masuk dari aplikasi NutriFresh Customer otomatis tampil & berbunyi di sini.',
          color: accent,
        ),
      ];
    }

    return [
      for (var i = 0; i < filtered.length && i < 60; i++)
        NfStaggeredEntrance(
          index: i.clamp(0, 8),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildSingleOnlineCard(filtered[i], vm, isDark, muted),
          ),
        ),
    ];
  }

  Widget _buildSingleOnlineCard(
    PosOnlineOrder ord,
    PosViewModel vm,
    bool isDark,
    Color muted,
  ) {
    final stColor = _statusColor(ord.orderStatus);
    final coPo = firstOrNullOf(vm.parcelOrders.where((p) => p.id == ord.id));

    return PosCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      borderColor: ord.hasUnverifiedProof || ord.isWaitingCodDeposit
          ? const Color(0xFFD97706).withValues(alpha: 0.45)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Kode + Status Badge
          Row(
            children: [
              PosSquircleIcon(
                icon: ord.isParcelOrder
                    ? Icons.card_giftcard_rounded
                    : (ord.isPickup ? Icons.store_rounded : Icons.delivery_dining_rounded),
                color: stColor,
                size: 38,
                iconSize: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ord.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                        ),
                        PosStatusBadge(label: ord.orderStatus, color: stColor, compact: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '#${ord.orderCode} • ${formatClockWib(ord.createdAt)} WIB • ${ord.paymentMethod}',
                      style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Alamat & Mode Pengiriman + Link Peta
          if (ord.address.isNotEmpty || ord.courierName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F7FB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    ord.isPickup ? Icons.storefront_rounded : Icons.location_on_rounded,
                    size: 16,
                    color: const Color(0xFF4F46E5),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ord.isPickup
                              ? 'Ambil Sendiri di Toko'
                              : (ord.address.isNotEmpty ? ord.address : ord.deliveryMode),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700),
                        ),
                        if (ord.courierName.isNotEmpty)
                          Text(
                            'Kurir: ${ord.courierName}',
                            style: const TextStyle(
                              fontSize: 10.8,
                              color: Color(0xFF0284C7),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!ord.isPickup && ord.mapsUrl.isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Buka Lokasi di Google Maps',
                      onPressed: () => nfOpenExternalUrl(context, ord.mapsUrl),
                      icon: const Icon(Icons.map_rounded, color: Color(0xFF0F766E), size: 20),
                    ),
                ],
              ),
            ),
          ],

          // Daftar buah singkat + Total
          const SizedBox(height: 8),
          for (final it in ord.effectiveItems.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '• ${it.name} (${formatQtyUnit(it.qty, it.unit)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    formatRupiah(it.subtotal),
                    style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          if (ord.effectiveItems.length > 4)
            Text(
              '+ ${ord.effectiveItems.length - 4} item lainnya',
              style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
            ),

          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                ord.shippingFee > 0
                    ? 'Total (+ Ongkir ${formatShortRupiah(ord.shippingFee)})'
                    : (ord.finalTotal > 0 ? 'Total Akhir' : 'Estimasi Total'),
                style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
              ),
              Text(
                formatRupiah(ord.grandTotal),
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F766E),
                ),
              ),
            ],
          ),

          // Foto Pratinjau (Foto Timbang / Bukti Bayar / Bukti Antar)
          if (ord.weighPhotoUrl.isNotEmpty ||
              ord.paymentProofUrl.isNotEmpty ||
              ord.deliveryProofUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                if (ord.weighPhotoUrl.isNotEmpty)
                  PosPillChip(
                    label: ord.isParcelOrder ? 'Foto Parsel' : 'Foto Timbang',
                    icon: Icons.photo_camera_rounded,
                    selected: false,
                    color: const Color(0xFF0F766E),
                    compact: true,
                    onTap: () => PosProofPreviewSheet.show(
                      context,
                      title: ord.isParcelOrder ? 'Foto Parsel' : 'Foto Timbangan',
                      imageUrl: ord.weighPhotoUrl,
                      order: ord,
                    ),
                  ),
                if (ord.paymentProofUrl.isNotEmpty)
                  PosPillChip(
                    label: ord.hasUnverifiedProof ? 'Cek Bukti Bayar!' : 'Bukti Bayar',
                    icon: Icons.verified_user_rounded,
                    selected: ord.hasUnverifiedProof,
                    color: const Color(0xFFD97706),
                    compact: true,
                    onTap: () => PosProofPreviewSheet.show(
                      context,
                      title: 'Verifikasi Bukti Pembayaran',
                      imageUrl: ord.paymentProofUrl,
                      order: ord,
                      vm: vm,
                      showVerifyActions: ord.hasUnverifiedProof,
                    ),
                  ),
                if (ord.deliveryProofUrl.isNotEmpty)
                  PosPillChip(
                    label: 'Bukti Antar',
                    icon: Icons.check_circle_outline_rounded,
                    selected: false,
                    color: const Color(0xFF0284C7),
                    compact: true,
                    onTap: () => PosProofPreviewSheet.show(
                      context,
                      title: 'Bukti Pengantaran Kurir',
                      imageUrl: ord.deliveryProofUrl,
                      order: ord,
                    ),
                  ),
              ],
            ),
          ],

          // Tombol Aksi Utama Kontekstual (Hanya 1-2 aksi paling relevan, tidak menumpuk!)
          if (!ord.isClosed) ...[
            const SizedBox(height: 12),
            if (ord.needsWeighing)
              PosGradientButton(
                label: 'Timbang di Kasir',
                icon: Icons.scale_rounded,
                colors: const [Color(0xFF4F46E5), Color(0xFF0F766E)],
                height: 44,
                onTap: () {
                  try {
                    final missing = vm.loadOnlineOrderForWeighing(ord);
                    widget.onGoToKasir(openPayment: false);
                    if (missing.isNotEmpty) {
                      PosToast.show(
                        context,
                        'Dimuat ke Kasir (${missing.length} item tidak ditemukan di master).',
                        isWarning: true,
                      );
                    } else {
                      PosToast.show(context, 'Item #${ord.orderCode} siap ditimbang di Kasir!');
                    }
                  } catch (e) {
                    PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isWarning: true);
                  }
                },
              )
            else if (ord.hasUnverifiedProof)
              PosGradientButton(
                label: 'Periksa & Verifikasi Bukti Bayar',
                icon: Icons.verified_rounded,
                colors: const [Color(0xFFD97706), Color(0xFF15803D)],
                height: 44,
                onTap: () => PosProofPreviewSheet.show(
                  context,
                  title: 'Verifikasi Bukti Pembayaran',
                  imageUrl: ord.paymentProofUrl,
                  order: ord,
                  vm: vm,
                  showVerifyActions: true,
                ),
              )
            else if (ord.readyToDispatch)
              ord.isPickup
                  ? PosGradientButton(
                      label: 'Tandai Siap Diambil',
                      icon: Icons.storefront_rounded,
                      colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                      height: 44,
                      onTap: () async {
                        await vm.markPickupOrderReady(ord);
                        if (mounted) {
                          NfMotion.success();
                          PosToast.show(context, 'Pelanggan dikabari pesanan Siap Diambil!');
                        }
                      },
                    )
                  : PosGradientButton(
                      label: 'Kirim ke Kurir / Ojol',
                      icon: Icons.two_wheeler_rounded,
                      colors: const [Color(0xFF4F46E5), Color(0xFF0284C7)],
                      height: 44,
                      onTap: () => PosDispatchDeliverySheet.show(
                        context,
                        vm: vm,
                        order: ord,
                        po: coPo,
                      ),
                    )
            else if (ord.isOjolInTransit)
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: PosGradientButton(
                      label: 'Konfirmasi Ojol Sampai',
                      icon: Icons.where_to_vote_rounded,
                      colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                      height: 44,
                      onTap: () async {
                        await vm.confirmOjolDelivered(ord, po: coPo);
                        if (mounted) {
                          NfMotion.success();
                          PosToast.show(context, 'Paket Ojol dikonfirmasi sampai! Siap terbitkan resi.');
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => PosDispatchDeliverySheet.show(
                      context,
                      vm: vm,
                      order: ord,
                      po: coPo,
                      isReassign: true,
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Ganti', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              )
            else if (ord.isWaitingCourierOrInTransit)
              OutlinedButton.icon(
                onPressed: () => PosDispatchDeliverySheet.show(
                  context,
                  vm: vm,
                  order: ord,
                  po: coPo,
                  isReassign: true,
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(42),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(
                  'Ganti Kurir (${ord.courierName.isNotEmpty ? ord.courierName : 'Menunggu'})',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              )
            else if (ord.canSettleNow)
              PosGradientButton(
                label: ord.isWaitingCodDeposit
                    ? 'Terima Setor COD & Terbitkan Resi'
                    : 'Selesaikan & Terbitkan Resi',
                icon: Icons.receipt_long_rounded,
                colors: ord.isWaitingCodDeposit
                    ? const [Color(0xFFD97706), Color(0xFFEA580C)]
                    : const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 46,
                onTap: () => _handleSettle(ord, po: coPo),
              ),
          ],

          // Strip Aksi Sekunder Rapi: Chat, Foto, Label Thermal, WA, Batal
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                PosPillChip(
                  label: 'Chat',
                  badge: ord.orderChat.isNotEmpty ? '${ord.orderChat.length}' : null,
                  icon: Icons.chat_rounded,
                  selected: false,
                  color: const Color(0xFF4F46E5),
                  compact: true,
                  onTap: () => PosOrderChatSheet.show(context, vm: vm, orderId: ord.id),
                ),
                const SizedBox(width: 6),
                if (!ord.isClosed) ...[
                  PosPillChip(
                    label: 'Foto',
                    icon: Icons.camera_alt_rounded,
                    selected: false,
                    color: const Color(0xFFD97706),
                    compact: true,
                    onTap: () => _takeOrderPhoto(ord, isParcel: ord.isParcelOrder),
                  ),
                  const SizedBox(width: 6),
                ],
                PosPillChip(
                  label: 'Label',
                  icon: Icons.print_rounded,
                  selected: false,
                  color: const Color(0xFF0F766E),
                  compact: true,
                  onTap: () async {
                    try {
                      await vm.printOrderShippingLabel(ord);
                      if (mounted) PosToast.show(context, 'Label kirim #${ord.orderCode} dicetak!');
                    } catch (e) {
                      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
                    }
                  },
                ),
                if (ord.customerPhone.length >= 10) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'WA',
                    icon: Icons.phone_forwarded_rounded,
                    selected: false,
                    color: const Color(0xFF15803D),
                    compact: true,
                    onTap: () {
                      final phone = ord.customerPhone.startsWith('0')
                          ? '62${ord.customerPhone.substring(1)}'
                          : ord.customerPhone;
                      final text = Uri.encodeComponent(
                        'Halo Kak ${ord.customerName}, ini dari NutriFresh terkait pesanan #${ord.orderCode}.',
                      );
                      nfOpenExternalUrl(context, 'https://wa.me/$phone?text=$text');
                    },
                  ),
                ],
                if (!ord.isClosed) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Batal',
                    icon: Icons.close_rounded,
                    selected: false,
                    color: const Color(0xFFDC2626),
                    compact: true,
                    onTap: () => _confirmCancel(ord),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildParcelOrderCards(PosViewModel vm, bool isDark, Color muted) {
    final list = vm.parcelOrders.where((po) {
      switch (_poFilter) {
        case 'SELESAI':
          return po.isCompleted;
        case 'BATAL':
          return po.isCancelled;
        default:
          return !po.isClosed;
      }
    }).toList()
      ..sort((a, b) => '${a.deliveryDate} ${a.deliveryTime}'.compareTo('${b.deliveryDate} ${b.deliveryTime}'));

    if (list.isEmpty) {
      return [
        const PosEmptyCard(
          icon: Icons.card_giftcard_rounded,
          title: 'Belum ada PO Parsel di filter ini',
          subtitle: 'PO Parsel dari aplikasi Customer maupun yang dicatat di POS muncul rapi berurutan sesuai jadwal kirim.',
          color: Color(0xFF7C3AED),
        ),
      ];
    }

    return [
      for (var i = 0; i < list.length && i < 60; i++)
        NfStaggeredEntrance(
          index: i.clamp(0, 8),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildSinglePoCard(list[i], vm, isDark, muted),
          ),
        ),
    ];
  }

  Widget _buildSinglePoCard(
    PosParcelOrder po,
    PosViewModel vm,
    bool isDark,
    Color muted,
  ) {
    final stColor = _statusColor(po.orderStatus);
    final mirrorOrd = firstOrNullOf(vm.onlineOrders.where((o) => o.id == po.id));
    final effStatus = mirrorOrd?.orderStatus ?? po.orderStatus;

    return PosCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PosSquircleIcon(
                icon: Icons.card_giftcard_rounded,
                color: const Color(0xFF7C3AED),
                size: 38,
                iconSize: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            po.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                        ),
                        PosStatusBadge(label: effStatus, color: stColor, compact: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Jadwal: ${po.deliveryDate} ${po.deliveryTime} WIB • #${po.orderCode}',
                      style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w800),
                    ),
                    if (po.institution.isNotEmpty)
                      Text(
                        'Instansi: ${po.institution}',
                        style: TextStyle(fontSize: 10.8, color: muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final it in po.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• ${it.qty}× ${it.title} (${it.deliveryMode}) — ${formatRupiah(it.subtotal)}',
                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
              ),
            ),
          if (po.firstAddress.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '📍 ${po.firstAddress}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.2, color: muted),
            ),
          ],
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: po.isClosed ? null : () => _updatePoPaymentDialog(po),
                child: PosStatusBadge(
                  label: po.remainingDue > 0
                      ? '${po.paymentStatus} • Sisa ${formatShortRupiah(po.remainingDue)}'
                      : 'LUNAS (${formatShortRupiah(po.totalAmount)})',
                  color: po.remainingDue > 0 ? const Color(0xFFD97706) : const Color(0xFF15803D),
                  icon: Icons.edit_rounded,
                  compact: true,
                ),
              ),
              Text(
                formatRupiah(po.totalAmount),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF7C3AED),
                ),
              ),
            ],
          ),
          if (!po.isClosed) ...[
            const SizedBox(height: 10),
            if (po.orderStatus == 'Menunggu Konfirmasi')
              PosGradientButton(
                label: 'Konfirmasi PO Parsel',
                icon: Icons.check_circle_rounded,
                colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                height: 42,
                onTap: () async {
                  await vm.confirmParcelPo(po);
                  if (mounted) PosToast.show(context, 'PO #${po.orderCode} dikonfirmasi!');
                },
              )
            else if (!po.isAssembledReady)
              PosGradientButton(
                label: 'Tandai Selesai Dirakit (+ Foto)',
                icon: Icons.inventory_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 42,
                onTap: () => _markPoAssembledDialog(po),
              )
            else if (mirrorOrd != null && mirrorOrd.canSettleNow)
              PosGradientButton(
                label: 'Selesaikan Pembayaran & Resi',
                icon: Icons.receipt_long_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 44,
                onTap: () => _handleSettle(mirrorOrd, po: po),
              )
            else if (po.hasDelivery)
              PosGradientButton(
                label: po.courierName.isNotEmpty ? 'Ganti Kurir (${po.courierName})' : 'Kirim Parsel ke Kurir / Ojol',
                icon: Icons.two_wheeler_rounded,
                colors: const [Color(0xFF4F46E5), Color(0xFF0284C7)],
                height: 42,
                onTap: () {
                  final ordRef = mirrorOrd ??
                      PosOnlineOrder(
                        id: po.id,
                        branchId: po.branchId,
                        orderCode: po.orderCode,
                        receiptToken: po.receiptToken,
                        customerName: po.customerName,
                        customerPhone: po.customerPhone,
                        deliveryMode: 'Kirim ke Rumah',
                        address: po.firstAddress,
                        paymentMethod: po.paymentStatus == 'Lunas' ? 'Transfer' : 'Tunai / COD',
                        paymentStatus: po.paymentStatus,
                        orderStatus: po.orderStatus,
                        estimatedTotal: po.totalAmount,
                        finalTotal: po.totalAmount,
                        shippingFee: 0,
                        isParcelOrder: true,
                        createdAt: po.createdAt,
                      );
                  PosDispatchDeliverySheet.show(
                    context,
                    vm: vm,
                    order: ordRef,
                    po: po,
                    isReassign: po.courierName.isNotEmpty,
                  );
                },
              ),
          ],
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                PosPillChip(
                  label: 'Stiker PO',
                  icon: Icons.print_rounded,
                  selected: false,
                  color: const Color(0xFF7C3AED),
                  compact: true,
                  onTap: () async {
                    try {
                      await vm.printParcelPoStickers(po);
                      if (mounted) PosToast.show(context, 'Stiker PO #${po.orderCode} dikirim ke printer!');
                    } catch (e) {
                      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
                    }
                  },
                ),
                if (mirrorOrd != null) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Chat',
                    badge: mirrorOrd.orderChat.isNotEmpty ? '${mirrorOrd.orderChat.length}' : null,
                    icon: Icons.chat_rounded,
                    selected: false,
                    color: const Color(0xFF4F46E5),
                    compact: true,
                    onTap: () => PosOrderChatSheet.show(context, vm: vm, orderId: mirrorOrd.id),
                  ),
                ],
                if (po.parcelPhotoUrl.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Foto Parsel',
                    icon: Icons.image_rounded,
                    selected: false,
                    color: const Color(0xFF0F766E),
                    compact: true,
                    onTap: () => PosProofPreviewSheet.show(
                      context,
                      title: 'Foto Parsel #${po.orderCode}',
                      imageUrl: po.parcelPhotoUrl,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
