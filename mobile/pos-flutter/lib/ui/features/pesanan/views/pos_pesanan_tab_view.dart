import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_invoice_pdf.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/pos_receipt_modal.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../stok/views/pos_kitchen_sheet.dart';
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
  final _searchCtrl = TextEditingController();
  final _picker = ImagePicker();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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
    final reason = await showPosInputSheet(
      context,
      title: 'Batalkan #${ord.orderCode}?',
      subtitle: 'Pesanan akan ditandai dibatalkan dan pelanggan mendapat notifikasi',
      labelText: 'Alasan pembatalan',
      initialValue: 'Stok sedang kosong / dibatalkan oleh toko',
      confirmLabel: 'Ya, Batalkan',
      icon: Icons.cancel_rounded,
      color: NfColors.danger,
      maxLines: 2,
      requiredValue: true,
    );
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
      final ok = await showPosConfirmSheet(
        context,
        title: 'Konfirmasi Setoran COD Kurir',
        message:
            'Pastikan uang tunai COD sebesar ${formatRupiah(po != null ? po.remainingDue : ord.grandTotal)} '
            'dari kurir (${ord.courierName.isNotEmpty ? ord.courierName : 'Kurir NutriFresh'}) '
            'sudah diterima langsung di laci kasir.\n\nLanjutkan ke pelunasan & terbitkan resi?',
        confirmLabel: 'Uang COD Diterima',
        cancelLabel: 'Belum Setor',
        icon: Icons.payments_rounded,
        color: const Color(0xFF0F766E),
      );
      if (!ok || !mounted) return;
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
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PosSectionHeader(
                title: 'Pembayaran PO #${po.orderCode}',
                subtitle: 'Total PO: ${formatRupiah(po.totalAmount)}',
                color: const Color(0xFF15803D),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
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
              const SizedBox(height: 16),
              PosGradientButton(
                label: 'Simpan Status Pembayaran',
                icon: Icons.check_circle_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                onTap: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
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
    final takePhoto = await NfMotion.showSmoothSheet<String>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PosSectionHeader(
              title: 'Parsel #${po.orderCode} Selesai Dirakit?',
              subtitle: 'Tandai selesai dirakit & kabari pelanggan. Anda dapat langsung mengambil foto hasil jadi.',
              color: const Color(0xFF0F766E),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Ambil Foto Hasil & Tandai Selesai',
              icon: Icons.camera_alt_rounded,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              onTap: () => Navigator.of(ctx).pop('camera'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(ctx).pop('no_photo'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Tandai Selesai Tanpa Foto', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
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
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Cari kode order, nama pelanggan, atau HP...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _q.isNotEmpty
                    ? IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _q = '');
                        },
                        icon: const Icon(Icons.close_rounded, size: 16),
                      )
                    : null,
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
            // Tab PO Parsel (4 KPI Jadwal + Filter Waktu + Link Form PO + Date Grouping)
            Builder(builder: (_) {
              final todayStr = todayStrWib();
              final tomorrowStr = todayStrWib(DateTime.now().add(const Duration(days: 1)));
              final next7Str = todayStrWib(DateTime.now().add(const Duration(days: 7)));
              final todayCount = activePo.where((p) => p.deliveryDate == todayStr).length;
              final tomorrowCount = activePo.where((p) => p.deliveryDate == tomorrowStr).length;
              final weekCount = activePo
                  .where((p) =>
                      p.deliveryDate.compareTo(todayStr) >= 0 &&
                      p.deliveryDate.compareTo(next7Str) <= 0)
                  .length;
              final activeValue = activePo.fold<int>(0, (s, p) => s + p.totalAmount);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _PoKpiBox(
                          label: 'Hari Ini',
                          value: '$todayCount PO',
                          color: const Color(0xFFDC2626),
                          selected: _poFilter == 'HARI_INI',
                          onTap: () => setState(() => _poFilter = 'HARI_INI'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _PoKpiBox(
                          label: 'Besok',
                          value: '$tomorrowCount PO',
                          color: const Color(0xFFD97706),
                          selected: _poFilter == 'BESOK',
                          onTap: () => setState(() => _poFilter = 'BESOK'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _PoKpiBox(
                          label: '7 Hari',
                          value: '$weekCount PO',
                          color: const Color(0xFF0284C7),
                          selected: _poFilter == '7_HARI',
                          onTap: () => setState(() => _poFilter = '7_HARI'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _PoKpiBox(
                          label: 'Nilai Aktif',
                          value: formatShortRupiah(activeValue),
                          color: const Color(0xFF7C3AED),
                          selected: _poFilter == 'AKTIF',
                          onTap: () => setState(() => _poFilter = 'AKTIF'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: PosGradientButton(
                          label: 'Catat PO Parsel Baru',
                          icon: Icons.add_circle_outline_rounded,
                          colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                          height: 44,
                          onTap: () => PosCreatePoSheet.show(context, vm),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          final link = '${PosConfig.webOrigin}/?order=parsel';
                          Clipboard.setData(ClipboardData(text: link));
                          NfMotion.tap();
                          PosToast.show(context, 'Link Form PO disalin: $link');
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          foregroundColor: const Color(0xFF0284C7),
                          side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.45)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.link_rounded, size: 17),
                        label: const Text('Link PO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in [
                          (id: 'AKTIF', label: 'Semua Aktif (${activePo.length})', c: const Color(0xFF7C3AED)),
                          (id: 'HARI_INI', label: 'Hari Ini ($todayCount)', c: const Color(0xFFDC2626)),
                          (id: 'BESOK', label: 'Besok ($tomorrowCount)', c: const Color(0xFFD97706)),
                          (id: '7_HARI', label: '7 Hari ($weekCount)', c: const Color(0xFF0284C7)),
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
                ],
              );
            }),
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

          // Daftar buah lengkap + preferensi berat & catatan per item + catatan pembeli & voucher
          const SizedBox(height: 8),
          for (final it in ord.effectiveItems.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '• ${it.name} (${formatQtyUnit(it.qty, it.unit)})${it.weightPref.isNotEmpty ? ' • ${it.weightPref}' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRupiah(it.subtotal),
                        style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  if (it.itemNote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 10, top: 1),
                      child: Text(
                        '📝 ${it.itemNote}',
                        style: const TextStyle(fontSize: 10.6, color: Color(0xFFD97706), fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
          if (ord.effectiveItems.length > 6)
            Text(
              '+ ${ord.effectiveItems.length - 6} item lainnya',
              style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
            ),
          if (ord.customerNote.isNotEmpty || ord.voucherCode.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                if (ord.voucherCode.isNotEmpty)
                  PosStatusBadge(
                    label: '🎟️ ${ord.voucherCode}${ord.voucherDiscount > 0 ? ' (-${formatShortRupiah(ord.voucherDiscount)})' : ''}',
                    color: const Color(0xFFDB2777),
                    compact: true,
                  ),
                if (ord.customerNote.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.09),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Catatan: ${ord.customerNote}',
                      style: const TextStyle(fontSize: 10.8, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                    ),
                  ),
              ],
            ),
          ],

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
                if (ord.linkedTxId.isNotEmpty || ord.receiptToken.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Lihat Resi',
                    icon: Icons.receipt_long_rounded,
                    selected: false,
                    color: const Color(0xFF0284C7),
                    compact: true,
                    onTap: () {
                      final linkedTx = ord.linkedTxId.isNotEmpty
                          ? firstOrNullOf(vm.transactions.where((t) => t.id == ord.linkedTxId))
                          : null;
                      if (linkedTx != null) {
                        PosReceiptModal.show(context, vm: vm, tx: linkedTx, isReprint: true);
                      } else {
                        final tokenParam = ord.receiptToken.isNotEmpty
                            ? '&token=${Uri.encodeComponent(ord.receiptToken)}'
                            : '';
                        nfOpenExternalUrl(
                          context,
                          '${PosConfig.webOrigin}/receipt?code=${Uri.encodeComponent(ord.orderCode)}$tokenParam',
                        );
                      }
                    },
                  ),
                ],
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
    final todayStr = todayStrWib();
    final tomorrowStr = todayStrWib(DateTime.now().add(const Duration(days: 1)));
    final next7Str = todayStrWib(DateTime.now().add(const Duration(days: 7)));

    final list = vm.parcelOrders.where((po) {
      if (_q.isNotEmpty) {
        final destHay = po.items.expand((i) => i.destinations).map((d) => '${d.recipientName} ${d.address}').join(' ');
        final itemHay = po.items.map((i) => i.title).join(' ');
        final hay = '${po.orderCode} ${po.customerName} ${po.institution} ${po.customerPhone} $itemHay $destHay'.toLowerCase();
        if (!hay.contains(_q)) return false;
      }
      switch (_poFilter) {
        case 'HARI_INI':
          return !po.isClosed && po.deliveryDate == todayStr;
        case 'BESOK':
          return !po.isClosed && po.deliveryDate == tomorrowStr;
        case '7_HARI':
          return !po.isClosed &&
              po.deliveryDate.compareTo(todayStr) >= 0 &&
              po.deliveryDate.compareTo(next7Str) <= 0;
        case 'SELESAI':
          return po.isCompleted;
        case 'BATAL':
          return po.isCancelled;
        default:
          return !po.isClosed;
      }
    }).toList()
      ..sort((a, b) => '${a.deliveryDate} ${a.deliveryTime}'.compareTo('${b.deliveryDate} ${b.deliveryTime}'));

    // Cek jadwal PO untuk besok (peringatan stok & rakit)
    final tomorrowPos = vm.parcelOrders
        .where((po) => !po.isClosed && po.deliveryDate == tomorrowStr)
        .toList();
    final tomorrowTotalQty = tomorrowPos.fold<int>(
      0,
      (s, p) => s + p.items.fold<int>(0, (isum, it) => isum + it.qty),
    );

    final out = <Widget>[];
    if (tomorrowPos.isNotEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PosCard(
            padding: const EdgeInsets.all(12),
            radius: 16,
            tintColor: isDark
                ? Color.lerp(NfColors.cardDark, const Color(0xFFD97706), 0.18)
                : Color.lerp(Colors.white, const Color(0xFFD97706), 0.09),
            borderColor: const Color(0xFFD97706).withValues(alpha: 0.35),
            child: Row(
              children: [
                const PosSquircleIcon(
                  icon: Icons.alarm_on_rounded,
                  color: Color(0xFFD97706),
                  size: 38,
                  iconSize: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Siapkan Stok PO Besok ($tomorrowStr)!',
                        style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: Color(0xFFD97706)),
                      ),
                      Text(
                        'Ada ${tomorrowPos.length} pesanan ($tomorrowTotalQty paket parsel) jatuh kirim besok.',
                        style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (list.isNotEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () {
                final sb = StringBuffer()
                  ..writeln('📋 *JADWAL PO PARSEL NUTRIFRESH*')
                  ..writeln('Cabang: ${vm.activeBranch.name}')
                  ..writeln('');
                for (final po in list) {
                  sb.writeln('• *${po.deliveryDate} ${po.deliveryTime} WIB* — ${po.customerName}${po.institution.isNotEmpty ? ' (${po.institution})' : ''}');
                  for (final it in po.items) {
                    sb.writeln('   - ${it.qty}x ${it.title} (${it.deliveryMode})');
                  }
                  if (po.firstAddress.isNotEmpty) sb.writeln('   📍 ${po.firstAddress}');
                  sb.writeln('   💰 ${po.remainingDue > 0 ? '${po.paymentStatus} (Sisa ${formatRupiah(po.remainingDue)})' : 'LUNAS'}');
                  sb.writeln('');
                }
                Clipboard.setData(ClipboardData(text: sb.toString().trim()));
                NfMotion.tap();
                PosToast.show(context, 'Rekap ${list.length} jadwal PO disalin — siap tempel ke grup WA!');
              },
              icon: const Icon(Icons.copy_rounded, size: 15),
              label: const Text('Salin Rekap Jadwal WA', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ),
        ),
      );
    }

    if (list.isEmpty) {
      out.add(
        const PosEmptyCard(
          icon: Icons.card_giftcard_rounded,
          title: 'Belum ada PO Parsel di filter ini',
          subtitle: 'PO Parsel dari aplikasi Customer maupun yang dicatat di POS muncul rapi berurutan sesuai jadwal kirim.',
          color: Color(0xFF7C3AED),
        ),
      );
      return out;
    }

    // Kelompokkan PO berdasarkan tanggal kirim agar rapi seperti Papan Jadwal Web POS
    String lastDateHeader = '';
    for (var i = 0; i < list.length && i < 80; i++) {
      final po = list[i];
      if (po.deliveryDate != lastDateHeader) {
        lastDateHeader = po.deliveryDate;
        final isToday = po.deliveryDate == todayStr;
        final isTomorrow = po.deliveryDate == tomorrowStr;
        final headerText = isToday
            ? 'HARI INI • ${po.deliveryDate}'
            : (isTomorrow ? 'BESOK • ${po.deliveryDate}' : 'JADWAL • ${po.deliveryDate}');
        final hdrColor = isToday
            ? const Color(0xFFDC2626)
            : (isTomorrow ? const Color(0xFFD97706) : const Color(0xFF7C3AED));
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 7),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: hdrColor.withValues(alpha: isDark ? 0.24 : 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    headerText,
                    style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w900, color: hdrColor),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Divider(color: hdrColor.withValues(alpha: 0.22))),
              ],
            ),
          ),
        );
      }
      out.add(
        NfStaggeredEntrance(
          index: i.clamp(0, 8),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildSinglePoCard(po, vm, isDark, muted, tomorrowStr: tomorrowStr),
          ),
        ),
      );
    }
    return out;
  }

  Widget _buildSinglePoCard(
    PosParcelOrder po,
    PosViewModel vm,
    bool isDark,
    Color muted, {
    String tomorrowStr = '',
  }) {
    final stColor = _statusColor(po.orderStatus);
    final mirrorOrd = firstOrNullOf(vm.onlineOrders.where((o) => o.id == po.id));
    final effStatus = mirrorOrd?.orderStatus ?? po.orderStatus;
    final isPrepTonight = !po.isClosed &&
        !po.isAssembledReady &&
        tomorrowStr.isNotEmpty &&
        po.deliveryDate == tomorrowStr;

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
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Jadwal: ${po.deliveryDate} ${po.deliveryTime} WIB • #${po.orderCode}',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w800),
                        ),
                        if (isPrepTonight)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF312E81),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              '🌙 Rakit Malam Ini',
                              style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w900, color: Color(0xFFFCD34D)),
                            ),
                          ),
                      ],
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
          for (var itemIdx = 0; itemIdx < po.items.length; itemIdx++) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• ${po.items[itemIdx].qty}× ${po.items[itemIdx].title} (${po.items[itemIdx].deliveryMode}) — ${formatRupiah(po.items[itemIdx].subtotal)}',
                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
              ),
            ),
            if (po.items[itemIdx].cardMessage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 10, bottom: 3),
                child: Text(
                  '💌 Kartu: "${po.items[itemIdx].cardMessage}"',
                  style: TextStyle(fontSize: 10.6, fontStyle: FontStyle.italic, color: muted),
                ),
              ),
            // Checklist Multi-Tujuan Interaktif (ketuk untuk tandai terkirim!)
            if (po.hasDelivery && po.items[itemIdx].destinations.isNotEmpty)
              for (var dIdx = 0; dIdx < po.items[itemIdx].destinations.length; dIdx++) ...[
                Builder(builder: (_) {
                  final d = po.items[itemIdx].destinations[dIdx];
                  if (d.address.isEmpty && d.recipientName.isEmpty) return const SizedBox.shrink();
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: po.isClosed
                        ? null
                        : () async {
                            try {
                              await vm.toggleParcelDestDelivered(
                                po: po,
                                itemIdx: itemIdx,
                                destIdx: dIdx,
                              );
                            } catch (e) {
                              if (mounted) PosToast.show(context, '$e', isError: true);
                            }
                          },
                    child: Container(
                      margin: const EdgeInsets.only(top: 3, bottom: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: d.delivered
                            ? const Color(0xFF15803D).withValues(alpha: isDark ? 0.18 : 0.08)
                            : (isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F7FB)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            d.delivered ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                            size: 17,
                            color: d.delivered ? const Color(0xFF15803D) : muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${d.recipientName.isNotEmpty ? '${d.recipientName} (${d.qty}×): ' : ''}${d.address}',
                              style: TextStyle(
                                fontSize: 10.8,
                                fontWeight: FontWeight.w700,
                                color: d.delivered ? const Color(0xFF15803D) : muted,
                                decoration: d.delivered ? TextDecoration.lineThrough : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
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
              Row(
                children: [
                  Expanded(
                    child: PosGradientButton(
                      label: 'Rakit & Potong Stok',
                      icon: Icons.card_giftcard_rounded,
                      colors: const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
                      height: 42,
                      onTap: () => PosKitchenSheet.show(context, vm: vm, linkedPo: po),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: PosGradientButton(
                      label: 'Selesai (+ Foto)',
                      icon: Icons.photo_camera_rounded,
                      colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                      height: 42,
                      onTap: () => _markPoAssembledDialog(po),
                    ),
                  ),
                ],
              )
            else if (mirrorOrd != null && mirrorOrd.canSettleNow)
              PosGradientButton(
                label: 'Selesaikan Pembayaran & Resi',
                icon: Icons.receipt_long_rounded,
                colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                height: 44,
                onTap: () => _handleSettle(mirrorOrd, po: po),
              )
            else if (!po.hasDelivery)
              po.orderStatus == 'Siap Diambil'
                  ? PosGradientButton(
                      label: 'Pembeli Ambil — Bayar & Selesai',
                      icon: Icons.receipt_long_rounded,
                      colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                      height: 44,
                      onTap: () {
                        final ordRef = mirrorOrd ??
                            PosOnlineOrder(
                              id: po.id,
                              branchId: po.branchId,
                              orderCode: po.orderCode,
                              receiptToken: po.receiptToken,
                              customerName: po.customerName,
                              customerPhone: po.customerPhone,
                              deliveryMode: 'Ambil di Toko',
                              address: po.firstAddress,
                              paymentMethod:
                                  po.paymentStatus == 'Lunas' ? 'Transfer' : 'Tunai / COD',
                              paymentStatus: po.paymentStatus,
                              orderStatus: 'Siap Diambil',
                              estimatedTotal: po.totalAmount,
                              finalTotal: po.totalAmount,
                              shippingFee: 0,
                              isParcelOrder: true,
                              createdAt: po.createdAt,
                            );
                        _handleSettle(ordRef, po: po);
                      },
                    )
                  : PosGradientButton(
                      label: 'Tandai Siap Diambil di Toko',
                      icon: Icons.storefront_rounded,
                      colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
                      height: 42,
                      onTap: () async {
                        await vm.markParcelPoReadyPickup(po);
                        if (mounted) {
                          PosToast.show(context, 'PO #${po.orderCode} ditandai Siap Diambil!');
                        }
                      },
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
                const SizedBox(width: 6),
                PosPillChip(
                  label: 'Invoice A4 PDF',
                  icon: Icons.picture_as_pdf_rounded,
                  selected: false,
                  color: const Color(0xFF0F766E),
                  compact: true,
                  onTap: () async {
                    try {
                      final bytes = await PosInvoicePdf.buildParcelPoInvoice(
                        po: po,
                        settings: vm.settings,
                        branchName: vm.activeBranch.name,
                        staffName: vm.profile?.name ?? 'Kasir NutriFresh',
                      );
                      final fname = 'Invoice_PO_${po.orderCode}.pdf';
                      final shareText =
                          'Invoice PO Parsel ${vm.settings.storeName} — #${po.orderCode} (${formatRupiah(po.totalAmount)})';
                      final saved = await nfDownloadDocumentBytes(
                        bytes,
                        fileName: fname,
                        mimeType: 'application/pdf',
                      );
                      if (mounted) {
                        NfMotion.success();
                        await showPosDownloadSuccessSheet(
                          context,
                          file: saved,
                          bytes: bytes,
                          shareText: shareText,
                          title: 'Invoice PO PDF Berhasil Diunduh!',
                        );
                      }
                    } catch (e) {
                      if (mounted) PosToast.show(context, 'Gagal buat Invoice PDF: $e', isError: true);
                    }
                  },
                ),
                if (!po.isClosed) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Edit PO',
                    icon: Icons.edit_rounded,
                    selected: false,
                    color: const Color(0xFF0284C7),
                    compact: true,
                    onTap: () => PosCreatePoSheet.show(context, vm, existingPo: po),
                  ),
                ],
                if (po.customerPhone.length >= 10) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'WA',
                    icon: Icons.phone_forwarded_rounded,
                    selected: false,
                    color: const Color(0xFF15803D),
                    compact: true,
                    onTap: () {
                      final wa = phoneToWa62(po.customerPhone);
                      final msg = Uri.encodeComponent(
                        'Halo Kak ${po.customerName}, terkait PO Parsel #${po.orderCode} (jadwal ${po.deliveryDate} ${po.deliveryTime} WIB) di ${vm.settings.storeName}.',
                      );
                      nfOpenExternalUrl(context, 'https://wa.me/$wa?text=$msg');
                    },
                  ),
                ],
                if (!po.isClosed) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Batalkan PO',
                    icon: Icons.cancel_outlined,
                    selected: false,
                    color: NfColors.danger,
                    compact: true,
                    onTap: () async {
                      final reason = await showPosInputSheet(
                        context,
                        title: 'Batalkan PO #${po.orderCode}?',
                        subtitle: 'PO Parsel a.n ${po.customerName} akan dibatalkan',
                        labelText: 'Alasan pembatalan PO',
                        initialValue: 'Dibatalkan atas permintaan pemesan',
                        confirmLabel: 'Ya, Batalkan PO',
                        icon: Icons.cancel_rounded,
                        color: NfColors.danger,
                        maxLines: 2,
                        requiredValue: true,
                      );
                      if (reason == null || !mounted) return;
                      try {
                        await vm.cancelParcelPo(po, reason);
                        if (mounted) PosToast.show(context, 'PO #${po.orderCode} dibatalkan.', isWarning: true);
                      } catch (e) {
                        if (mounted) PosToast.show(context, '$e', isError: true);
                      }
                    },
                  ),
                ],
                if (vm.canStoreMgmt) ...[
                  const SizedBox(width: 6),
                  PosPillChip(
                    label: 'Hapus',
                    icon: Icons.delete_outline_rounded,
                    selected: false,
                    color: NfColors.danger,
                    compact: true,
                    onTap: () async {
                      final ok = await showPosConfirmSheet(
                        context,
                        title: 'Hapus Permanen PO #${po.orderCode}?',
                        message: 'Data PO Parsel a.n ${po.customerName} (${formatRupiah(po.totalAmount)}) akan dihapus permanen.',
                        confirmLabel: 'Ya, Hapus PO',
                        icon: Icons.delete_forever_rounded,
                        color: NfColors.danger,
                      );
                      if (!ok || !mounted) return;
                      try {
                        await vm.deleteParcelPo(po);
                        if (mounted) PosToast.show(context, 'PO #${po.orderCode} berhasil dihapus.');
                      } catch (e) {
                        if (mounted) PosToast.show(context, '$e', isError: true);
                      }
                    },
                  ),
                ],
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

class _PoKpiBox extends StatelessWidget {
  const _PoKpiBox({
    required this.label,
    required this.value,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: color.withValues(alpha: selected ? (isDark ? 0.28 : 0.14) : (isDark ? 0.12 : 0.06)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.22),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w800, color: muted),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
