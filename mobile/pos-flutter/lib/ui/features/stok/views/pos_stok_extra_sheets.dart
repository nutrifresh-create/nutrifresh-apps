import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_barcode_label_sheet.dart';
import 'pos_cut_fruit_sheet.dart';
import 'pos_opening_stock_sheet.dart';
import 'pos_product_picker_sheet.dart';
import 'pos_smart_purchase_sheet.dart';
import 'pos_stock_ops_sheets.dart';

// ============================================================================
// 1. MENU STOK 4 KELOMPOK ALUR KERJA (REFERENSI SQUARE / SHOPIFY / MOKA / MAJOO)
// ============================================================================
class PosStockMenuSheet extends StatelessWidget {
  const PosStockMenuSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosStockMenuSheet(vm: vm),
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    // Jangan tutup PosStockMenuSheet saat membuka sub-menu agar tombol Kembali
    // otomatis mengembalikan staf ke Menu Stok (bukan menutup menu).
    void open(VoidCallback fn) => fn();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final minusCount = vm.products.where((p) => p.active && p.stock < 0).length;
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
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
          const SizedBox(height: 12),
          Row(
            children: [
              const PosSquircleIcon(
                icon: Icons.layers_rounded,
                color: Color(0xFF0284C7),
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Menu Stok & Operasional',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Dikelompokkan berdasarkan alur kerja agar cepat ditemukan staf',
                      style: TextStyle(fontSize: 11.4, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // KELOMPOK 1: BARANG MASUK & SUPPLIER
          _GroupLabel(label: '1. BARANG MASUK & SUPPLIER', muted: muted),
          if (vm.canInputOpeningStock)
            _MenuRowCard(
              icon: Icons.inventory_rounded,
              color: const Color(0xFF0F766E),
              title: 'Saldo Awal Stok Riil (Go-Live / Reset Trial)',
              subtitle: 'Nolkan stok trial & isi stok fisik massal 1 layar tanpa log susut/kas',
              badge: 'BARU',
              onTap: () => open(() => PosOpeningStockSheet.show(context, vm: vm)),
            ),
          _MenuRowCard(
            icon: Icons.local_shipping_rounded,
            color: const Color(0xFFD97706),
            title: 'Kulakan & Terima Barang (1 Form + Tare)',
            subtitle: '1 Form Universal + Tare krat/peti, foto timbangan & notif Owner',
            badge: minusCount > 0 ? '$minusCount Minus' : null,
            onTap: () => open(() => PosSmartPurchaseSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.assignment_late_rounded,
            color: NfColors.danger,
            title: 'Daftar Minta Kulakan',
            subtitle: 'Catat buah & bahan menipis lalu salin daftar belanja ke WhatsApp',
            badge: vm.lowStockRequestsCount > 0 ? '${vm.lowStockRequestsCount}' : null,
            onTap: () => open(() => PosRestockRequestSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.storefront_rounded,
            color: const Color(0xFFEA580C),
            title: 'Data Supplier & Petani',
            subtitle: 'Kelola daftar agen buah langganan & kontak WhatsApp (${vm.suppliers.length})',
            onTap: () => open(() => PosSuppliersSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.compare_arrows_rounded,
            color: const Color(0xFF4F46E5),
            title: 'Mutasi Stok Antar Cabang',
            subtitle: 'Kirim, minta, atau transfer instan antar gerai NutriFresh',
            badge: vm.pendingTransfersCount > 0 ? '${vm.pendingTransfersCount} Menunggu' : null,
            onTap: () => open(() => PosBranchTransferSheet.show(context, vm: vm)),
          ),

          const SizedBox(height: 10),
          // KELOMPOK 2: HARGA & PROMO ETALASE
          _GroupLabel(label: '2. HARGA & PROMO ETALASE', muted: muted),
          _MenuRowCard(
            icon: Icons.bolt_rounded,
            color: const Color(0xFF15803D),
            title: 'Daftar Harga Cepat & Edit Massal',
            subtitle: 'Cek & ubah banyak harga (Umum, Reseller, Karyawan) + salin WA',
            onTap: () => open(() => PosQuickPricelistSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.local_offer_rounded,
            color: const Color(0xFFDB2777),
            title: 'Promo Obral & Pecah Grade B',
            subtitle: 'Turunkan harga buah matang optimal atau pisah stok Grade B',
            onTap: () => open(() => PosObralGradeSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.qr_code_rounded,
            color: const Color(0xFF0284C7),
            title: 'Cetak Stiker Barcode & Harga Rak',
            subtitle: 'Cetak massal multi-SKU (ESC/POS, TSPL Label Gap & Unduh PNG)',
            onTap: () => open(() => PosBarcodeLabelSheet.show(context, vm: vm)),
          ),

          const SizedBox(height: 10),
          // KELOMPOK 3: CEK FISIK, SUSUT & NON-KASIR
          _GroupLabel(label: '3. CEK FISIK, SUSUT & NON-KASIR', muted: muted),
          _MenuRowCard(
            icon: Icons.scale_rounded,
            color: const Color(0xFF0284C7),
            title: 'Timbang Ulang / Stock Opname',
            subtitle: 'Sesuaikan stok fisik nyata (mendukung surplus + & susut -)',
            onTap: () => open(() => PosOpnameSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.delete_sweep_rounded,
            color: NfColors.danger,
            title: 'Buah Rusak (Waste) & Pakai Bahan',
            subtitle: 'Catat buah busuk/susut dan pemakaian plastik, mika & wrapping',
            onTap: () => open(() => PosWasteAndSupplySheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.home_rounded,
            color: const Color(0xFF7C3AED),
            title: 'Ambil ke Rumah / Prive Buah Owner',
            subtitle: 'Potong stok fisik tanpa mengganggu omset kasir (sinkron Office)',
            onTap: () => open(() => PosPriveStockSheet.show(context, vm: vm)),
          ),

          const SizedBox(height: 10),
          // KELOMPOK 4: DAPUR, DURIAN & EVENT
          _GroupLabel(label: '4. DAPUR, DURIAN & EVENT', muted: muted),
          _MenuRowCard(
            icon: Icons.restaurant_rounded,
            color: const Color(0xFFEA580C),
            title: 'Produksi Buah Potong Mika',
            subtitle: 'Olah buah kualitas turun jadi mika 1 jenis atau mix + catat busuk kupas',
            onTap: () => open(() => PosCutFruitSheet.show(context, vm: vm)),
          ),
          _MenuRowCard(
            icon: Icons.blender_rounded,
            color: const Color(0xFF16A34A),
            title: 'Buat Jus Buah Segar',
            subtitle: 'Olah buah menjadi cup jus & otomatis potong resep bahan',
            onTap: () => open(() => PosKitchenSheet.show(context, vm: vm, initialMode: 0)),
          ),
          _MenuRowCard(
            icon: Icons.card_giftcard_rounded,
            color: const Color(0xFF7C3AED),
            title: 'Rakit & Bongkar Parsel',
            subtitle: 'Rakit paket parsel buah otomatis potong bahan atau bongkar kembali',
            onTap: () => open(() => PosKitchenSheet.show(context, vm: vm, initialMode: 1)),
          ),
          _MenuRowCard(
            icon: Icons.workspace_premium_rounded,
            color: const Color(0xFFB45309),
            title: 'Durian Titip (Keep) & Retur Garansi',
            subtitle: 'Kelola durian titipan di chiller & antrean tukar garansi lintas shift',
            badge: vm.activeDurianHoldsCount > 0 ? '${vm.activeDurianHoldsCount} Aktif' : null,
            onTap: () => open(() => PosDurianHoldsSheet.show(context, vm: vm)),
          ),
            _MenuRowCard(
              icon: Icons.festival_rounded,
              color: const Color(0xFF0F766E),
              title: 'Event CFD / Bazar (Berangkat & Pulang)',
              subtitle: 'Pisahkan stok bawaan event, kembalikan sisa & setor hasil ke Office',
              badge: vm.activeCfdCount > 0 ? 'LIVE' : null,
              onTap: () => open(() => PosCfdEventSheet.show(context, vm: vm)),
            ),
          ],
        );
        },
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.label, required this.muted});
  final String label;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7, top: 2),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.6,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
          color: muted,
        ),
      ),
    );
  }
}

class _MenuRowCard extends StatelessWidget {
  const _MenuRowCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: NfPressScale(
        scale: 0.985,
        onTap: () {
          NfMotion.tap();
          onTap();
        },
        child: PosCard(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          radius: 14,
          child: Row(
            children: [
              PosSquircleIcon(icon: icon, color: color, size: 34, iconSize: 17, radius: 10),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (badge != null && badge!.isNotEmpty)
                          PosStatusBadge(label: badge!, color: color, compact: true),
                      ],
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.6, color: muted, height: 1.22),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 2. DAFTAR HARGA CEPAT 1 LAYAR + EDIT HARGA MASSAL + SALIN PRICELIST WA
// ============================================================================
class PosQuickPricelistSheet extends StatefulWidget {
  const PosQuickPricelistSheet({super.key, required this.vm, this.startInEditMode = false});
  final PosViewModel vm;
  final bool startInEditMode;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    bool startInEditMode = false,
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosQuickPricelistSheet(vm: vm, startInEditMode: startInEditMode),
      );

  @override
  State<PosQuickPricelistSheet> createState() => _PosQuickPricelistSheetState();
}

class _PosQuickPricelistSheetState extends State<PosQuickPricelistSheet> {
  String _search = '';
  String _cat = 'ALL'; // ALL | DURIAN | LOKAL | IMPOR | JUS
  late bool _editMode;
  bool _saving = false;

  // Draft perubahan massal per productId
  final Map<String, ({double price, double reseller, double emp, String note})> _drafts = {};

  @override
  void initState() {
    super.initState();
    _editMode = widget.startInEditMode && widget.vm.canEditPrice;
  }

  ({double price, double reseller, double emp, String note}) _draftFor(PosProduct p) =>
      _drafts[p.id] ??
      (price: p.price, reseller: p.resellerPrice, emp: p.employeePrice, note: p.priceNote);

  void _updateDraft(
    PosProduct p, {
    double? price,
    double? reseller,
    double? emp,
    String? note,
  }) {
    final cur = _draftFor(p);
    _drafts[p.id] = (
      price: price ?? cur.price,
      reseller: reseller ?? cur.reseller,
      emp: emp ?? cur.emp,
      note: note ?? cur.note,
    );
  }

  Future<void> _saveAll() async {
    if (_drafts.isEmpty) {
      setState(() => _editMode = false);
      PosToast.show(context, 'Tidak ada perubahan harga.');
      return;
    }
    setState(() => _saving = true);
    try {
      final changes = <({
        PosProduct product,
        double price,
        double resellerPrice,
        double employeePrice,
        String priceNote,
      })>[];
      for (final e in _drafts.entries) {
        final p = firstOrNullOf(widget.vm.products.where((x) => x.id == e.key));
        if (p == null) continue;
        changes.add((
          product: p,
          price: e.value.price,
          resellerPrice: e.value.reseller,
          employeePrice: e.value.emp,
          priceNote: e.value.note,
        ));
      }
      final n = await widget.vm.batchSaveQuickPrices(changes);
      if (mounted) {
        setState(() {
          _drafts.clear();
          _editMode = false;
        });
        PosToast.show(
          context,
          n > 0 ? '$n produk berhasil diperbarui harganya sekaligus!' : 'Tidak ada perubahan harga.',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyWaPricelist() async {
    final items = widget.vm.products
        .where((p) => p.active && !p.isSupply && p.stock > 0)
        .toList()
      ..sort((a, b) {
        final c = a.category.compareTo(b.category);
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final lines = <String>[
      '*PRICELIST ${widget.vm.settings.storeName.toUpperCase()} (${formatFullDateId(DateTime.now())})*',
      '',
    ];
    for (final p in items) {
      final u = formatPriceUnitLabel(p.unit);
      final pStr = (p.price >= 1000 && p.price % 1000 == 0)
          ? '${(p.price / 1000).round()}k'
          : formatRupiah(p.price);
      final resTag = (p.resellerPrice > 0 && p.resellerPrice < p.price)
          ? ' (Reseller ${formatShortRupiah(p.resellerPrice)})'
          : '';
      final note = p.priceNote.isNotEmpty ? ' [${p.priceNote}]' : '';
      lines.add('• ${p.name}: *$pStr/$u*$resTag$note');
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) {
      PosToast.show(context, 'Pricelist (${items.length} buah ready) disalin ke clipboard WA!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF15803D);

    final ql = _search.trim().toLowerCase();
    final list = vm.products.where((p) {
      if (!p.active || p.isSupply) return false;
      if (_cat == 'DURIAN' && !p.isDurian) return false;
      if (_cat == 'LOKAL' && p.category != 'Buah Lokal') return false;
      if (_cat == 'IMPOR' && p.category != 'Buah Impor') return false;
      if (_cat == 'JUS' && !p.isMadeToOrderJuice) return false;
      if (_cat == 'POTONG' &&
          !p.category.toLowerCase().contains('potong') &&
          !p.category.toLowerCase().contains('pack')) {
        return false;
      }
      if (_cat == 'PARSEL' && !p.isParcel) return false;
      if (ql.isNotEmpty &&
          !p.name.toLowerCase().contains(ql) &&
          !p.barcode.toLowerCase().contains(ql) &&
          !p.priceNote.toLowerCase().contains(ql)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.60,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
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
                    const PosSquircleIcon(icon: Icons.bolt_rounded, color: accent, size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _editMode ? 'Edit Harga Massal (${list.length})' : 'Daftar Harga Cepat (${list.length})',
                            style: const TextStyle(fontSize: 15.8, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            _editMode
                                ? 'Ubah banyak harga sekaligus lalu ketuk Simpan Semua'
                                : 'Cek harga Umum, Reseller, Karyawan & salin ke WA',
                            style: TextStyle(fontSize: 11.2, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (vm.canEditPrice)
                      Expanded(
                        child: PosPillChip(
                          label: _editMode ? 'Batal Edit' : 'Edit Massal',
                          icon: _editMode ? Icons.close_rounded : Icons.edit_note_rounded,
                          selected: _editMode,
                          color: _editMode ? NfColors.danger : const Color(0xFFD97706),
                          compact: true,
                          onTap: () => setState(() {
                            _editMode = !_editMode;
                            if (!_editMode) _drafts.clear();
                          }),
                        ),
                      ),
                    if (vm.canEditPrice) const SizedBox(width: 8),
                    Expanded(
                      child: PosPillChip(
                        label: 'Salin Pricelist WA',
                        icon: Icons.copy_rounded,
                        selected: false,
                        color: accent,
                        compact: true,
                        onTap: _copyWaPricelist,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    hintText: 'Cari buah, PLU, atau catatan batch...',
                    prefixIcon: Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final c in const [
                        (id: 'ALL', l: 'Semua'),
                        (id: 'LOKAL', l: 'Buah Lokal'),
                        (id: 'IMPOR', l: 'Buah Impor'),
                        (id: 'DURIAN', l: 'Durian'),
                        (id: 'POTONG', l: 'Buah Potong'),
                        (id: 'JUS', l: 'Jus'),
                        (id: 'PARSEL', l: 'Parsel'),
                      ]) ...[
                        PosPillChip(
                          label: c.l,
                          selected: _cat == c.id,
                          color: accent,
                          compact: true,
                          onTap: () => setState(() => _cat = c.id),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(
                14,
                10,
                14,
                MediaQuery.viewInsetsOf(context).bottom + 24,
              ),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final p = list[i];
                final u = formatPriceUnitLabel(p.unit);
                final d = _draftFor(p);
                if (_editMode) {
                  return PosCard(
                    padding: const EdgeInsets.all(11),
                    radius: 16,
                    borderColor: _drafts.containsKey(p.id)
                        ? const Color(0xFFD97706).withValues(alpha: 0.55)
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${p.name} (/$u)',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                              ),
                            ),
                            Text(
                              formatQtyUnit(p.stock, p.unit),
                              style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('qp_u_${p.id}'),
                                initialValue: formatIntThousands(d.price.round()),
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Umum (Rp)',
                                  isDense: true,
                                ),
                                onChanged: (v) => setState(() => _updateDraft(
                                      p,
                                      price: parseFormattedInt(v).toDouble(),
                                    )),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('qp_r_${p.id}'),
                                initialValue: d.reseller > 0 ? formatIntThousands(d.reseller.round()) : '',
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Reseller',
                                  isDense: true,
                                ),
                                onChanged: (v) => setState(() => _updateDraft(
                                      p,
                                      reseller: parseFormattedInt(v).toDouble(),
                                    )),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('qp_e_${p.id}'),
                                initialValue: d.emp > 0 ? formatIntThousands(d.emp.round()) : '',
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: const InputDecoration(
                                  labelText: 'Karyawan',
                                  isDense: true,
                                ),
                                onChanged: (v) => setState(() => _updateDraft(
                                      p,
                                      emp: parseFormattedInt(v).toDouble(),
                                    )),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          key: ValueKey('qp_n_${p.id}'),
                          initialValue: d.note,
                          decoration: const InputDecoration(
                            labelText: 'Catatan batch (opsional)',
                            isDense: true,
                          ),
                          onChanged: (v) => setState(() => _updateDraft(p, note: v)),
                        ),
                      ],
                    ),
                  );
                }
                return PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    p.name,
                                    style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                if (p.isDurian)
                                  const PosStatusBadge(label: 'DURIAN', color: Color(0xFFD97706), compact: true),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              () {
                                String fmtTier(String label, double tierPrice) {
                                  if (tierPrice <= 0) return '$label: Sama';
                                  final diff = (p.price - tierPrice).round();
                                  final saveTxt = diff > 0 ? ' (-${formatShortRupiah(diff)})' : '';
                                  return '$label: ${formatRupiah(tierPrice)}$saveTxt';
                                }

                                return '${fmtTier('Reseller', p.resellerPrice)} • ${fmtTier('Karyawan', p.employeePrice)}';
                              }(),
                              style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w600),
                            ),
                            if (p.priceNote.isNotEmpty)
                              Text(
                                'Catatan: ${p.priceNote}',
                                style: const TextStyle(
                                  fontSize: 10.8,
                                  color: Color(0xFFB45309),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            p.isManualPrice
                                ? (p.price > 0 ? 'Mulai ${formatRupiah(p.price)}/$u' : 'HARGA KASIR')
                                : '${formatRupiah(p.price)}/$u',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: accent,
                            ),
                          ),
                          Text(
                            formatQtyUnit(p.stock, p.unit),
                            style: TextStyle(
                              fontSize: 10.6,
                              color: (p.stock < 0 || p.isCriticalStock) ? NfColors.danger : muted,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (_editMode)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
              decoration: BoxDecoration(
                color: isDark ? NfColors.cardDark : Colors.white,
                border: Border(
                  top: BorderSide(
                    color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: PosGradientButton(
                label: 'Simpan Semua Perubahan (${_drafts.length} Diubah)',
                icon: Icons.check_circle_rounded,
                colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
                loading: _saving,
                onTap: _saveAll,
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. DAFTAR MINTA KULAKAN (+ SALIN WA BELANJA PASAR)
// ============================================================================
class PosRestockRequestSheet extends StatefulWidget {
  const PosRestockRequestSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosRestockRequestSheet(vm: vm),
      );

  @override
  State<PosRestockRequestSheet> createState() => _PosRestockRequestSheetState();
}

class _PosRestockRequestSheetState extends State<PosRestockRequestSheet> {
  PosProduct? _pick;
  final _noteCtrl = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _pick = firstOrNullOf(
      widget.vm.products.where((p) => p.active && !p.lowStockRequested),
    );
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final p = _pick;
    if (p == null) return;
    setState(() => _busy = true);
    try {
      await widget.vm.setLowStockRequest(p, requested: true, note: _noteCtrl.text.trim());
      if (mounted) {
        _noteCtrl.clear();
        _pick = firstOrNullOf(
          widget.vm.products.where((x) => x.active && !x.lowStockRequested),
        );
        PosToast.show(context, '${p.name} masuk Daftar Minta Kulakan!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyWa(List<PosProduct> flagged) async {
    if (flagged.isEmpty) {
      PosToast.show(context, 'Daftar minta kulakan masih kosong.', isWarning: true);
      return;
    }
    final lines = [
      '*DAFTAR MINTA KULAKAN ${widget.vm.settings.storeName.toUpperCase()}*',
      'Cabang: ${widget.vm.activeBranch.name}',
      '',
      for (final p in flagged)
        '• ${p.name} (${p.lowStockNote.isNotEmpty ? p.lowStockNote : 'menipis'} — sisa ${formatQtyUnit(p.stock, p.unit)})',
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) PosToast.show(context, 'Daftar belanja kulakan disalin ke clipboard WA!');
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final flagged = vm.products.where((p) => p.active && p.lowStockRequested).toList();
          final available = vm.products.where((p) => p.active && !p.lowStockRequested).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          if (_pick == null || !available.any((x) => x.id == _pick!.id)) {
            _pick = firstOrNullOf(available);
          }

          return ListView(
            controller: scrollCtrl,
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.viewInsetsOf(context).bottom + 28,
            ),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.assignment_late_rounded, color: NfColors.danger),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Daftar Minta Kulakan (${flagged.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('Catat buah & bahan habis untuk belanja pasar/supplier', style: TextStyle(fontSize: 11.2, color: muted)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 12),
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Column(
                  children: [
                    PosProductPickerTrigger(
                      selected: _pick,
                      label: 'Pilih Buah / Bahan Menipis',
                      placeholder: 'Ketuk cari buah atau bahan menipis...',
                      accent: NfColors.danger,
                      onTap: () async {
                        final chosen = await PosProductPickerSheet.show(
                          context,
                          products: available,
                          selected: _pick,
                          title: 'Pilih Buah / Bahan Menipis',
                          accent: NfColors.danger,
                          prioritizeMinus: true,
                        );
                        if (chosen != null && mounted) setState(() => _pick = chosen);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Catatan Kebutuhan (mis. 2 krat / 3 roll)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    PosGradientButton(
                      label: 'Tambahkan ke Daftar Minta Kulak',
                      icon: Icons.add_alert_rounded,
                      colors: const [Color(0xFFDC2626), Color(0xFFEA580C)],
                      height: 44,
                      loading: _busy,
                      onTap: _add,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (flagged.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: PosPillChip(
                        label: 'Salin Daftar ke WA',
                        icon: Icons.copy_rounded,
                        selected: true,
                        color: const Color(0xFF15803D),
                        compact: true,
                        onTap: () => _copyWa(flagged),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PosPillChip(
                      label: 'Bersihkan',
                      icon: Icons.clear_all_rounded,
                      selected: false,
                      color: NfColors.danger,
                      compact: true,
                      onTap: () async {
                        final ok = await showPosConfirmSheet(
                          context,
                          title: 'Bersihkan Daftar Minta Kulak?',
                          message: 'Seluruh ${flagged.length} item di daftar permintaan kulakan akan dikosongkan.',
                          confirmLabel: 'Ya, Bersihkan',
                          icon: Icons.clear_all_rounded,
                          color: NfColors.danger,
                        );
                        if (!ok || !mounted) return;
                        await vm.clearAllLowStockRequests();
                        if (mounted) PosToast.show(context, 'Daftar minta kulakan dibersihkan.');
                      },
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              if (flagged.isEmpty)
                const PosEmptyCard(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Belum ada permintaan kulakan',
                  subtitle: 'Pilih buah atau bahan di atas jika ada stok yang mulai menipis.',
                  color: Color(0xFF15803D),
                )
              else
                for (final p in flagged)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      borderColor: NfColors.danger.withValues(alpha: 0.30),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                                Text(
                                  '${p.lowStockNote.isNotEmpty ? p.lowStockNote : 'Menipis'} • Sisa ${formatQtyUnit(p.stock, p.unit)}',
                                  style: const TextStyle(fontSize: 11.2, color: NfColors.danger, fontWeight: FontWeight.w700),
                                ),
                                if (p.lowStockRequestedBy.isNotEmpty)
                                  Text('Pelapor: ${p.lowStockRequestedBy}', style: TextStyle(fontSize: 10.4, color: muted)),
                              ],
                            ),
                          ),
                          PosPillChip(
                            label: 'Kulak',
                            selected: true,
                            color: const Color(0xFFD97706),
                            compact: true,
                            onTap: () => PosSmartPurchaseSheet.show(
                              context,
                              vm: vm,
                              initialProduct: p,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => vm.setLowStockRequest(p, requested: false),
                            icon: const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D)),
                            tooltip: 'Tandai selesai',
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 4. DATA SUPPLIER & PETANI (CRUD LENGKAP)
// ============================================================================
class PosSuppliersSheet extends StatefulWidget {
  const PosSuppliersSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosSuppliersSheet(vm: vm),
      );

  @override
  State<PosSuppliersSheet> createState() => _PosSuppliersSheetState();
}

class _PosSuppliersSheetState extends State<PosSuppliersSheet> {
  String _search = '';

  Future<void> _openForm([PosSupplier? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final picCtrl = TextEditingController(text: existing?.picName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final commCtrl = TextEditingController(text: existing?.commodities ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final bankNameCtrl = TextEditingController(text: existing?.bankName ?? '');
    final bankAccCtrl = TextEditingController(text: existing?.bankAccount ?? '');
    final bankHolderCtrl = TextEditingController(text: existing?.bankHolder ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + bottomPad + 24),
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
                  const PosSquircleIcon(icon: Icons.storefront_rounded, color: Color(0xFFEA580C)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          existing == null ? 'Tambah Supplier Baru' : 'Edit Data Supplier',
                          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Data kontak, komoditas & rekening bank tersinkron 100% dengan Web POS',
                          style: TextStyle(fontSize: 11.2, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Agen / Petani *',
                  prefixIcon: Icon(Icons.storefront_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: picCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama PIC / Sales',
                        prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'No. WhatsApp',
                        prefixIcon: Icon(Icons.phone_outlined, size: 18),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: commCtrl,
                decoration: const InputDecoration(
                  labelText: 'Komoditas Utama (mis. Apel, Anggur, Durian)',
                  prefixIcon: Icon(Icons.eco_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: addrCtrl,
                decoration: const InputDecoration(
                  labelText: 'Alamat / Pasar / Cabang',
                  prefixIcon: Icon(Icons.location_on_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: bankNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Bank',
                        hintText: 'BRI / BCA / Mandiri',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: bankAccCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'No. Rekening',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bankHolderCtrl,
                decoration: const InputDecoration(
                  labelText: 'Atas Nama Rekening',
                  prefixIcon: Icon(Icons.account_balance_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Catatan / Syarat Tempo',
                  prefixIcon: Icon(Icons.notes_rounded, size: 19),
                ),
              ),
              const SizedBox(height: 18),
              PosGradientButton(
                label: existing == null ? 'Simpan Supplier' : 'Simpan Perubahan',
                icon: Icons.check_circle_rounded,
                colors: const [Color(0xFFEA580C), Color(0xFFD97706)],
                onTap: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        );
      },
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty && mounted) {
      try {
        await widget.vm.addQuickSupplier(
          id: existing?.id,
          name: nameCtrl.text.trim(),
          picName: picCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
          commodities: commCtrl.text.trim(),
          address: addrCtrl.text.trim(),
          bankName: bankNameCtrl.text.trim(),
          bankAccount: bankAccCtrl.text.trim(),
          bankHolder: bankHolderCtrl.text.trim(),
          note: noteCtrl.text.trim(),
        );
        if (mounted) PosToast.show(context, 'Data supplier disimpan lengkap!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e', isError: true);
      }
    }
    nameCtrl.dispose();
    picCtrl.dispose();
    phoneCtrl.dispose();
    commCtrl.dispose();
    addrCtrl.dispose();
    bankNameCtrl.dispose();
    bankAccCtrl.dispose();
    bankHolderCtrl.dispose();
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFEA580C);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final q = _search.trim().toLowerCase();
          final activeSups = vm.suppliers.where((s) {
            if (s.archived) return false;
            if (q.isEmpty) return true;
            return s.name.toLowerCase().contains(q) ||
                s.picName.toLowerCase().contains(q) ||
                s.commodities.toLowerCase().contains(q) ||
                s.bankName.toLowerCase().contains(q) ||
                s.address.toLowerCase().contains(q);
          }).toList();

          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.storefront_rounded, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Data Supplier & Petani (${activeSups.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('Kontak agen buah, komoditas & rekening transfer', style: TextStyle(fontSize: 11.2, color: muted)),
                      ],
                    ),
                  ),
                  PosPillChip(
                    label: 'Tambah',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => _openForm(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  hintText: 'Cari nama agen, komoditas, bank, alamat...',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              if (activeSups.isEmpty)
                const PosEmptyCard(
                  icon: Icons.storefront_outlined,
                  title: 'Belum ada supplier cocok',
                  subtitle: 'Tambahkan nama agen atau petani agar mudah dipilih saat Smart Kulakan.',
                  color: accent,
                )
              else
                for (final s in activeSups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.name, style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                                    if (s.picName.isNotEmpty || s.phone.isNotEmpty)
                                      Text(
                                        [
                                          if (s.picName.isNotEmpty) 'PIC: ${s.picName}',
                                          if (s.phone.isNotEmpty) s.phone,
                                        ].join(' • '),
                                        style: const TextStyle(fontSize: 11.4, color: Color(0xFF15803D), fontWeight: FontWeight.w700),
                                      ),
                                    if (s.commodities.isNotEmpty)
                                      Text(
                                        'Komoditas: ${s.commodities}',
                                        style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                                      ),
                                    if (s.bankAccount.isNotEmpty)
                                      Text(
                                        '${s.bankName.isNotEmpty ? s.bankName : 'Bank'} ${s.bankAccount}${s.bankHolder.isNotEmpty ? ' (a.n. ${s.bankHolder})' : ''}',
                                        style: const TextStyle(fontSize: 11.2, color: Color(0xFF0284C7), fontWeight: FontWeight.w800),
                                      ),
                                    if (s.address.isNotEmpty || s.note.isNotEmpty)
                                      Text(
                                        [if (s.address.isNotEmpty) s.address, if (s.note.isNotEmpty) s.note].join(' • '),
                                        style: TextStyle(fontSize: 10.8, color: muted),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => _openForm(s),
                                icon: const Icon(Icons.edit_rounded, size: 19, color: accent),
                              ),
                              if (vm.canManageProducts)
                                IconButton(
                                  onPressed: () async {
                                    final ok = await showPosConfirmSheet(
                                      context,
                                      title: 'Hapus Supplier "${s.name}"?',
                                      message: 'Data kontak supplier ini akan dihapus permanen dari daftar kulakan.',
                                      confirmLabel: 'Ya, Hapus Supplier',
                                      icon: Icons.delete_outline_rounded,
                                      color: NfColors.danger,
                                    );
                                    if (!ok || !mounted) return;
                                    await vm.deleteSupplier(s.id);
                                    if (mounted) PosToast.show(context, 'Supplier ${s.name} dihapus.');
                                  },
                                  icon: const Icon(Icons.delete_outline_rounded, size: 19, color: NfColors.danger),
                                ),
                            ],
                          ),
                          if (s.phone.isNotEmpty || s.bankAccount.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (s.phone.isNotEmpty)
                                  PosPillChip(
                                    label: 'Chat WA',
                                    icon: Icons.chat_rounded,
                                    selected: false,
                                    color: const Color(0xFF15803D),
                                    compact: true,
                                    onTap: () async {
                                      final uri = Uri.parse('https://wa.me/${phoneToWa62(s.phone)}');
                                      if (await canLaunchUrl(uri)) {
                                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                                      }
                                    },
                                  ),
                                if (s.bankAccount.isNotEmpty)
                                  PosPillChip(
                                    label: 'Salin Rek',
                                    icon: Icons.copy_rounded,
                                    selected: false,
                                    color: const Color(0xFF0284C7),
                                    compact: true,
                                    onTap: () {
                                      final clean = s.bankAccount.replaceAll(RegExp(r'\D'), '');
                                      Clipboard.setData(ClipboardData(text: clean.isNotEmpty ? clean : s.bankAccount));
                                      PosToast.show(context, 'Rekening ${s.name} disalin!');
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 5. AMBIL KE RUMAH / PRIVE BUAH (TERBUKA UNTUK STAF, HPP HANYA UNTUK OWNER!)
// ============================================================================
class PosPriveStockSheet extends StatefulWidget {
  const PosPriveStockSheet({super.key, required this.vm, this.initialProduct});
  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosPriveStockSheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosPriveStockSheet> createState() => _PosPriveStockSheetState();
}

class _PosPriveStockSheetState extends State<PosPriveStockSheet> {
  PosProduct? _prod;
  String _unitMode = 'Gram'; // 'Gram' | 'Kg'
  String _search = '';
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController(text: 'Untuk keluarga di rumah');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _prod = widget.initialProduct ??
        firstOrNullOf(widget.vm.products.where((p) => p.active && !p.isSupply && p.stock > 0));
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  double _computeBaseQty(PosProduct? p) {
    if (p == null) return 0;
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram && _unitMode == 'Gram') {
      return parseFormattedInt(_qtyCtrl.text).toDouble();
    }
    final dec = parseFormattedDecimal(_qtyCtrl.text);
    return isGram ? (dec * 1000).roundToDouble() : dec.roundToDouble();
  }

  Future<void> _submit() async {
    final p = _prod;
    if (p == null) return;
    final baseQty = _computeBaseQty(p);
    setState(() => _saving = true);
    try {
      await widget.vm.submitPriveStockTake(
        product: p,
        baseQty: baseQty,
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        PosToast.show(context, 'Prive buah ${p.name} dicatat & tersinkron ke Office!');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF7C3AED);
    final q = _search.trim().toLowerCase();
    final fruits = widget.vm.products.where((p) {
      if (!p.active || p.isSupply) return false;
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (_prod != null && !fruits.any((x) => x.id == _prod!.id)) {
      _prod = fruits.isNotEmpty ? fruits.first : null;
    }
    final p = _prod;
    final isGram = p?.unit.toLowerCase() == 'gram';
    final baseQty = _computeBaseQty(p);
    final estHpp = p != null ? ((baseQty / unitDivisor(p.unit)) * p.cost).round() : 0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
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
          const SizedBox(height: 12),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.home_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Ambil ke Rumah / Prive Buah', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Potong stok fisik tanpa mengganggu omset & laba toko', style: TextStyle(fontSize: 11.2, color: muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: const InputDecoration(
              hintText: 'Cari nama buah...',
              prefixIcon: Icon(Icons.search_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('prive_pick_${p?.id ?? ''}_${fruits.length}'),
            initialValue: fruits.take(80).any((x) => x.id == p?.id) ? p?.id : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Pilih Buah'),
            items: fruits
                .take(80)
                .map((x) => DropdownMenuItem(
                      value: x.id,
                      child: Text('${x.name} (${formatQtyUnit(x.stock, x.unit)})', overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (id) => setState(() => _prod = firstOrNullOf(fruits.where((x) => x.id == id))),
          ),
          if (isGram) ...[
            const SizedBox(height: 10),
            NfSlidingSegment(
              options: const ['Gram', 'Kg'],
              labels: const ['Gram (gr)', 'Kilogram (Kg)'],
              selected: _unitMode,
              accentColor: accent,
              height: 36,
              fontSize: 11.6,
              onSelect: (m) => setState(() {
                _unitMode = m;
                _qtyCtrl.clear();
              }),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _qtyCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: (isGram && _unitMode == 'Gram')
                ? TextInputType.number
                : const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: (isGram && _unitMode == 'Gram')
                ? const [NfThousandsInputFormatter(maxDigits: 7)]
                : null,
            decoration: InputDecoration(
              labelText: 'Jumlah Diambil (${isGram ? _unitMode : (p?.unit ?? 'Pcs')}) *',
              suffixText: (isGram && _unitMode == 'Gram' && baseQty >= 1000)
                  ? '= ${formatQtyUnit(baseQty, 'Gram')}'
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Keterangan'),
          ),
          if (widget.vm.canSeeHpp && estHpp > 0) ...[
            const SizedBox(height: 10),
            PosCard(
              padding: const EdgeInsets.all(10),
              radius: 14,
              tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.08),
              child: Text(
                'Estimasi Nilai Modal Prive (Owner, sinkron Office): ${formatRupiah(estHpp)}',
                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: accent),
              ),
            ),
          ],
          const SizedBox(height: 16),
          PosGradientButton(
            label: 'Catat Ambil Prive Buah',
            icon: Icons.check_circle_rounded,
            colors: const [accent, Color(0xFF5B21B6)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}
