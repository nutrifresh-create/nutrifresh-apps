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
import '../../shift/views/shift_modals.dart';
import 'pos_cart_controls_sheets.dart';
import 'pos_cut_fruit_quick_sheet.dart';
import 'pos_item_modal.dart';
import 'pos_payment_modal.dart';
import 'pos_quick_sheets.dart';
import 'pos_scanner_page.dart';
import '../../stok/views/pos_stok_extra_sheets.dart';

/// Tab 1: Kasir POS Adaptif —
/// - Tablet Landscape (`width >= 900`): 2-Kolom berdampingan (Katalog 58% | Keranjang Live 42%)
/// - HP Portrait (`width < 900`): Katalog penuh + Floating Cart Pill Bar berodometer yang membuka Sheet Keranjang!
class KasirTabView extends StatefulWidget {
  const KasirTabView({
    super.key,
    required this.vm,
    required this.accentColor,
  });

  final PosViewModel vm;
  final Color accentColor;

  @override
  State<KasirTabView> createState() => _KasirTabViewState();
}

class _KasirTabViewState extends State<KasirTabView> {
  late final TextEditingController _searchCtrl;
  final _picker = ImagePicker();
  String _mobilePane = 'catalog'; // 'catalog' | 'cart'
  bool _savingWeigh = false;

  @override
  void initState() {
    super.initState();
    // Sinkronkan isi kolom pencarian dengan query aktif di ViewModel agar saat
    // berpindah menu lalu kembali ke Kasir, kata pencarian tidak hilang / terstuck!
    _searchCtrl = TextEditingController(text: widget.vm.searchQuery);
  }

  @override
  void didUpdateWidget(covariant KasirTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_searchCtrl.text != widget.vm.searchQuery) {
      _searchCtrl.value = TextEditingValue(
        text: widget.vm.searchQuery,
        selection: TextSelection.collapsed(offset: widget.vm.searchQuery.length),
      );
    }
  }

  String _shortBuyerLabel(PosViewModel vm) {
    switch (vm.buyerMode) {
      case 'member':
        return vm.activeMember != null
            ? 'Member: ${vm.activeMember!.name}'
            : 'Member (Pilih)';
      case 'karyawan':
        return vm.selectedBuyerEmployee != null
            ? 'Karyawan: ${vm.selectedBuyerEmployee!.name}'
            : 'Karyawan (Pilih)';
      case 'reseller':
        return vm.selectedBuyerReseller != null
            ? 'Reseller: ${vm.selectedBuyerReseller!.name}'
            : 'Reseller (Pilih)';
      default:
        return vm.customerName.trim().isNotEmpty
            ? vm.customerName.trim()
            : 'Reguler';
    }
  }

  Color _buyerAccent(PosViewModel vm) {
    switch (vm.buyerMode) {
      case 'member':
        return const Color(0xFFD97706);
      case 'karyawan':
        return const Color(0xFF0284C7);
      case 'reseller':
        return const Color(0xFF7C3AED);
      default:
        return const Color(0xFF0F766E);
    }
  }

  Future<void> _saveOnlineWeighing() async {
    final vm = widget.vm;
    final ord = vm.activeLinkedOnlineOrder;
    if (ord == null || _savingWeigh) return;

    final noteCtrl = TextEditingController(text: ord.cashierNote);
    final shipCtrl = TextEditingController(text: '${ord.shippingFee}');
    Uint8List? photoBytes;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PosSectionHeader(
                title: 'Simpan Hasil Timbang #${ord.orderCode}',
                subtitle: '${ord.customerName} • Total Buah: ${formatRupiah(vm.cartGrandTotal)}',
                color: const Color(0xFF4F46E5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: shipCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Ongkos Kirim (Rp)',
                  prefixText: 'Rp ',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Catatan Kasir untuk Pelanggan (opsional)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final f = await _picker.pickImage(
                          source: ImageSource.camera,
                          maxWidth: 720,
                          imageQuality: 74,
                        );
                        if (f != null) {
                          final b = await f.readAsBytes();
                          setModalState(() => photoBytes = b);
                        }
                      },
                      icon: const Icon(Icons.camera_alt_rounded, size: 17),
                      label: Text(
                        photoBytes != null ? 'Foto Timbang Siap ✓' : 'Foto Timbang',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final f = await _picker.pickImage(
                          source: ImageSource.gallery,
                          maxWidth: 720,
                          imageQuality: 74,
                        );
                        if (f != null) {
                          final b = await f.readAsBytes();
                          setModalState(() => photoBytes = b);
                        }
                      },
                      icon: const Icon(Icons.photo_library_rounded, size: 17),
                      label: const Text('Galeri', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              PosGradientButton(
                label: 'Simpan Timbang & Kabari Pelanggan',
                icon: Icons.send_rounded,
                colors: const [Color(0xFF4F46E5), Color(0xFF0F766E)],
                onTap: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      noteCtrl.dispose();
      shipCtrl.dispose();
      return;
    }

    setState(() => _savingWeigh = true);
    try {
      final shipVal = int.tryParse(shipCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? ord.shippingFee;
      await vm.saveWeighingAndNotify(
        weighPhotoBytes: photoBytes,
        cashierNote: noteCtrl.text.trim(),
        shippingFeeOverride: shipVal,
      );
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, 'Hasil timbang disimpan & notifikasi terkirim ke pelanggan!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      noteCtrl.dispose();
      shipCtrl.dispose();
      if (mounted) setState(() => _savingWeigh = false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openScanner() async {
    final code = await PosScannerPage.open(context);
    if (!mounted || code == null || code.isEmpty) return;
    await _handleScanValue(code);
  }

  Future<void> _handleScanValue(String raw) async {
    final vm = widget.vm;
    final parsed = vm.parseScanCode(raw);
    if (parsed.memberQr != null) {
      final m = await vm.lookupMember(parsed.memberQr!);
      if (!mounted) return;
      if (m != null) {
        PosToast.show(context, 'QR Member ${m.name} (${m.points} Poin) aktif!');
      } else {
        PosToast.show(context, 'QR Member tidak ditemukan.', isWarning: true);
      }
      return;
    }
    if (parsed.product != null) {
      await PosItemInputModal.show(
        context,
        vm: vm,
        product: parsed.product!,
        presetQty: parsed.presetQty,
        presetNominal: parsed.presetNominal,
      );
      return;
    }
    _searchCtrl.text = raw;
    vm.setSearchQuery(raw);
    PosToast.show(context, 'Kode "$raw" difilter pada katalog.');
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 880;
        if (isTablet) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 58,
                child: _buildCatalogPane(context, isTablet: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 42,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 14, 14),
                  child: PosCard(
                    padding: EdgeInsets.zero,
                    radius: 26,
                    child: _buildCartPane(context, isSheet: false),
                  ),
                ),
              ),
            ],
          );
        }

        // HP Portrait: Segmen permanen Katalog | Keranjang (N) + Floating Pay Bar
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: NfSlidingSegment(
                options: const ['catalog', 'cart'],
                labels: [
                  'Katalog Produk',
                  vm.cartItemCount > 0
                      ? 'Keranjang (${vm.cartItemCount}) • ${formatShortRupiah(vm.cartNetDue)}'
                      : 'Keranjang (0)',
                ],
                selected: _mobilePane,
                accentColor: widget.accentColor,
                height: 40,
                fontSize: 12.2,
                onSelect: (v) => setState(() => _mobilePane = v),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: NfMotion.d(const Duration(milliseconds: 240)),
                switchInCurve: NfMotion.glide,
                child: _mobilePane == 'cart'
                    ? KeyedSubtree(
                        key: const ValueKey('mob_kasir_cart'),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
                          child: PosCard(
                            padding: EdgeInsets.zero,
                            radius: 24,
                            child: _buildCartPane(context, isSheet: false),
                          ),
                        ),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('mob_kasir_catalog'),
                        child: Stack(
                          children: [
                            _buildCatalogPane(context, isTablet: false),
                            if (vm.cart.isNotEmpty)
                              Positioned(
                                left: 14,
                                right: 14,
                                bottom: MediaQuery.paddingOf(context).bottom + 102,
                                child: _buildMobileFloatingCartBar(context),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCatalogPane(BuildContext context, {required bool isTablet}) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final products = vm.filteredCatalogProducts;
    final top15 = vm.top15Badges;

    final categories = <({String id, String label, IconData icon, Color color})>[
      (id: 'Semua', label: 'Semua', icon: Icons.grid_view_rounded, color: widget.accentColor),
      (id: 'Terlaris', label: 'Terlaris', icon: Icons.local_fire_department_rounded, color: const Color(0xFFEA580C)),
      (id: 'Buah Lokal', label: 'Lokal', icon: Icons.eco_rounded, color: const Color(0xFF15803D)),
      (id: 'Buah Impor', label: 'Impor', icon: Icons.public_rounded, color: const Color(0xFF0284C7)),
      if (vm.hasDurianProducts)
        (id: 'Durian', label: 'Durian', icon: Icons.workspace_premium_rounded, color: const Color(0xFFD97706)),
      (id: 'Jus', label: 'Jus', icon: Icons.local_drink_rounded, color: const Color(0xFF7C3AED)),
      (id: 'Potong', label: 'Potong', icon: Icons.restaurant_rounded, color: const Color(0xFF0D9488)),
      (id: 'Promo', label: 'Promo', icon: Icons.local_offer_rounded, color: const Color(0xFFDC2626)),
    ];

    return NfFruitPullRefresh(
      onRefresh: () => vm.refreshAllData(),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 12, isTablet ? 4 : 14, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Banner Peringatan Shift Belum Buka / Stale Shift / Antrean Offline
                  if (!vm.shift.isOpen)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NfPressScale(
                        onTap: () => PosShiftModals.showOpenShift(context, vm),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFD97706), Color(0xFFEA580C)],
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_clock_rounded, color: Colors.white, size: 22),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Shift Kasir Belum Dibuka',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      'Ketuk di sini untuk input modal awal laci & mulai jualan',
                                      style: TextStyle(color: Colors.white, fontSize: 11.2),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Buka Kasir',
                                  style: TextStyle(
                                    color: Color(0xFFC2410C),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (vm.shift.isStale)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NfPressScale(
                        onTap: () => PosShiftModals.showCloseShift(context, vm),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.30)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.schedule_rounded, color: Color(0xFFDC2626), size: 18),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Shift terbuka ≥ 9 jam / ganti hari. Segera lakukan Tutup Shift!',
                                  style: TextStyle(
                                    color: Color(0xFFDC2626),
                                    fontSize: 11.6,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  if (vm.offlineQueue.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NfPressScale(
                        onTap: () async {
                          final n = await vm.flushOfflineQueue();
                          if (context.mounted) {
                            PosToast.show(
                              context,
                              n > 0
                                  ? '$n transaksi offline berhasil tersinkron ke server!'
                                  : 'Belum bisa tersambung ke server. Akan dicoba otomatis.',
                              isWarning: n == 0,
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.cloud_upload_rounded, color: Color(0xFF4F46E5), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${vm.offlineQueue.length} nota offline menunggu sinkron • Ketuk untuk kirim sekarang',
                                  style: const TextStyle(
                                    color: Color(0xFF4F46E5),
                                    fontSize: 11.6,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Banner Mode Timbang / Pelunasan Order Online Aktif
                  if (vm.activeLinkedOnlineOrder != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF312E81), Color(0xFF4F46E5)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.scale_rounded, color: Colors.white, size: 19),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    vm.isSettlingLinkedOrder
                                        ? 'Pelunasan Order #${vm.activeLinkedOnlineOrder!.orderCode} (${vm.activeLinkedOnlineOrder!.customerName})'
                                        : 'Mode Timbang #${vm.activeLinkedOnlineOrder!.orderCode} (${vm.activeLinkedOnlineOrder!.customerName})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: vm.detachLinkedOrder,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.20),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: const Text(
                                      'Lepas',
                                      style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (!vm.isSettlingLinkedOrder) ...[
                              const SizedBox(height: 8),
                              PosGradientButton(
                                label: 'Simpan Timbang & Kabari Pelanggan',
                                icon: Icons.send_rounded,
                                colors: const [Color(0xFF0F766E), Color(0xFF16A34A)],
                                height: 40,
                                loading: _savingWeigh,
                                onTap: _saveOnlineWeighing,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                  // Strip Cepat Pembeli & Channel khusus HP (di PC/Tablet sudah tampil di atas panel Keranjang Kasir)
                  if (!isTablet)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: _outerContextPill(
                              icon: vm.buyerMode == 'member'
                                  ? Icons.card_membership_rounded
                                  : (vm.buyerMode == 'karyawan'
                                      ? Icons.badge_rounded
                                      : (vm.buyerMode == 'reseller'
                                          ? Icons.storefront_rounded
                                          : Icons.person_rounded)),
                              label: _shortBuyerLabel(vm),
                              color: _buyerAccent(vm),
                              isDark: isDark,
                              onTap: () => PosBuyerSelectorSheet.show(context, vm),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _outerContextPill(
                              icon: Icons.store_mall_directory_rounded,
                              label: vm.salesChannel,
                              color: const Color(0xFF0284C7),
                              isDark: isDark,
                              onTap: () => PosChannelSelectorSheet.show(context, vm),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Bar Pencarian + Scanner + Mode Grid/List + Pricelist + Parkir
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: vm.setSearchQuery,
                          onSubmitted: (v) {
                            if (v.trim().isNotEmpty) _handleScanValue(v.trim());
                          },
                          decoration: InputDecoration(
                            hintText: 'Cari buah, durian, atau scan PLU...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            suffixIcon: (_searchCtrl.text.isNotEmpty || vm.searchQuery.isNotEmpty)
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      vm.setSearchQuery('');
                                    },
                                  )
                                : null,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _toolSquircle(
                        icon: Icons.qr_code_scanner_rounded,
                        color: const Color(0xFF0F766E),
                        tooltip: 'Scan Barcode / QR Member',
                        onTap: _openScanner,
                      ),
                      const SizedBox(width: 6),
                      _toolSquircle(
                        icon: vm.viewMode == 'grid'
                            ? Icons.view_list_rounded
                            : Icons.grid_view_rounded,
                        color: const Color(0xFF0284C7),
                        tooltip: 'Ubah Tampilan Grid/List',
                        onTap: vm.toggleViewMode,
                      ),
                      const SizedBox(width: 6),
                      _toolSquircle(
                        icon: Icons.price_change_rounded,
                        color: const Color(0xFFD97706),
                        tooltip: 'Daftar Harga Cepat & Edit Massal',
                        onTap: () => PosQuickPricelistSheet.show(context, vm: vm),
                      ),
                      if (vm.heldBills.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _toolSquircle(
                          icon: Icons.pause_circle_filled_rounded,
                          color: const Color(0xFF4F46E5),
                          badge: '${vm.heldBills.length}',
                          tooltip: 'Nota Diparkir',
                          onTap: () => PosHeldBillsSheet.show(context, vm),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 8 Chip Kategori Grab-Style (tanpa border hitam!)
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: categories.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 7),
                      itemBuilder: (_, idx) {
                        final c = categories[idx];
                        return PosPillChip(
                          label: c.label,
                          icon: c.icon,
                          selected: vm.selectedCategory == c.id,
                          color: c.color,
                          compact: true,
                          onTap: () {
                            if (c.id == 'Semua' &&
                                vm.selectedCategory == 'Semua' &&
                                vm.searchQuery.isNotEmpty) {
                              _searchCtrl.clear();
                              vm.setSearchQuery('');
                            } else {
                              vm.setSelectedCategory(c.id);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (products.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 120),
              sliver: SliverToBoxAdapter(
                child: PosEmptyCard(
                  icon: Icons.search_off_rounded,
                  title: 'Produk tidak ditemukan',
                  subtitle: vm.searchQuery.isNotEmpty
                      ? 'Tidak ada buah cocok dengan "${vm.searchQuery}".'
                      : 'Tarik ke bawah untuk menyegarkan katalog dari server.',
                  color: widget.accentColor,
                ),
              ),
            )
          else if (vm.viewMode == 'grid')
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                14,
                4,
                isTablet ? 4 : 14,
                isTablet ? 28 : 175,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: isTablet
                      ? (MediaQuery.sizeOf(context).width >= 1380
                          ? 5
                          : (MediaQuery.sizeOf(context).width >= 1080 ? 4 : 3))
                      : 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: isTablet ? 0.84 : 0.78,
                ),
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) {
                    final p = products[i];
                    final rank = vm.searchQuery.isEmpty ? top15[p.id] : null;
                    final inCartCount = vm.cart
                        .where((c) => c.productId == p.id)
                        .length;
                    return _buildProductGridCard(
                      ctx,
                      p,
                      rank: rank,
                      inCartCount: inCartCount,
                      isDark: isDark,
                      muted: muted,
                    );
                  },
                  childCount: products.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                14,
                4,
                isTablet ? 4 : 14,
                isTablet ? 28 : 175,
              ),
              sliver: SliverList.separated(
                itemCount: products.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final p = products[i];
                  final rank = vm.searchQuery.isEmpty ? top15[p.id] : null;
                  return _buildProductListTile(
                    ctx,
                    p,
                    rank: rank,
                    isDark: isDark,
                    muted: muted,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _onTapCatalogProduct(BuildContext context, PosProduct p) async {
    final variants = widget.vm.parcelTierVariantsFor(p);
    if (variants.isEmpty) {
      if (p.isCutFruit && p.stock <= 0) {
        await PosCutFruitQuickSheet.show(context, vm: widget.vm, product: p);
        return;
      }
      await PosItemInputModal.show(context, vm: widget.vm, product: p);
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final picked = await NfMotion.showSmoothSheet<PosProduct>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const PosSquircleIcon(
                  icon: Icons.card_giftcard_rounded,
                  color: Color(0xFF7C3AED),
                  size: 40,
                  iconSize: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pilih Harga ${p.name}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'Ketuk kelas harga — langsung masuk nota atau terpotong dari stok rakitan',
                        style: TextStyle(fontSize: 11.2, color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (bCtx, box) {
                final cardW = ((box.maxWidth - 8) / 2).clamp(130.0, 290.0);
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final v in variants)
                      NfPressScale(
                        scale: 0.96,
                        onTap: () {
                          NfMotion.tap();
                          Navigator.of(ctx).pop(v);
                        },
                        child: Container(
                          width: cardW,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? NfColors.elevatedDark : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: v.stock > 0
                              ? const Color(0xFF15803D).withValues(alpha: 0.45)
                              : const Color(0xFF7C3AED).withValues(alpha: 0.28),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatRupiah(v.price),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF7C3AED),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            v.stock > 0
                                ? 'Ready ${v.stock.round()} ${v.unit}'
                                : 'Stok 0 • Jual Langsung',
                            style: TextStyle(
                              fontSize: 10.6,
                              fontWeight: FontWeight.w800,
                              color: v.stock > 0 ? const Color(0xFF15803D) : muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
    if (picked != null && context.mounted) {
      await PosItemInputModal.show(context, vm: widget.vm, product: picked);
    }
  }

  Widget _buildProductGridCard(
    BuildContext context,
    PosProduct p, {
    int? rank,
    required int inCartCount,
    required bool isDark,
    required Color muted,
  }) {
    final accent = p.isDurian ? const Color(0xFFD97706) : widget.accentColor;
    final isMinus = p.stock < 0;
    final price = widget.vm.defaultPriceForCurrentBuyer(p);
    final parcelVariants = widget.vm.parcelTierVariantsFor(p);
    final hasParcelTiers = parcelVariants.isNotEmpty;

    return NfPressScale(
      scale: 0.96,
      onTap: () => _onTapCatalogProduct(context, p),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? NfColors.cardDark : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: inCartCount > 0
                ? accent
                : (isMinus
                    ? const Color(0xFFDC2626).withValues(alpha: 0.45)
                    : (rank != null
                        ? const Color(0xFFD97706).withValues(alpha: 0.35)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06)))),
            width: inCartCount > 0 ? 1.8 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: (inCartCount > 0 ? accent : Colors.black)
                  .withValues(alpha: isDark ? 0.22 : 0.055),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(21)),
                    child: p.imgUrl.isNotEmpty
                        ? Image.network(
                            p.imgUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _fallbackFruitArt(accent, p),
                          )
                        : _fallbackFruitArt(accent, p),
                  ),
                  if (rank != null)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFD97706), Color(0xFFEA580C)],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '#$rank',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  if (p.hasBundlePromo)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${p.bundleQty}=${(p.bundlePrice / 1000).round()}rb',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.8,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    )
                  else if (hasParcelTiers)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C3AED),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${parcelVariants.length} Harga',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    )
                  else if (p.isManualPrice)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          p.isDurian ? 'Berat / Butir' : 'Harga Kasir',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  // Pil Stok (Normal / Buat Segar / Minus)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: isMinus
                            ? const Color(0xFFDC2626)
                            : (p.isMadeToOrderJuice && p.stock <= 0
                                ? const Color(0xFF7C3AED)
                                : (p.isCutFruit && p.stock <= 0
                                    ? const Color(0xFFEA580C)
                                    : Colors.black.withValues(alpha: 0.62))),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        p.isMadeToOrderJuice && p.stock <= 0
                            ? 'Buat Segar'
                            : (p.isCutFruit && p.stock <= 0
                                ? 'Potong Segar'
                                : (isMinus
                                    ? 'Minus ${formatQtyUnit(p.stock, p.unit)}'
                                    : formatQtyUnit(p.stock, p.unit))),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.6,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          hasParcelTiers
                              ? 'Mulai ${formatShortRupiah(parcelVariants.first.price)}'
                              : (p.isDurian && price <= 0)
                                  ? 'Harga Manual'
                                  : (p.isDynamicPrice && !p.isDurian)
                                      ? 'Mulai ${formatShortRupiah(price)}'
                                      : '${formatRupiah(price)}/${formatPriceUnitLabel(p.unit)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: isDark ? Color.lerp(accent, Colors.white, 0.35)! : accent,
                          ),
                        ),
                      ),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          inCartCount > 0 ? Icons.check_rounded : Icons.add_rounded,
                          size: 16,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductListTile(
    BuildContext context,
    PosProduct p, {
    int? rank,
    required bool isDark,
    required Color muted,
  }) {
    final accent = p.isDurian ? const Color(0xFFD97706) : widget.accentColor;
    final price = widget.vm.defaultPriceForCurrentBuyer(p);
    final isMinus = p.stock < 0;
    final parcelVariants = widget.vm.parcelTierVariantsFor(p);
    final hasParcelTiers = parcelVariants.isNotEmpty;

    return NfPressScale(
      scale: 0.98,
      onTap: () => _onTapCatalogProduct(context, p),
      child: PosCard(
        padding: const EdgeInsets.all(10),
        radius: 18,
        borderColor: isMinus ? const Color(0xFFDC2626).withValues(alpha: 0.40) : null,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: SizedBox(
                width: 52,
                height: 52,
                child: p.imgUrl.isNotEmpty
                    ? Image.network(
                        p.imgUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _fallbackFruitArt(accent, p),
                      )
                    : _fallbackFruitArt(accent, p),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (rank != null) ...[
                        PosStatusBadge(label: '#$rank', color: const Color(0xFFD97706), compact: true),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasParcelTiers
                        ? 'Mulai ${formatRupiah(parcelVariants.first.price)} (${parcelVariants.length} Harga) • ${isMinus ? 'Minus ${formatQtyUnit(p.stock, p.unit)}' : formatQtyUnit(p.stock, p.unit)}'
                        : (p.isDurian && price <= 0)
                            ? 'Harga Manual (Berat / Butir) • ${isMinus ? 'Minus ${formatQtyUnit(p.stock, p.unit)}' : formatQtyUnit(p.stock, p.unit)}'
                            : '${(p.isDynamicPrice && !p.isDurian) ? 'Mulai ' : ''}${formatRupiah(price)}/${formatPriceUnitLabel(p.unit)} • ${isMinus ? 'Minus ${formatQtyUnit(p.stock, p.unit)}' : formatQtyUnit(p.stock, p.unit)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isMinus ? const Color(0xFFDC2626) : muted,
                    ),
                  ),
                ],
              ),
            ),
            PosSquircleIcon(
              icon: Icons.add_rounded,
              color: accent,
              size: 36,
              iconSize: 19,
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackFruitArt(Color accent, PosProduct p) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.16),
            accent.withValues(alpha: 0.06),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          p.isDurian ? Icons.workspace_premium_rounded : Icons.eco_rounded,
          color: accent.withValues(alpha: 0.72),
          size: 32,
        ),
      ),
    );
  }

  Widget _buildMobileFloatingCartBar(BuildContext context) {
    final vm = widget.vm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B4F4A), Color(0xFF0F766E), Color(0xFF15803D)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F766E).withValues(alpha: 0.36),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                NfMotion.tap();
                setState(() => _mobilePane = 'cart');
              },
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${vm.cartItemCount} item',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Keranjang • Ketuk cek',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 10.3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        NfRollingPrice(
                          amount: vm.cartNetDue,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          NfPressScale(
            scale: 0.94,
            onTap: () {
              if (!vm.shift.isOpen) {
                PosShiftModals.showOpenShift(context, vm);
                return;
              }
              if (vm.activeLinkedOnlineOrder != null && !vm.isSettlingLinkedOrder) {
                _saveOnlineWeighing();
                return;
              }
              PosPaymentModal.show(context, vm);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Text(
                    (vm.activeLinkedOnlineOrder != null && !vm.isSettlingLinkedOrder)
                        ? 'Simpan'
                        : 'Bayar',
                    style: const TextStyle(
                      color: Color(0xFF0F766E),
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_forward_rounded, color: Color(0xFF0F766E), size: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _outerContextPill({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final fg = isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return NfPressScale(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? NfColors.cardDark : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: isDark ? 0.32 : 0.22)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.8,
                  fontWeight: FontWeight.w800,
                  color: isDark ? NfColors.inkDark : NfColors.inkLight,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg),
          ],
        ),
      ),
    );
  }

  Widget _buildCartPane(
    BuildContext context, {
    ScrollController? scrollCtrl,
    required bool isSheet,
  }) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
          child: Column(
            children: [
              if (isSheet) ...[
                Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  const PosSquircleIcon(
                    icon: Icons.shopping_cart_rounded,
                    color: Color(0xFF0F766E),
                    size: 36,
                    iconSize: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Keranjang Kasir (${vm.cartItemCount})',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Ketuk item untuk ubah berat / harga / diskon',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (vm.cart.isNotEmpty) ...[
                    IconButton(
                      onPressed: () async {
                        await vm.holdCurrentBill();
                        if (context.mounted) {
                          if (isSheet) Navigator.of(context).pop();
                          PosToast.show(context, 'Tagihan diparkir ke daftar Hold.');
                        }
                      },
                      icon: const Icon(Icons.pause_circle_outline_rounded, color: Color(0xFF4F46E5)),
                      tooltip: 'Parkir / Hold Bill',
                    ),
                    IconButton(
                      onPressed: () {
                        vm.clearCart(allowUndo: true);
                        if (isSheet) Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.delete_sweep_rounded, color: NfColors.danger),
                      tooltip: 'Kosongkan Keranjang',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              // Pil Pembeli & Channel langsung di atas Keranjang (bukan di modal Pembayaran!)
              Row(
                children: [
                  Expanded(
                    child: _outerContextPill(
                      icon: vm.buyerMode == 'member'
                          ? Icons.card_membership_rounded
                          : (vm.buyerMode == 'karyawan'
                              ? Icons.badge_rounded
                              : (vm.buyerMode == 'reseller'
                                  ? Icons.storefront_rounded
                                  : Icons.person_rounded)),
                      label: _shortBuyerLabel(vm),
                      color: _buyerAccent(vm),
                      isDark: isDark,
                      onTap: () => PosBuyerSelectorSheet.show(context, vm),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _outerContextPill(
                      icon: Icons.store_mall_directory_rounded,
                      label: vm.salesChannel,
                      color: const Color(0xFF0284C7),
                      isDark: isDark,
                      onTap: () => PosChannelSelectorSheet.show(context, vm),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: vm.cart.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(18),
                  child: Center(
                    child: PosEmptyCard(
                      icon: Icons.shopping_basket_outlined,
                      title: 'Keranjang masih kosong',
                      subtitle: 'Ketuk buah di katalog atau scan barcode timbangan untuk mulai transaksi.',
                      color: Color(0xFF0F766E),
                    ),
                  ),
                )
              : ListView.separated(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  itemCount: vm.cart.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final item = vm.cart[i];
                    final prod = firstOrNullOf(vm.products.where((p) => p.id == item.productId));
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: item.isShippingItem
                          ? () => PosShippingFeeSheet.show(ctx, vm)
                          : (prod == null
                              ? null
                              : () => PosItemInputModal.show(
                                    ctx,
                                    vm: vm,
                                    product: prod,
                                    existingItem: item,
                                    replaceIndex: i,
                                  )),
                      child: Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: item.isShippingItem
                              ? const Color(0xFF4F46E5).withValues(alpha: isDark ? 0.16 : 0.08)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.05)
                                  : const Color(0xFFF6FAF7)),
                          borderRadius: BorderRadius.circular(16),
                          border: item.isShippingItem
                              ? Border.all(
                                  color: const Color(0xFF4F46E5).withValues(alpha: 0.25),
                                )
                              : null,
                        ),
                        child: Row(
                          children: [
                            if (item.isShippingItem) ...[
                              const PosSquircleIcon(
                                icon: Icons.two_wheeler_rounded,
                                color: Color(0xFF4F46E5),
                                size: 32,
                                iconSize: 16,
                                radius: 10,
                              ),
                              const SizedBox(width: 9),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.isShippingItem
                                        ? (vm.cartShippingPaidFromDrawer
                                            ? 'Ongkir • Talang Kas Laci otomatis'
                                            : 'Biaya kirim • Ketuk untuk ubah')
                                        : '${formatQtyUnit(item.qty, item.unit)} × ${formatRupiah(item.price)}/${formatPriceUnitLabel(item.unit)}${item.isDurian ? (item.customNominal > 0 ? ' • Deal' : ' • Manual') : ''}',
                                    style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                                  ),
                                  if (item.netDiscount > 0 || item.itemNote.isNotEmpty)
                                    Text(
                                      [
                                        if (item.netDiscount > 0) 'Diskon -${formatRupiah(item.netDiscount)}',
                                        if (item.itemNote.isNotEmpty) '* ${item.itemNote}',
                                      ].join(' • '),
                                      style: const TextStyle(
                                        fontSize: 10.6,
                                        color: Color(0xFF15803D),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  formatRupiah(item.subtotal),
                                  style: TextStyle(
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w900,
                                    color: item.isShippingItem
                                        ? const Color(0xFF4F46E5)
                                        : const Color(0xFF0F766E),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _miniStep(
                                      Icons.delete_outline_rounded,
                                      () {
                                        NfMotion.tap();
                                        if (item.isShippingItem) {
                                          vm.clearCartShippingFee();
                                        } else {
                                          vm.removeCartItem(i);
                                        }
                                      },
                                    ),
                                    if (!item.isShippingItem) ...[
                                      const SizedBox(width: 6),
                                      _miniStep(
                                        Icons.remove_rounded,
                                        () => vm.stepCartItemQty(
                                          i,
                                          -(item.unit.toLowerCase() == 'gram' ? 100.0 : 1.0),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _miniStep(
                                        Icons.add_rounded,
                                        () => vm.stepCartItemQty(
                                          i,
                                          item.unit.toLowerCase() == 'gram' ? 100.0 : 1.0,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        // Banner Undo Keranjang Kasir — tampil langsung di dalam keranjang saat item dihapus!
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.fast),
          child: vm.canUndoCart
              ? Container(
                  key: ValueKey('cart_undo_${vm.undoCartLabel}'),
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.undo_rounded, color: Color(0xFFFBBF24), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          vm.undoCartLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      NfPressScale(
                        onTap: () {
                          NfMotion.tap();
                          vm.undoLastCartRemoval();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBBF24),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Urungkan',
                            style: TextStyle(
                              color: Color(0xFF1E293B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
        // Footer total, Diskon/Voucher (di luar Pembayaran!) & tombol Bayar
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
              ),
            ),
          ),
          child: Column(
            children: [
              // Baris Cepat: Diskon/Voucher/Poin & Ongkir Maxim berdampingan rapi!
              Row(
                children: [
                  Expanded(
                    child: NfPressScale(
                      scale: 0.98,
                      onTap: () => PosDiscountVoucherSheet.show(context, vm),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8.5),
                        decoration: BoxDecoration(
                          color: vm.totalDiscountAmount > 0
                              ? const Color(0xFF15803D).withValues(alpha: isDark ? 0.22 : 0.11)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : const Color(0xFFF3F7F4)),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: vm.totalDiscountAmount > 0
                                ? const Color(0xFF15803D).withValues(alpha: 0.35)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.06)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.local_offer_rounded,
                              size: 15,
                              color: vm.totalDiscountAmount > 0
                                  ? const Color(0xFF15803D)
                                  : muted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                vm.totalDiscountAmount > 0
                                    ? 'Diskon -${formatShortRupiah(vm.totalDiscountAmount)}'
                                    : 'Diskon / Poin',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.4,
                                  fontWeight: FontWeight.w800,
                                  color: vm.totalDiscountAmount > 0
                                      ? const Color(0xFF15803D)
                                      : (isDark ? NfColors.inkDark : NfColors.inkLight),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NfPressScale(
                      scale: 0.98,
                      onTap: () => PosShippingFeeSheet.show(context, vm),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8.5),
                        decoration: BoxDecoration(
                          color: vm.cartShippingFee > 0
                              ? const Color(0xFF4F46E5).withValues(alpha: isDark ? 0.22 : 0.11)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : const Color(0xFFF3F5FA)),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: vm.cartShippingFee > 0
                                ? const Color(0xFF4F46E5).withValues(alpha: 0.38)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.06)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.two_wheeler_rounded,
                              size: 15.5,
                              color: vm.cartShippingFee > 0
                                  ? const Color(0xFF4F46E5)
                                  : muted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                vm.cartShippingFee > 0
                                    ? '${vm.cartShippingItem?.name ?? 'Ongkir'} +${formatShortRupiah(vm.cartShippingFee)}'
                                    : '+ Ongkir / Maxim',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.4,
                                  fontWeight: FontWeight.w800,
                                  color: vm.cartShippingFee > 0
                                      ? const Color(0xFF4F46E5)
                                      : (isDark ? NfColors.inkDark : NfColors.inkLight),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    vm.prepaidDp > 0
                        ? 'Sisa Bayar (DP -${formatShortRupiah(vm.prepaidDp)})'
                        : 'Total Bayar',
                    style: TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w800),
                  ),
                  NfRollingPrice(
                    amount: vm.cartNetDue,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (vm.activeLinkedOnlineOrder != null && !vm.isSettlingLinkedOrder)
                PosGradientButton(
                  label: 'Simpan Timbang & Kabari Pelanggan',
                  icon: Icons.send_rounded,
                  colors: const [Color(0xFF4F46E5), Color(0xFF0F766E)],
                  loading: _savingWeigh,
                  disabled: vm.cart.isEmpty,
                  onTap: _saveOnlineWeighing,
                )
              else
                PosGradientButton(
                  label: vm.shift.isOpen
                      ? 'Lanjut ke Pembayaran'
                      : 'Buka Shift Kasir Dulu',
                  icon: vm.shift.isOpen
                      ? Icons.payments_rounded
                      : Icons.lock_clock_rounded,
                  colors: vm.shift.isOpen
                      ? const [Color(0xFF0F766E), Color(0xFF15803D)]
                      : const [Color(0xFFD97706), Color(0xFFEA580C)],
                  disabled: vm.shift.isOpen && vm.cart.isEmpty,
                  onTap: () {
                    if (!vm.shift.isOpen) {
                      PosShiftModals.showOpenShift(context, vm);
                      return;
                    }
                    if (isSheet) Navigator.of(context).pop();
                    PosPaymentModal.show(context, vm);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _miniStep(IconData icon, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NfPressScale(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: isDark ? Colors.white12 : const Color(0xFFE3EFE8),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 15),
      ),
    );
  }

  Widget _toolSquircle({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Tooltip(
      message: tooltip,
      child: NfPressScale(
        onTap: () {
          NfMotion.tap();
          onTap();
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            PosSquircleIcon(
              icon: icon,
              color: color,
              size: 44,
              iconSize: 21,
              radius: 14,
            ),
            if (badge != null)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
