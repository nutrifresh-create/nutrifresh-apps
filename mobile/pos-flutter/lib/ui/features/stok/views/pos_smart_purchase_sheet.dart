import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_image_watermark.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_form_sheet.dart';

class _WeighRow {
  _WeighRow({String gross = '', String tare = '0'})
      : grossCtrl = TextEditingController(text: gross),
        tareCtrl = TextEditingController(text: tare);

  final TextEditingController grossCtrl;
  final TextEditingController tareCtrl;

  double get grossKg => parseKgDecimal(grossCtrl.text).clamp(0.0, 999999.0);
  double get tareKg => parseKgDecimal(tareCtrl.text).clamp(0.0, 999999.0);
  double get netKg => (grossKg - tareKg).clamp(0.0, 999999.0);

  void dispose() {
    grossCtrl.dispose();
    tareCtrl.dispose();
  }
}

/// Modal **Kulakan & Terima Barang Universal (1 Form + Tare)**:
/// - Otomatis menyesuaikan satuan produk (Berat `Gram`/Kg -> Multi-Baris Timbangan + Tare + Rijek;
///   Bijian `Pcs`/`Butir`/`Pack`/`Box` -> Jumlah Masuk & Rijek tanpa kolom Kg/Tare).
/// - Pemilih Supplier ber-pencarian (nama agen, PIC, HP, komoditas + Tambah Cepat).
/// - **Blind Receiving untuk Staf (`!canSeeHpp`):** seluruh harga beli, HPP & Tempo disembunyikan;
///   staf cukup input berat/qty + foto timbangan + opsi *Dibayar Owner* / *Ada Cash Laci Toko*,
///   lalu sistem otomatis mengirim Push Notifikasi ke POS & Office Owner + tombol 1-klik Lapor WA Owner.
/// - **Mode Penuh Owner (`canSeeHpp`):** input Harga/Satuan atau Total Nota, estimasi HPP Batch &
///   HPP Rata-Rata, ubah Harga Jual langsung di tempat, dan Split Pembayaran.
class PosSmartPurchaseSheet extends StatefulWidget {
  const PosSmartPurchaseSheet({
    super.key,
    required this.vm,
    this.initialProduct,
  });

  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) {
    return NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (_) => PosSmartPurchaseSheet(vm: vm, initialProduct: initialProduct),
    );
  }

  @override
  State<PosSmartPurchaseSheet> createState() => _PosSmartPurchaseSheetState();
}

class _PosSmartPurchaseSheetState extends State<PosSmartPurchaseSheet> {
  static const Color _accent = Color(0xFFD97706);

  PosSupplier? _selectedSupplier;
  final _invoiceNoCtrl = TextEditingController();
  DateTime _purchaseDate = DateTime.now();

  PosProduct? _selectedProduct;
  final List<_WeighRow> _weighRows = [_WeighRow(tare: '0')];
  bool _includesCratePendingOwner = false;
  final _qtyDiscreteCtrl = TextEditingController(text: '1');
  final _rejectCtrl = TextEditingController(text: '0');
  bool _rejectCutFromSupplier = true;

  bool _priceByTotal = false;
  final _priceInputCtrl = TextEditingController();
  final _sellPriceCtrl = TextEditingController();

  final List<PosPurchaseItem> _draftItems = [];
  final Map<String, double> _sellingPriceUpdates = {};
  final List<({PosProduct product, double wasteBaseQty, double unitCost, String note})>
      _rottenWasteItems = [];

  bool _staffPaidCashDrawer = false;
  String _ownerPayPreset = 'tf'; // 'tf' | 'cash' | 'tempo' | 'split'
  final _cashCtrl = TextEditingController(text: '0');
  final _tfCtrl = TextEditingController(text: '0');
  final _dueDateCtrl = TextEditingController();
  final _rejectNoteCtrl = TextEditingController();

  Uint8List? _invoicePhoto;
  Uint8List? _proofPhoto;
  Uint8List? _rejectPhoto;

  bool _saving = false;

  bool get _isOwner => widget.vm.canSeeHpp;
  bool get _isWeightUnit => (_selectedProduct?.unit.toLowerCase() ?? 'gram') == 'gram';

  @override
  void initState() {
    super.initState();
    final sups = widget.vm.suppliers.where((s) => !s.archived).toList();
    if (sups.isNotEmpty) {
      _selectedSupplier = sups.first;
    }
    final activeProds = widget.vm.products
        .where((p) => p.active && !p.isParcel && !p.isMadeToOrderJuice)
        .toList();
    _selectedProduct = widget.initialProduct ?? (activeProds.isNotEmpty ? activeProds.first : null);
    _prefillForSelectedProduct();
    final defDue = DateTime.now().add(const Duration(days: 7));
    _dueDateCtrl.text =
        '${defDue.year}-${defDue.month.toString().padLeft(2, '0')}-${defDue.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _invoiceNoCtrl.dispose();
    for (final r in _weighRows) {
      r.dispose();
    }
    _qtyDiscreteCtrl.dispose();
    _rejectCtrl.dispose();
    _priceInputCtrl.dispose();
    _sellPriceCtrl.dispose();
    _cashCtrl.dispose();
    _tfCtrl.dispose();
    _dueDateCtrl.dispose();
    _rejectNoteCtrl.dispose();
    super.dispose();
  }

  void _prefillForSelectedProduct() {
    final p = _selectedProduct;
    if (p == null) return;
    _includesCratePendingOwner = false;
    _rejectCtrl.text = '0';
    _sellPriceCtrl.text = p.price > 0 ? formatIntThousands(p.price.round()) : '';
    if (!_priceByTotal && p.cost > 0) {
      _priceInputCtrl.text = formatIntThousands(p.cost.round());
    } else if (!_priceByTotal) {
      _priceInputCtrl.clear();
    }
  }

  double get _currentGrossBaseQty {
    if (_selectedProduct == null) return 0;
    if (_isWeightUnit) {
      final sumKg = _weighRows.fold<double>(0, (s, r) => s + r.grossKg);
      return (sumKg * 1000.0).roundToDouble();
    }
    return parseFormattedDecimal(_qtyDiscreteCtrl.text).clamp(0.0, 999999.0).roundToDouble();
  }

  double get _currentTareBaseQty {
    if (_selectedProduct == null || !_isWeightUnit || _includesCratePendingOwner) return 0;
    final sumKg = _weighRows.fold<double>(0, (s, r) => s + r.tareKg);
    return (sumKg * 1000.0).roundToDouble();
  }

  double get _currentRejectBaseQty {
    if (_selectedProduct == null) return 0;
    final raw = (_isWeightUnit
            ? parseKgDecimal(_rejectCtrl.text)
            : parseFormattedDecimal(_rejectCtrl.text))
        .clamp(0.0, 999999.0);
    return _isWeightUnit ? (raw * 1000.0).roundToDouble() : raw.roundToDouble();
  }

  double get _currentNetBaseQty {
    final net = _currentGrossBaseQty - _currentTareBaseQty - _currentRejectBaseQty;
    return net > 0 ? net : 0;
  }

  /// Berat bersih yang ditagihkan supplier:
  /// - Jika rijek dipotong supplier (`_rejectCutFromSupplier`), berat bayar = brutto - tara - rijek.
  /// - Jika rijek ditanggung toko (catat waste), berat bayar supplier tetap = brutto - tara!
  double get _currentBillableBaseQty {
    final billable = _rejectCutFromSupplier
        ? (_currentGrossBaseQty - _currentTareBaseQty - _currentRejectBaseQty)
        : (_currentGrossBaseQty - _currentTareBaseQty);
    return billable > 0 ? billable : 0;
  }

  int get _currentItemSubtotal {
    if (!_isOwner || _selectedProduct == null) return 0;
    final entered = parseFormattedInt(_priceInputCtrl.text);
    if (entered <= 0) return 0;
    if (_priceByTotal) return entered;
    final div = unitDivisor(_selectedProduct!.unit);
    final qtyUnit = _currentBillableBaseQty / div;
    return (qtyUnit * entered).round();
  }

  double get _currentItemUnitCost {
    if (!_isOwner || _selectedProduct == null) return 0;
    final div = unitDivisor(_selectedProduct!.unit);
    final qtyUnit = _currentNetBaseQty / div;
    if (qtyUnit <= 0) return 0;
    if (!_priceByTotal) return parseFormattedInt(_priceInputCtrl.text).toDouble();
    return _currentItemSubtotal / qtyUnit;
  }

  double _previewMovingAvgCost(PosProduct p, double addBaseQty, double newUnitCost) {
    if (newUnitCost <= 0) return p.cost;
    final div = unitDivisor(p.unit);
    final oldQty = p.stock / div;
    final addQty = addBaseQty / div;
    if (oldQty <= 0 || p.cost <= 0) return newUnitCost;
    return ((oldQty * p.cost) + (addQty * newUnitCost)) / (oldQty + addQty);
  }

  int get _draftGrandTotal => _draftItems.fold<int>(0, (s, e) => s + e.subtotal);

  int get _effectiveGrandTotal =>
      _draftItems.isNotEmpty ? _draftGrandTotal : _currentItemSubtotal;

  void _applyTarePreset(double kgPerRow) {
    setState(() {
      _includesCratePendingOwner = false;
      final txt = kgPerRow == 0
          ? '0'
          : (kgPerRow == kgPerRow.roundToDouble()
              ? '${kgPerRow.round()}'
              : kgPerRow.toStringAsFixed(1));
      for (final r in _weighRows) {
        r.tareCtrl.text = txt;
      }
    });
  }

  void _syncOwnerPaymentWithPreset() {
    if (!_isOwner) return;
    final tot = _effectiveGrandTotal;
    if (_ownerPayPreset == 'tf') {
      _cashCtrl.text = '0';
      _tfCtrl.text = formatIntThousands(tot);
    } else if (_ownerPayPreset == 'cash') {
      _cashCtrl.text = formatIntThousands(tot);
      _tfCtrl.text = '0';
    } else if (_ownerPayPreset == 'tempo') {
      _cashCtrl.text = '0';
      _tfCtrl.text = '0';
    }
  }

  PosPurchaseItem? _buildCurrentItem({bool showError = true}) {
    final p = _selectedProduct;
    if (p == null) {
      if (showError) PosToast.show(context, 'Pilih buah / produk terlebih dahulu.', isWarning: true);
      return null;
    }
    final net = _currentNetBaseQty;
    if (net <= 0) {
      if (showError) {
        PosToast.show(
          context,
          _isWeightUnit
              ? 'Isi berat timbangan (Kg) lebih besar dari potongan tare & rijek.'
              : 'Isi jumlah masuk (${p.unit}) lebih dari 0.',
          isWarning: true,
        );
      }
      return null;
    }
    final gross = _currentGrossBaseQty;
    final tare = _currentTareBaseQty;
    final reject = _currentRejectBaseQty;
    final parts = <String>[];
    if (_isWeightUnit) {
      if (_weighRows.length > 1) parts.add('${_weighRows.length} peti/box');
      if (tare > 0) parts.add('Tare ${formatQtyUnit(tare, p.unit)}');
      if (_includesCratePendingOwner) parts.add('Masih dgn krat (cek foto)');
    }
    if (reject > 0) {
      parts.add(
        'Rijek ${formatQtyUnit(reject, p.unit)}${_rejectCutFromSupplier ? " (potong supplier)" : " (waste)"}',
      );
    }

    return PosPurchaseItem(
      productId: p.id,
      productName: p.name,
      unit: p.unit,
      mode: 'universal',
      baseQty: net,
      unitCost: _isOwner ? _currentItemUnitCost : 0,
      subtotal: _isOwner ? _currentItemSubtotal : 0,
      detailNote: parts.join(' • '),
      grossBaseQty: gross,
      tareBaseQty: tare,
      rejectBaseQty: reject,
      includesCrate: _isWeightUnit && _includesCratePendingOwner,
    );
  }

  void _addCurrentItemToDraft() {
    final item = _buildCurrentItem(showError: true);
    if (item == null) return;
    final p = _selectedProduct!;
    final rej = _currentRejectBaseQty;
    if (rej > 0 && !_rejectCutFromSupplier) {
      _rottenWasteItems.add((
        product: p,
        wasteBaseQty: rej,
        unitCost: _isOwner ? _currentItemUnitCost : p.cost,
        note: _rejectNoteCtrl.text.trim(),
      ));
    }
    if (_isOwner) {
      final newSell = parseFormattedInt(_sellPriceCtrl.text).toDouble();
      if (newSell > 0 && (newSell - p.price).abs() > 0.5) {
        _sellingPriceUpdates[p.id] = newSell;
      }
    }
    setState(() {
      _draftItems.add(item);
      for (final r in _weighRows) {
        r.dispose();
      }
      _weighRows
        ..clear()
        ..add(_WeighRow(tare: '0'));
      _qtyDiscreteCtrl.text = '1';
      _rejectCtrl.text = '0';
      _includesCratePendingOwner = false;
      _priceInputCtrl.clear();
      _syncOwnerPaymentWithPreset();
    });
    NfMotion.tap();
    PosToast.show(context, '${item.productName} (${formatQtyUnit(item.baseQty, item.unit)}) masuk daftar faktur.');
  }

  Future<void> _addNewProductQuick() async {
    final beforeIds = widget.vm.products.map((e) => e.id).toSet();
    final created = await PosProductFormSheet.show(context, vm: widget.vm);
    if (created == true && mounted) {
      final newlyAdded = firstOrNullOf(
        widget.vm.products.where((e) => !beforeIds.contains(e.id)),
      );
      if (newlyAdded != null) {
        setState(() {
          _selectedProduct = newlyAdded;
          _prefillForSelectedProduct();
        });
      }
    }
  }

  Future<void> _openSupplierPicker() async {
    final searchCtrl = TextEditingController();
    final picked = await NfMotion.showSmoothSheet<PosSupplier>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final q = searchCtrl.text.trim().toLowerCase();
          final allSups = widget.vm.suppliers.where((s) => !s.archived).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          final filtered = q.isEmpty
              ? allSups
              : allSups.where((s) {
                  return s.name.toLowerCase().contains(q) ||
                      s.picName.toLowerCase().contains(q) ||
                      s.phone.toLowerCase().contains(q) ||
                      s.commodities.toLowerCase().contains(q) ||
                      s.address.toLowerCase().contains(q);
                }).toList();

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            maxChildSize: 0.92,
            minChildSize: 0.50,
            builder: (_, sc) => Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.viewInsetsOf(ctx).bottom + 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pilih Supplier / Petani (${filtered.length})',
                          style: const TextStyle(fontSize: 15.2, fontWeight: FontWeight.w900),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _addQuickSupplierDialog();
                        },
                        icon: const Icon(Icons.add_business_rounded, size: 17),
                        label: const Text('Baru', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    onChanged: (_) => setS(() {}),
                    decoration: InputDecoration(
                      hintText: 'Cari nama agen, PIC, HP, atau komoditas...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                searchCtrl.clear();
                                setS(() {});
                              },
                              icon: const Icon(Icons.close_rounded, size: 16),
                            )
                          : null,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Supplier tidak ditemukan.',
                                  style: TextStyle(color: muted, fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    await _addQuickSupplierDialog(initialName: searchCtrl.text.trim());
                                  },
                                  icon: const Icon(Icons.add_rounded),
                                  label: const Text('Tambah Supplier Baru'),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            controller: sc,
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final s = filtered[i];
                              final selected = _selectedSupplier?.id == s.id;
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => Navigator.pop(ctx, s),
                                child: PosCard(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  radius: 14,
                                  borderColor: selected ? _accent.withValues(alpha: 0.7) : null,
                                  tintColor: selected
                                      ? _accent.withValues(alpha: isDark ? 0.18 : 0.08)
                                      : null,
                                  child: Row(
                                    children: [
                                      const PosSquircleIcon(
                                        icon: Icons.storefront_rounded,
                                        color: _accent,
                                        size: 36,
                                        iconSize: 18,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              s.name,
                                              style: const TextStyle(
                                                fontSize: 13.2,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            if (s.picName.isNotEmpty || s.phone.isNotEmpty)
                                              Text(
                                                [
                                                  if (s.picName.isNotEmpty) 'PIC: ${s.picName}',
                                                  if (s.phone.isNotEmpty) s.phone,
                                                ].join(' • '),
                                                style: TextStyle(fontSize: 11, color: muted),
                                              ),
                                            if (s.commodities.isNotEmpty)
                                              Text(
                                                s.commodities,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10.6,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF0F766E),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (selected)
                                        const Icon(Icons.check_circle_rounded, color: _accent, size: 20),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked != null && mounted) {
      setState(() => _selectedSupplier = picked);
    }
  }

  Future<void> _addQuickSupplierDialog({String initialName = ''}) async {
    final nameCtrl = TextEditingController(text: initialName);
    final picCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          14,
          18,
          MediaQuery.viewInsetsOf(ctx).bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Tambah Supplier / Petani Baru',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Nama Agen / Supplier *',
                hintText: 'Mis. Agen Buah Pasar Induk',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: picCtrl,
              decoration: const InputDecoration(
                labelText: 'Nama PIC / Kontak (Opsional)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'No. WhatsApp (Opsional)',
                hintText: '08xxxxxxxxxx',
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Simpan Supplier',
              icon: Icons.check_rounded,
              height: 44,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final pic = picCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    nameCtrl.dispose();
    picCtrl.dispose();
    phoneCtrl.dispose();
    if (ok != true || name.isEmpty || !mounted) return;
    try {
      final created = await widget.vm.addQuickSupplier(
        name: name,
        picName: pic,
        phone: phone,
      );
      if (mounted) {
        setState(() => _selectedSupplier = created);
        PosToast.show(context, 'Supplier "${created.name}" ditambahkan!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openProductPicker() async {
    final searchCtrl = TextEditingController();
    final picked = await NfMotion.showSmoothSheet<PosProduct>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final q = searchCtrl.text.trim().toLowerCase();
          final all = widget.vm.products
              .where((p) => !p.isParcel && !p.isMadeToOrderJuice)
              .toList()
            ..sort((a, b) {
              if (a.active != b.active) return a.active ? -1 : 1;
              if ((a.stock < 0) != (b.stock < 0)) return a.stock < 0 ? -1 : 1;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          final items = q.isEmpty
              ? all
              : all.where((p) {
                  return p.name.toLowerCase().contains(q) ||
                      p.barcode.toLowerCase().contains(q) ||
                      p.category.toLowerCase().contains(q);
                }).toList();

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.84,
            maxChildSize: 0.94,
            minChildSize: 0.55,
            builder: (_, sc) => Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.viewInsetsOf(ctx).bottom + 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pilih Buah / Bahan (${items.length})',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    onChanged: (_) => setS(() {}),
                    decoration: InputDecoration(
                      hintText: 'Cari nama buah, bahan, atau kode PLU...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                searchCtrl.clear();
                                setS(() {});
                              },
                              icon: const Icon(Icons.close_rounded, size: 16),
                            )
                          : null,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      controller: sc,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final p = items[i];
                        final isMinus = p.stock < 0;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.pop(ctx, p),
                          child: PosCard(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            radius: 14,
                            borderColor: isMinus ? NfColors.danger.withValues(alpha: 0.45) : null,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              p.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13.2,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                          if (!p.active) ...[
                                            const SizedBox(width: 6),
                                            const PosStatusBadge(
                                              label: 'Arsip',
                                              color: Color(0xFF64748B),
                                              compact: true,
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(
                                        '${p.category} • Satuan: ${formatPriceUnitLabel(p.unit)} • Jual ${formatRupiah(p.price)}',
                                        style: TextStyle(fontSize: 10.8, color: muted),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PosStatusBadge(
                                  label: isMinus
                                      ? 'MINUS ${formatQtyUnit(p.stock, p.unit)}'
                                      : formatQtyUnit(p.stock, p.unit),
                                  color: isMinus ? NfColors.danger : const Color(0xFF0F766E),
                                  compact: true,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _selectedProduct = picked;
        _prefillForSelectedProduct();
      });
    }
  }

  Future<void> _pickPhoto(String slot, ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1200, imageQuality: 80);
      if (x == null) return;
      final raw = await x.readAsBytes();
      final compressed = await PosImageCompressor.compressToJpeg(
        raw,
        maxDimension: 960,
        initialQuality: 78,
        maxBytes: 200 * 1024,
      );
      if (!mounted) return;
      setState(() {
        if (slot == 'invoice') _invoicePhoto = compressed;
        if (slot == 'proof') _proofPhoto = compressed;
        if (slot == 'reject') _rejectPhoto = compressed;
      });
      final kb = (compressed.length / 1024).round().clamp(1, 9999);
      PosToast.show(context, 'Foto otomatis dikompresi ($kb KB) & siap diunggah!');
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal memilih foto: $e', isError: true);
    }
  }

  String _buildOwnerWaReportText(PosPurchase saved) {
    final buf = StringBuffer();
    buf.writeln('📦 *LAPORAN BONGKAR BARANG TOKO*');
    buf.writeln('Supplier: *${saved.supplierName}*');
    if (saved.invoiceNo.isNotEmpty && saved.invoiceNo != '-') {
      buf.writeln('No. Nota/SJ: ${saved.invoiceNo}');
    }
    buf.writeln('Diterima oleh: ${saved.staffName}');
    buf.writeln('');
    for (var i = 0; i < saved.effectiveItems.length; i++) {
      final it = saved.effectiveItems[i];
      final inv = firstOrNullOf(widget.vm.products.where((p) => p.id == it.productId));
      final sellStr = inv != null && inv.price > 0
          ? ' | Jual skrg: ${formatRupiah(inv.price)}/${formatPriceUnitLabel(it.unit)}'
          : '';
      buf.writeln(
        '${i + 1}. *${it.productName}*: ${formatQtyUnit(it.baseQty, it.unit)}${it.includesCrate ? ' _(masih dgn krat)_' : ''}$sellStr',
      );
      if (it.detailNote.isNotEmpty) {
        buf.writeln('   Catatan: ${it.detailNote}');
      }
    }
    if (saved.cashFromDrawer > 0) {
      buf.writeln('\n💵 Cash Laci Toko keluar: *${formatRupiah(saved.cashFromDrawer)}*');
    } else {
      buf.writeln('\n💳 Pembayaran: *Menunggu Owner*');
    }
    buf.writeln('\nMohon cek foto timbangan di NutriFresh Office/POS untuk isi harga beli & konfirmasi harga jualnya ya Pak/Bu 🙏');
    return buf.toString();
  }

  Future<void> _showPostSaveStaffSheet(PosPurchase saved) async {
    final msg = _buildOwnerWaReportText(saved);
    final ownerWa = phoneToWa62(widget.vm.settings.waNumber);
    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.paddingOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: PosSquircleIcon(
                icon: Icons.mark_chat_read_rounded,
                color: Color(0xFF15803D),
                size: 52,
                iconSize: 26,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Bongkaran Tersimpan & Notif Terkirim ke Owner!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'Stok buah langsung bertambah di kasir. Owner sudah menerima notifikasi di NutriFresh Office & POS untuk melengkapi harga beli dan harga jual.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Lapor Berat & Tanya Harga Jual via WA',
              icon: Icons.chat_rounded,
              height: 46,
              colors: const [Color(0xFF16A34A), Color(0xFF15803D)],
              onTap: () async {
                final uri = Uri.parse(
                  ownerWa.isNotEmpty
                      ? 'https://wa.me/$ownerWa?text=${Uri.encodeComponent(msg)}'
                      : 'https://wa.me/?text=${Uri.encodeComponent(msg)}',
                );
                await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: msg));
                PosToast.show(ctx, 'Rincian berat disalin ke clipboard.');
                Navigator.pop(ctx);
              },
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Salin Teks Saja & Tutup', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    final itemsToSave = <PosPurchaseItem>[..._draftItems];
    final wasteToSave =
        <({PosProduct product, double wasteBaseQty, double unitCost, String note})>[
      ..._rottenWasteItems,
    ];
    final sellUpdates = Map<String, double>.from(_sellingPriceUpdates);

    if (itemsToSave.isEmpty) {
      final single = _buildCurrentItem(showError: true);
      if (single == null) return;
      itemsToSave.add(single);
      final p = _selectedProduct!;
      final rej = _currentRejectBaseQty;
      if (rej > 0 && !_rejectCutFromSupplier) {
        wasteToSave.add((
          product: p,
          wasteBaseQty: rej,
          unitCost: _isOwner ? _currentItemUnitCost : p.cost,
          note: _rejectNoteCtrl.text.trim(),
        ));
      }
      if (_isOwner) {
        final newSell = parseFormattedInt(_sellPriceCtrl.text).toDouble();
        if (newSell > 0 && (newSell - p.price).abs() > 0.5) {
          sellUpdates[p.id] = newSell;
        }
      }
    }

    final isPending = !_isOwner;
    final grandTotal = itemsToSave.fold<int>(0, (s, e) => s + e.subtotal);
    if (!isPending && grandTotal <= 0) {
      PosToast.show(context, 'Isi harga beli (> Rp 0) sebelum menyimpan faktur Owner.', isWarning: true);
      return;
    }

    int cashVal = 0;
    int tfVal = 0;
    if (isPending) {
      cashVal = _staffPaidCashDrawer ? parseFormattedInt(_cashCtrl.text) : 0;
      tfVal = 0;
    } else {
      if (_ownerPayPreset == 'tf') {
        tfVal = grandTotal;
      } else if (_ownerPayPreset == 'cash') {
        cashVal = grandTotal;
      } else if (_ownerPayPreset == 'tempo') {
        cashVal = 0;
        tfVal = 0;
      } else {
        cashVal = parseFormattedInt(_cashCtrl.text);
        tfVal = parseFormattedInt(_tfCtrl.text);
      }
    }

    setState(() => _saving = true);
    try {
      final saved = await widget.vm.submitSmartPurchase(
        items: itemsToSave,
        supplierName: _selectedSupplier?.name ?? 'Pasar Induk / Petani Umum',
        invoiceNo: _invoiceNoCtrl.text,
        purchaseDate: _purchaseDate,
        cashFromDrawer: cashVal,
        transferByOwner: tfVal,
        dueDate: _dueDateCtrl.text,
        rejectNote: _rejectNoteCtrl.text,
        pendingOwnerPricing: isPending,
        sellingPriceUpdates: sellUpdates,
        invoicePhotoBytes: _invoicePhoto,
        proofPhotoBytes: _proofPhoto,
        rejectPhotoBytes: _rejectPhoto,
        rottenWasteItems: wasteToSave,
      );
      if (!mounted) return;
      NfMotion.success();
      if (isPending) {
        await _showPostSaveStaffSheet(saved);
      } else {
        PosToast.show(
          context,
          'Faktur kulakan ${saved.supplierName} (${formatRupiah(saved.totalCost)} • ${saved.paymentStatus}) tersimpan!',
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _photoTile({
    required String label,
    required Uint8List? bytes,
    required VoidCallback onCamera,
    required VoidCallback onGallery,
    required VoidCallback onClear,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: color),
            ),
            const SizedBox(height: 6),
            if (bytes != null) ...[
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(bytes, height: 48, width: double.infinity, fit: BoxFit.cover),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: InkWell(
                      onTap: onClear,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close_rounded, color: Colors.white, size: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ] else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  InkWell(
                    onTap: onCamera,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(Icons.camera_alt_rounded, size: 20, color: color),
                    ),
                  ),
                  InkWell(
                    onTap: onGallery,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(Icons.photo_library_rounded, size: 20, color: color),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final p = _selectedProduct;
    final netBase = _currentNetBaseQty;
    final unitLbl = p != null ? formatPriceUnitLabel(p.unit) : 'Kg';
    final totalNow = _effectiveGrandTotal;
    final cashSplit = parseFormattedInt(_cashCtrl.text);
    final tfSplit = parseFormattedInt(_tfCtrl.text);
    final sisaTempo = _ownerPayPreset == 'tempo'
        ? totalNow
        : (_ownerPayPreset == 'split'
            ? (totalNow - cashSplit - tfSplit).clamp(0, totalNow)
            : 0);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.94,
      maxChildSize: 0.97,
      minChildSize: 0.65,
      builder: (_, sc) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Column(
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
                const SizedBox(height: 8),
                Row(
                  children: [
                    const PosSquircleIcon(
                      icon: Icons.local_shipping_rounded,
                      color: _accent,
                      size: 38,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isOwner
                                ? 'Kulakan & Bongkar Barang'
                                : 'Terima Barang & Timbang Bongkaran',
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            _isOwner
                                ? '1 Form Universal + Tare (Karton, Peti, Kiloan & Bijian)'
                                : 'Input berat/qty + foto timbangan • Harga otomatis diisi Owner',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => PosPurchaseHistorySheet.show(context, vm: vm),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                      ),
                      icon: const Icon(Icons.history_rounded, size: 15),
                      label: Text(
                        vm.isStrictOwner && vm.pendingOwnerPurchasesCount > 0
                            ? 'Riwayat (${vm.pendingOwnerPurchasesCount})'
                            : 'Riwayat',
                        style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              controller: sc,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                // 1. SUPPLIER BER-PENCARIAN + NO. NOTA + TANGGAL
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Supplier / Petani *',
                        style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: _openSupplierPicker,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.05)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white12
                                        : Colors.black.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.search_rounded, size: 18, color: _accent),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _selectedSupplier?.name ?? 'Pilih / Cari Supplier...',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.2,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    const Icon(Icons.unfold_more_rounded, size: 18),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _addQuickSupplierDialog,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                            label: const Text('Baru', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                      if (_selectedSupplier != null && _selectedSupplier!.hasDetailStrip) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.07),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_selectedSupplier!.picName.isNotEmpty ||
                                  _selectedSupplier!.address.isNotEmpty)
                                Text(
                                  [
                                    if (_selectedSupplier!.picName.isNotEmpty)
                                      'PIC: ${_selectedSupplier!.picName}',
                                    if (_selectedSupplier!.address.isNotEmpty)
                                      _selectedSupplier!.address,
                                  ].join(' • '),
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              if (_selectedSupplier!.phone.isNotEmpty ||
                                  (_isOwner && _selectedSupplier!.bankAccount.isNotEmpty)) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (_selectedSupplier!.phone.isNotEmpty)
                                      PosPillChip(
                                        label: 'WA ${_selectedSupplier!.phone}',
                                        icon: Icons.chat_rounded,
                                        selected: true,
                                        compact: true,
                                        color: const Color(0xFF15803D),
                                        onTap: () => launchUrl(
                                          Uri.parse('https://wa.me/${phoneToWa62(_selectedSupplier!.phone)}'),
                                          mode: LaunchMode.externalApplication,
                                        ),
                                      ),
                                    if (_isOwner && _selectedSupplier!.bankAccount.isNotEmpty)
                                      PosPillChip(
                                        label:
                                            'Salin ${_selectedSupplier!.bankName} ${_selectedSupplier!.bankAccount}',
                                        icon: Icons.copy_rounded,
                                        selected: false,
                                        compact: true,
                                        color: const Color(0xFF0284C7),
                                        onTap: () {
                                          Clipboard.setData(
                                            ClipboardData(text: _selectedSupplier!.bankAccount),
                                          );
                                          PosToast.show(context, 'No. rekening supplier disalin.');
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _invoiceNoCtrl,
                              decoration: const InputDecoration(
                                labelText: 'No. Nota / Surat Jalan',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: InkWell(
                              onTap: () async {
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: _purchaseDate,
                                  firstDate: DateTime(2024),
                                  lastDate: DateTime(2032),
                                );
                                if (d != null && mounted) setState(() => _purchaseDate = d);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Tanggal',
                                  isDense: true,
                                ),
                                child: Text(
                                  '${_purchaseDate.day}/${_purchaseDate.month}/${_purchaseDate.year}',
                                  style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 2. KARTU INPUT BARANG UNIVERSAL (1 FORM ADAPTIF + TARE)
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 18,
                  tintColor: _accent.withValues(alpha: isDark ? 0.10 : 0.04),
                  borderColor: _accent.withValues(alpha: 0.30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: _openProductPicker,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: isDark ? NfColors.cardDark : Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: (p != null && p.stock < 0)
                                        ? NfColors.danger.withValues(alpha: 0.65)
                                        : _accent.withValues(alpha: 0.40),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.search_rounded, size: 18, color: _accent),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p?.name ?? 'Pilih Buah / Bahan...',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13.4,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          if (p != null)
                                            Text(
                                              p.stock < 0
                                                  ? 'MINUS ${formatQtyUnit(p.stock, p.unit)} — otomatis lunas saat disimpan'
                                                  : 'Stok saat ini: ${formatQtyUnit(p.stock, p.unit)} • Satuan $unitLbl',
                                              style: TextStyle(
                                                fontSize: 10.6,
                                                fontWeight: FontWeight.w700,
                                                color: p.stock < 0 ? NfColors.danger : muted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.unfold_more_rounded, size: 18),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (vm.canManageProducts) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _addNewProductQuick,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Produk', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ],
                      ),

                      const SizedBox(height: 12),

                      if (_isWeightUnit) ...[
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Timbangan Bruto & Potongan Wadah (Tare)',
                                style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                setState(() {
                                  final lastTare = _weighRows.isNotEmpty
                                      ? _weighRows.last.tareCtrl.text
                                      : '0';
                                  _weighRows.add(_WeighRow(tare: lastTare));
                                });
                              },
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: _accent,
                              ),
                              icon: const Icon(Icons.add_box_outlined, size: 16),
                              label: const Text('+ Peti/Box', style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (var i = 0; i < _weighRows.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Row(
                              children: [
                                if (_weighRows.length > 1)
                                  Container(
                                    width: 24,
                                    alignment: Alignment.center,
                                    child: Text(
                                      '#${i + 1}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _weighRows[i].grossCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(_syncOwnerPaymentWithPreset),
                                    decoration: const InputDecoration(
                                      labelText: 'Bruto Timbang (Kg) *',
                                      hintText: 'Mis. 5.255',
                                      isDense: true,
                                    ),
                                    style: const TextStyle(fontWeight: FontWeight.w900),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: _weighRows[i].tareCtrl,
                                    enabled: !_includesCratePendingOwner,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(_syncOwnerPaymentWithPreset),
                                    decoration: InputDecoration(
                                      labelText: _includesCratePendingOwner ? 'Krat (Owner)' : 'Tare Wadah (Kg)',
                                      hintText: '0',
                                      isDense: true,
                                    ),
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                if (_weighRows.length > 1)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setState(() {
                                        final rem = _weighRows.removeAt(i);
                                        rem.dispose();
                                        _syncOwnerPaymentWithPreset();
                                      });
                                    },
                                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 19, color: NfColors.danger),
                                  ),
                              ],
                            ),
                          ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final pr in const [
                                (lbl: 'Tanpa Tare (0)', v: 0.0),
                                (lbl: 'Krat 0.7 Kg', v: 0.7),
                                (lbl: 'Kardus 1.2 Kg', v: 1.2),
                                (lbl: 'Keranjang 1.5 Kg', v: 1.5),
                                (lbl: 'Peti Kayu 5 Kg', v: 5.0),
                              ]) ...[
                                PosPillChip(
                                  label: pr.lbl,
                                  selected: !_includesCratePendingOwner &&
                                      _weighRows.isNotEmpty &&
                                      (_weighRows.first.tareKg - pr.v).abs() < 0.01,
                                  compact: true,
                                  color: const Color(0xFF0284C7),
                                  onTap: () => _applyTarePreset(pr.v),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () => setState(() {
                            _includesCratePendingOwner = !_includesCratePendingOwner;
                            if (_includesCratePendingOwner) {
                              for (final r in _weighRows) {
                                r.tareCtrl.text = '0';
                              }
                            }
                          }),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  _includesCratePendingOwner
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 20,
                                  color: _includesCratePendingOwner ? _accent : muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Masih ditimbang bersama krat/box (biar Owner potong tare dari foto timbangan)',
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: _includesCratePendingOwner ? FontWeight.w800 : FontWeight.w600,
                                      color: _includesCratePendingOwner ? const Color(0xFFB45309) : muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else ...[
                        TextField(
                          controller: _qtyDiscreteCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(_syncOwnerPaymentWithPreset),
                          decoration: InputDecoration(
                            labelText: 'Jumlah Masuk ($unitLbl) *',
                            hintText: 'Mis. 25',
                            suffixText: unitLbl,
                            isDense: true,
                          ),
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                        ),
                      ],

                      const SizedBox(height: 8),

                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _rejectCtrl,
                              keyboardType: TextInputType.numberWithOptions(decimal: _isWeightUnit),
                              onChanged: (_) => setState(_syncOwnerPaymentWithPreset),
                              decoration: InputDecoration(
                                labelText: 'Buah Rijek / Busuk ($unitLbl)',
                                hintText: '0',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: PosPillChip(
                              label: _rejectCutFromSupplier
                                  ? 'Rijek: Potong Nota Supplier'
                                  : 'Rijek: Catat Waste Toko',
                              selected: !_rejectCutFromSupplier,
                              compact: true,
                              color: NfColors.danger,
                              onTap: () => setState(() => _rejectCutFromSupplier = !_rejectCutFromSupplier),
                            ),
                          ),
                        ],
                      ),

                      if (_isOwner) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            PosPillChip(
                              label: 'Harga / $unitLbl',
                              selected: !_priceByTotal,
                              compact: true,
                              color: const Color(0xFF0F766E),
                              onTap: () => setState(() {
                                _priceByTotal = false;
                                _syncOwnerPaymentWithPreset();
                              }),
                            ),
                            const SizedBox(width: 6),
                            PosPillChip(
                              label: 'Total Beli (Rp)',
                              selected: _priceByTotal,
                              compact: true,
                              color: const Color(0xFF0F766E),
                              onTap: () => setState(() {
                                _priceByTotal = true;
                                _syncOwnerPaymentWithPreset();
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _priceInputCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                onChanged: (_) => setState(_syncOwnerPaymentWithPreset),
                                decoration: InputDecoration(
                                  labelText: _priceByTotal
                                      ? 'Total Beli Item Ini *'
                                      : 'Harga Beli / $unitLbl *',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                ),
                                style: const TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _sellPriceCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Harga Jual / $unitLbl',
                                  prefixText: 'Rp ',
                                  isDense: true,
                                ),
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 10),

                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark ? NfColors.cardDark : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p == null
                                        ? 'Pilih produk dulu'
                                        : 'Netto Masuk: +${formatQtyUnit(netBase, p.unit)}${_isOwner && _currentItemSubtotal > 0 ? " • ${formatRupiah(_currentItemSubtotal)}" : ""}',
                                    style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                                  ),
                                  if (p != null) ...[
                                    Text(
                                      'Stok Akhir: ${formatQtyUnit(p.stock + netBase, p.unit)}${p.stock < 0 && (p.stock + netBase) >= 0 ? " (LUNASI MINUS ✓)" : ""}',
                                      style: TextStyle(
                                        fontSize: 10.8,
                                        fontWeight: FontWeight.w800,
                                        color: (p.stock < 0 && (p.stock + netBase) >= 0)
                                            ? const Color(0xFF15803D)
                                            : muted,
                                      ),
                                    ),
                                    if (_isOwner && _currentItemUnitCost > 0) ...[
                                      Builder(
                                        builder: (_) {
                                          final avg = _previewMovingAvgCost(p, netBase, _currentItemUnitCost);
                                          final sell = parseFormattedInt(_sellPriceCtrl.text);
                                          final mPct = sell > 0
                                              ? (((sell - _currentItemUnitCost) / sell) * 100)
                                                  .toStringAsFixed(0)
                                              : '0';
                                          return Text(
                                            'HPP Baru: ${formatRupiah(_currentItemUnitCost)} • Rata2: ${formatRupiah(avg)} • Margin $mPct%',
                                            style: const TextStyle(
                                              fontSize: 10.4,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F766E),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: _addCurrentItemToDraft,
                              style: FilledButton.styleFrom(
                                backgroundColor: _accent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
                              label: const Text('+ Daftar', style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 3. DAFTAR BARANG DI FAKTUR
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Daftar Barang di Faktur (${_draftItems.length})',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                            ),
                          ),
                          if (_isOwner)
                            Text(
                              formatRupiah(_draftGrandTotal),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: _accent,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_draftItems.isEmpty)
                        Text(
                          'Isi 1 barang di atas lalu langsung klik Simpan (atau klik "+ Daftar" untuk beberapa barang dalam 1 surat jalan).',
                          style: TextStyle(fontSize: 11.2, color: muted),
                        )
                      else
                        for (var i = 0; i < _draftItems.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${i + 1}. ${_draftItems[i].productName} • ${formatQtyUnit(_draftItems[i].baseQty, _draftItems[i].unit)}',
                                        style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900),
                                      ),
                                      if (_draftItems[i].detailNote.isNotEmpty)
                                        Text(
                                          _draftItems[i].detailNote,
                                          style: TextStyle(fontSize: 10.6, color: muted),
                                        ),
                                    ],
                                  ),
                                ),
                                if (_isOwner)
                                  Text(
                                    formatRupiah(_draftItems[i].subtotal),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                                  ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() {
                                      _draftItems.removeAt(i);
                                      _syncOwnerPaymentWithPreset();
                                    });
                                  },
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 4. PEMBAYARAN
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_isOwner) ...[
                        const Text(
                          'Pembayaran di Toko',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: PosPillChip(
                                label: 'Dibayar Owner',
                                icon: Icons.account_balance_rounded,
                                selected: !_staffPaidCashDrawer,
                                color: const Color(0xFF0284C7),
                                onTap: () => setState(() {
                                  _staffPaidCashDrawer = false;
                                  _cashCtrl.text = '0';
                                }),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: PosPillChip(
                                label: 'Ada Cash Laci Toko',
                                icon: Icons.payments_rounded,
                                selected: _staffPaidCashDrawer,
                                color: const Color(0xFF15803D),
                                onTap: () => setState(() => _staffPaidCashDrawer = true),
                              ),
                            ),
                          ],
                        ),
                        if (_staffPaidCashDrawer) ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _cashCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [NfThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Nominal Uang Cash Laci yang Dikeluarkan',
                              hintText: 'Mis. bayar sopir / DP tunai / lunas tunai',
                              prefixText: 'Rp ',
                              isDense: true,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Otomatis tercatat di Kas Keluar shift kasir agar uang laci cocok, dan otomatis diperhitungkan saat Owner isi harga beli di Office.',
                            style: TextStyle(fontSize: 10.6, color: muted),
                          ),
                        ],
                      ] else ...[
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Sumber Pembayaran (Bisa Split)',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                              ),
                            ),
                            PosStatusBadge(
                              label: sisaTempo > 0 ? 'TEMPO' : 'LUNAS',
                              color: sisaTempo > 0 ? NfColors.danger : const Color(0xFF15803D),
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            PosPillChip(
                              label: 'Lunas TF Owner',
                              icon: Icons.account_balance_rounded,
                              selected: _ownerPayPreset == 'tf',
                              compact: true,
                              color: const Color(0xFF0284C7),
                              onTap: () => setState(() {
                                _ownerPayPreset = 'tf';
                                _syncOwnerPaymentWithPreset();
                              }),
                            ),
                            PosPillChip(
                              label: 'Lunas Cash Laci',
                              icon: Icons.payments_rounded,
                              selected: _ownerPayPreset == 'cash',
                              compact: true,
                              color: const Color(0xFF15803D),
                              onTap: () => setState(() {
                                _ownerPayPreset = 'cash';
                                _syncOwnerPaymentWithPreset();
                              }),
                            ),
                            PosPillChip(
                              label: 'Full Tempo',
                              icon: Icons.hourglass_bottom_rounded,
                              selected: _ownerPayPreset == 'tempo',
                              compact: true,
                              color: NfColors.danger,
                              onTap: () => setState(() {
                                _ownerPayPreset = 'tempo';
                                _syncOwnerPaymentWithPreset();
                              }),
                            ),
                            PosPillChip(
                              label: 'Split Bayar',
                              icon: Icons.call_split_rounded,
                              selected: _ownerPayPreset == 'split',
                              compact: true,
                              color: const Color(0xFF7C3AED),
                              onTap: () => setState(() => _ownerPayPreset = 'split'),
                            ),
                          ],
                        ),
                        if (_ownerPayPreset == 'split') ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _cashCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: const [NfThousandsInputFormatter()],
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Cash Laci',
                                    prefixText: 'Rp ',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _tfCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: const [NfThousandsInputFormatter()],
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'TF Owner',
                                    prefixText: 'Rp ',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (sisaTempo > 0) ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _dueDateCtrl,
                            readOnly: true,
                            onTap: () async {
                              final d = await showDatePicker(
                                context: context,
                                initialDate: DateTime.now().add(const Duration(days: 7)),
                                firstDate: DateTime.now(),
                                lastDate: DateTime(2032),
                              );
                              if (d != null && mounted) {
                                setState(() {
                                  _dueDateCtrl.text =
                                      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                                });
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Jatuh Tempo (${formatRupiah(sisaTempo)}) *',
                              prefixIcon: const Icon(Icons.event_rounded, size: 18),
                              isDense: true,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // 5. FOTO TIMBANGAN / NOTA + BUKTI + RIJEK (AUTO-COMPRESS)
                Row(
                  children: [
                    _photoTile(
                      label: 'Foto Timbang/Nota',
                      bytes: _invoicePhoto,
                      onCamera: () => _pickPhoto('invoice', ImageSource.camera),
                      onGallery: () => _pickPhoto('invoice', ImageSource.gallery),
                      onClear: () => setState(() => _invoicePhoto = null),
                      color: const Color(0xFF0F766E),
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _photoTile(
                      label: 'Bukti Bayar',
                      bytes: _proofPhoto,
                      onCamera: () => _pickPhoto('proof', ImageSource.camera),
                      onGallery: () => _pickPhoto('proof', ImageSource.gallery),
                      onClear: () => setState(() => _proofPhoto = null),
                      color: const Color(0xFF0284C7),
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    _photoTile(
                      label: 'Buah Rijek',
                      bytes: _rejectPhoto,
                      onCamera: () => _pickPhoto('reject', ImageSource.camera),
                      onGallery: () => _pickPhoto('reject', ImageSource.gallery),
                      onClear: () => setState(() => _rejectPhoto = null),
                      color: NfColors.danger,
                      isDark: isDark,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _rejectNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Bongkaran / Rijek (Opsional)',
                    hintText: 'Mis. Anggur masih ditimbang dengan krat putih',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),

          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 14,
            ),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              border: Border(
                top: BorderSide(
                  color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08),
                ),
              ),
            ),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(82, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PosGradientButton(
                    label: _isOwner
                        ? 'Simpan Faktur (${formatRupiah(totalNow)})'
                        : 'Kirim Bongkaran & Notif Owner',
                    icon: _isOwner ? Icons.check_circle_rounded : Icons.notifications_active_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 46,
                    loading: _saving,
                    onTap: _saving ? null : _submit,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal **Riwayat Kulakan** (filter `Menunggu Harga`, pelunasan Tempo, foto zoom, & tombol Lengkapi Harga Owner).
class PosPurchaseHistorySheet extends StatefulWidget {
  const PosPurchaseHistorySheet({
    super.key,
    required this.vm,
    this.initialStatusFilter = 'ALL',
  });

  final PosViewModel vm;
  final String initialStatusFilter;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    String initialStatusFilter = 'ALL',
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosPurchaseHistorySheet(
          vm: vm,
          initialStatusFilter: initialStatusFilter,
        ),
      );

  @override
  State<PosPurchaseHistorySheet> createState() => _PosPurchaseHistorySheetState();
}

class _PosPurchaseHistorySheetState extends State<PosPurchaseHistorySheet> {
  static const Color _accent = Color(0xFFD97706);
  late String _statusFilter;
  final _searchCtrl = TextEditingController();
  String _search = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _statusFilter = widget.initialStatusFilter;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openPhotoZoom(String url, String title) {
    if (url.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.network(url, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> _settle(PosPurchase pur) async {
    final ok = await showPosConfirmSheet(
      context,
      title: 'Lunasi Tagihan Tempo?',
      message:
          'Tandai faktur ${pur.supplierName} (${pur.productName} • ${formatRupiah(pur.totalCost)}) sebagai LUNAS hari ini? Status Hutang & Buku Kas NutriFresh Office otomatis ikut diperbarui.',
      confirmLabel: 'Ya, Tandai Lunas',
      icon: Icons.check_circle_rounded,
      color: const Color(0xFF15803D),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.vm.settleTempoPurchase(pur);
      if (mounted) {
        PosToast.show(context, 'Tagihan tempo ${pur.supplierName} LUNAS & tersinkron ke Office!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _voidPurchase(PosPurchase pur) async {
    final reasonCtrl = TextEditingController();
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.viewInsetsOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Batalkan (VOID) Faktur Kulakan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: NfColors.danger),
            ),
            const SizedBox(height: 6),
            Text(
              'Faktur ${pur.id} (${pur.supplierName} • ${pur.effectiveItems.length} item) akan di-VOID dan stok masuk otomatis dikembalikan.',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Alasan Pembatalan (Wajib) *',
                hintText: 'Mis. Salah input berat / dobel faktur',
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Konfirmasi VOID Kulakan',
              icon: Icons.block_rounded,
              height: 44,
              colors: const [Color(0xFFDC2626), Color(0xFFB91C1C)],
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true || reason.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.vm.voidPurchaseRecord(pur, reason: reason);
      if (mounted) PosToast.show(context, 'Kulakan ${pur.id} di-VOID & stok dikembalikan!');
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, sc) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final isOwner = vm.isStrictOwner;
          final canSeeHpp = vm.canSeeHpp;
          final pendingCount = vm.pendingOwnerPurchasesCount;
          final ql = _search.trim().toLowerCase();

          final filtered = vm.purchases.where((p) {
            if (_statusFilter == 'PENDING' && !p.isPendingOwner) return false;
            if (_statusFilter == 'TEMPO' &&
                (p.isVoided || p.isPendingOwner || p.paymentStatus.toLowerCase() != 'tempo')) {
              return false;
            }
            if (_statusFilter == 'LUNAS' &&
                (p.isVoided || p.isPendingOwner || p.paymentStatus.toLowerCase() == 'tempo')) {
              return false;
            }
            if (_statusFilter == 'VOID' && !p.isVoided) return false;
            if (ql.isNotEmpty) {
              final hit = p.supplierName.toLowerCase().contains(ql) ||
                  p.productName.toLowerCase().contains(ql) ||
                  p.invoiceNo.toLowerCase().contains(ql) ||
                  p.staffName.toLowerCase().contains(ql) ||
                  p.effectiveItems.any((it) => it.productName.toLowerCase().contains(ql));
              if (!hit) return false;
            }
            return true;
          }).toList();

          return ListView(
            controller: sc,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.viewInsetsOf(context).bottom + 28),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.history_rounded, color: _accent, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Riwayat Kulakan (${filtered.length})',
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Verifikasi harga Owner, foto timbangan, tempo & VOID',
                          style: TextStyle(fontSize: 10.8, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _search = v),
                decoration: InputDecoration(
                  hintText: 'Cari supplier, buah, staf, atau no. nota...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _search = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 16),
                        )
                      : null,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final f in [
                      ('ALL', 'Semua', const Color(0xFF0F766E)),
                      ('PENDING', 'Menunggu Harga ($pendingCount)', _accent),
                      ('TEMPO', 'Tempo', NfColors.danger),
                      ('LUNAS', 'Lunas', const Color(0xFF15803D)),
                      ('VOID', 'VOID', const Color(0xFF64748B)),
                    ]) ...[
                      PosPillChip(
                        label: f.$2,
                        selected: _statusFilter == f.$1,
                        compact: true,
                        color: f.$3,
                        onTap: () => setState(() => _statusFilter = f.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (filtered.isEmpty)
                const PosEmptyCard(
                  icon: Icons.inventory_2_outlined,
                  title: 'Belum ada riwayat kulakan',
                  subtitle: 'Coba ubah filter status atau kata kunci pencarian.',
                  color: _accent,
                )
              else
                for (final pur in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      borderColor: pur.isPendingOwner
                          ? _accent.withValues(alpha: 0.55)
                          : (pur.isVoided ? NfColors.danger.withValues(alpha: 0.35) : null),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pur.supplierName,
                                      style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900),
                                    ),
                                    Text(
                                      '${formatDateTimeId(pur.date)} • ${pur.staffName}${pur.invoiceNo != '-' ? ' • ${pur.invoiceNo}' : ''}',
                                      style: TextStyle(fontSize: 10.6, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              PosStatusBadge(
                                label: pur.isVoided
                                    ? 'VOID'
                                    : (pur.isPendingOwner ? 'Tunggu Harga' : pur.paymentStatus),
                                color: pur.isVoided
                                    ? const Color(0xFF64748B)
                                    : (pur.isPendingOwner
                                        ? _accent
                                        : (pur.paymentStatus.toLowerCase() == 'tempo'
                                            ? NfColors.danger
                                            : const Color(0xFF15803D))),
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          for (final it in pur.effectiveItems)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text(
                                '• ${it.productName} (${formatQtyUnit(it.baseQty, it.unit)})${it.includesCrate ? " ⚠️ dgn krat" : ""}${canSeeHpp && it.subtotal > 0 ? " • ${formatRupiah(it.subtotal)}" : ""}',
                                style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
                              ),
                            ),
                          if (pur.cashFromDrawer > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '💵 Cash Laci Toko: ${formatRupiah(pur.cashFromDrawer)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ),
                          if (canSeeHpp && !pur.isPendingOwner)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Total: ${formatRupiah(pur.totalCost)}${pur.transferByOwner > 0 ? " • TF ${formatRupiah(pur.transferByOwner)}" : ""}${pur.tempoAmount > 0 ? " • Tempo ${formatRupiah(pur.tempoAmount)} (JT ${pur.dueDate})" : ""}',
                                style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted),
                              ),
                            ),
                          if (pur.invoicePhotoUrl.isNotEmpty ||
                              pur.paymentProofUrl.isNotEmpty ||
                              pur.rejectPhotoUrl.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (pur.invoicePhotoUrl.isNotEmpty)
                                  PosPillChip(
                                    label: 'Foto Timbang/Nota',
                                    icon: Icons.photo_rounded,
                                    selected: false,
                                    compact: true,
                                    color: const Color(0xFF0F766E),
                                    onTap: () => _openPhotoZoom(pur.invoicePhotoUrl, 'Foto Timbang / Nota'),
                                  ),
                                if (pur.paymentProofUrl.isNotEmpty)
                                  PosPillChip(
                                    label: 'Bukti Bayar',
                                    icon: Icons.receipt_rounded,
                                    selected: false,
                                    compact: true,
                                    color: const Color(0xFF0284C7),
                                    onTap: () => _openPhotoZoom(pur.paymentProofUrl, 'Bukti Pembayaran'),
                                  ),
                                if (pur.rejectPhotoUrl.isNotEmpty)
                                  PosPillChip(
                                    label: 'Foto Rijek',
                                    icon: Icons.report_problem_rounded,
                                    selected: false,
                                    compact: true,
                                    color: NfColors.danger,
                                    onTap: () => _openPhotoZoom(pur.rejectPhotoUrl, 'Foto Buah Rijek'),
                                  ),
                              ],
                            ),
                          ],
                          if (isOwner && !pur.isVoided) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (pur.isPendingOwner)
                                  PosPillChip(
                                    label: 'Lengkapi Harga & Tare',
                                    icon: Icons.price_check_rounded,
                                    selected: true,
                                    compact: true,
                                    color: _accent,
                                    onTap: _busy
                                        ? () {}
                                        : () => PosVerifyPendingPurchaseSheet.show(
                                              context,
                                              vm: vm,
                                              purchase: pur,
                                            ),
                                  ),
                                if (!pur.isPendingOwner &&
                                    pur.paymentStatus.toLowerCase() == 'tempo')
                                  PosPillChip(
                                    label: 'Lunasi Tempo',
                                    icon: Icons.check_circle_rounded,
                                    selected: true,
                                    compact: true,
                                    color: const Color(0xFF15803D),
                                    onTap: _busy ? () {} : () => _settle(pur),
                                  ),
                                PosPillChip(
                                  label: 'VOID',
                                  icon: Icons.delete_outline_rounded,
                                  selected: false,
                                  compact: true,
                                  color: NfColors.danger,
                                  onTap: _busy ? () {} : () => _voidPurchase(pur),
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

/// Modal **Verifikasi Harga & Koreksi Tare** bagi Owner langsung di POS (paritas dengan NutriFresh Office).
class PosVerifyPendingPurchaseSheet extends StatefulWidget {
  const PosVerifyPendingPurchaseSheet({
    super.key,
    required this.vm,
    required this.purchase,
  });

  final PosViewModel vm;
  final PosPurchase purchase;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosPurchase purchase,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosVerifyPendingPurchaseSheet(vm: vm, purchase: purchase),
      );

  @override
  State<PosVerifyPendingPurchaseSheet> createState() => _PosVerifyPendingPurchaseSheetState();
}

class _PosVerifyPendingPurchaseSheetState extends State<PosVerifyPendingPurchaseSheet> {
  final List<TextEditingController> _tareCtrls = [];
  final List<TextEditingController> _priceCtrls = [];
  final List<TextEditingController> _sellCtrls = [];
  final List<bool> _byTotal = [];
  String _settleMode = 'tf'; // 'tf' | 'tempo' | 'split'
  final _tfCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final it in widget.purchase.effectiveItems) {
      final isGram = it.unit.toLowerCase() == 'gram';
      final initTare = isGram ? (it.tareBaseQty / 1000.0) : 0.0;
      _tareCtrls.add(
        TextEditingController(
          text: initTare == 0
              ? '0'
              : initTare.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), ''),
        ),
      );
      final prod = firstOrNullOf(widget.vm.products.where((p) => p.id == it.productId));
      _priceCtrls.add(
        TextEditingController(
          text: (prod != null && prod.cost > 0) ? formatIntThousands(prod.cost.round()) : '',
        ),
      );
      _sellCtrls.add(
        TextEditingController(
          text: (prod != null && prod.price > 0) ? formatIntThousands(prod.price.round()) : '',
        ),
      );
      _byTotal.add(false);
    }
    final defDue = DateTime.now().add(const Duration(days: 7));
    _dueCtrl.text =
        '${defDue.year}-${defDue.month.toString().padLeft(2, '0')}-${defDue.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    for (final c in _tareCtrls) {
      c.dispose();
    }
    for (final c in _priceCtrls) {
      c.dispose();
    }
    for (final c in _sellCtrls) {
      c.dispose();
    }
    _tfCtrl.dispose();
    _dueCtrl.dispose();
    super.dispose();
  }

  double _netBaseAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    final isGram = it.unit.toLowerCase() == 'gram';
    if (!isGram) return it.baseQty;
    final gross = it.effectiveGrossBaseQty;
    final tareBase = (parseKgDecimal(_tareCtrls[i].text).clamp(0.0, 999999.0) * 1000.0);
    return (gross - tareBase - it.rejectBaseQty).clamp(0.0, 99999999.0);
  }

  int _subtotalAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    final entered = parseFormattedInt(_priceCtrls[i].text);
    if (entered <= 0) return 0;
    if (_byTotal[i]) return entered;
    final qtyUnit = _netBaseAt(i) / unitDivisor(it.unit);
    return (qtyUnit * entered).round();
  }

  double _unitCostAt(int i) {
    final it = widget.purchase.effectiveItems[i];
    final qtyUnit = _netBaseAt(i) / unitDivisor(it.unit);
    if (qtyUnit <= 0) return 0;
    if (!_byTotal[i]) return parseFormattedInt(_priceCtrls[i].text).toDouble();
    return _subtotalAt(i) / qtyUnit;
  }

  int get _grandTotal {
    var s = 0;
    for (var i = 0; i < widget.purchase.effectiveItems.length; i++) {
      s += _subtotalAt(i);
    }
    return s;
  }

  Future<void> _save() async {
    if (_saving) return;
    final items = widget.purchase.effectiveItems;
    final updated = <PosPurchaseItem>[];
    final sellUpdates = <String, double>{};
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final isGram = it.unit.toLowerCase() == 'gram';
      final net = _netBaseAt(i);
      if (net <= 0) {
        PosToast.show(context, 'Berat/qty bersih ${it.productName} harus > 0.', isWarning: true);
        return;
      }
      final sub = _subtotalAt(i);
      final uc = _unitCostAt(i);
      if (sub <= 0) {
        PosToast.show(context, 'Isi harga beli ${it.productName} terlebih dahulu.', isWarning: true);
        return;
      }
      final tareBase = isGram
          ? (parseKgDecimal(_tareCtrls[i].text).clamp(0.0, 999999.0) * 1000.0)
          : 0.0;
      updated.add(
        it.copyWith(
          baseQty: net,
          tareBaseQty: tareBase,
          unitCost: uc,
          subtotal: sub,
          includesCrate: false,
          detailNote: isGram && tareBase > 0
              ? 'Tare ${formatQtyUnit(tareBase, it.unit)} (Terverifikasi Owner)'
              : 'Terverifikasi Owner',
        ),
      );
      final newSell = parseFormattedInt(_sellCtrls[i].text).toDouble();
      if (newSell > 0) sellUpdates[it.productId] = newSell;
    }

    final tot = updated.fold<int>(0, (s, e) => s + e.subtotal);
    final rem = (tot - widget.purchase.cashFromDrawer).clamp(0, tot);
    final tfVal = _settleMode == 'tf'
        ? rem
        : (_settleMode == 'tempo' ? 0 : parseFormattedInt(_tfCtrl.text).clamp(0, rem));

    setState(() => _saving = true);
    try {
      await widget.vm.completePendingPurchasePricing(
        purchase: widget.purchase,
        updatedItems: updated,
        sellingPriceUpdates: sellUpdates,
        transferByOwner: tfVal,
        dueDate: _dueCtrl.text,
      );
      if (!mounted) return;
      NfMotion.success();
      PosToast.show(context, 'Harga kulakan, HPP & harga jual berhasil diperbarui!');
      Navigator.pop(context, true);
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
    final pur = widget.purchase;
    final tot = _grandTotal;
    final rem = (tot - pur.cashFromDrawer).clamp(0, tot);
    final tfVal = _settleMode == 'tf'
        ? rem
        : (_settleMode == 'tempo' ? 0 : parseFormattedInt(_tfCtrl.text).clamp(0, rem));
    final tempoVal = (rem - tfVal).clamp(0, rem);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.60,
      builder: (_, sc) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Row(
              children: [
                const PosSquircleIcon(icon: Icons.price_check_rounded, color: Color(0xFFD97706), size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Verifikasi Kulakan • ${pur.supplierName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        'Diterima ${pur.staffName} • ${formatDateTimeId(pur.date)}',
                        style: TextStyle(fontSize: 10.8, color: muted),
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
          ),
          Expanded(
            child: ListView(
              controller: sc,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                if (pur.invoicePhotoUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(pur.invoicePhotoUrl, height: 170, fit: BoxFit.cover),
                  ),
                  const SizedBox(height: 10),
                ],
                for (var i = 0; i < pur.effectiveItems.length; i++)
                  Builder(
                    builder: (_) {
                      final it = pur.effectiveItems[i];
                      final isGram = it.unit.toLowerCase() == 'gram';
                      final unitLbl = formatPriceUnitLabel(it.unit);
                      final net = _netBaseAt(i);
                      final delta = net - it.baseQty;
                      final uc = _unitCostAt(i);
                      final sell = parseFormattedInt(_sellCtrls[i].text);
                      final marginPct = (sell > 0 && uc > 0)
                          ? (((sell - uc) / sell) * 100).toStringAsFixed(0)
                          : null;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: PosCard(
                          padding: const EdgeInsets.all(12),
                          radius: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      it.productName,
                                      style: const TextStyle(fontSize: 13.6, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  PosStatusBadge(
                                    label: 'Netto ${formatQtyUnit(net, it.unit)}',
                                    color: const Color(0xFF0F766E),
                                    compact: true,
                                  ),
                                ],
                              ),
                              if (isGram) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Bruto: ${formatQtyUnit(it.effectiveGrossBaseQty, it.unit)}${it.includesCrate ? " • ⚠️ Staf timbang dgn krat!" : ""}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: it.includesCrate ? const Color(0xFFB45309) : muted,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _tareCtrls[i],
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setState(() {}),
                                        decoration: const InputDecoration(
                                          labelText: 'Potongan Krat / Tare (Kg)',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    for (final pr in const [0.0, 0.7, 1.2])
                                      Padding(
                                        padding: const EdgeInsets.only(left: 4),
                                        child: PosPillChip(
                                          label: '${pr == 0 ? "0" : pr}',
                                          selected: (parseKgDecimal(_tareCtrls[i].text) - pr).abs() < 0.01,
                                          compact: true,
                                          color: const Color(0xFF0284C7),
                                          onTap: () => setState(() => _tareCtrls[i].text = pr == 0 ? '0' : '$pr'),
                                        ),
                                      ),
                                  ],
                                ),
                                if (delta.abs() >= 1)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Koreksi stok otomatis: ${delta > 0 ? "+" : ""}${formatQtyUnit(delta, it.unit)} (0 log waste)',
                                      style: const TextStyle(
                                        fontSize: 10.6,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF0284C7),
                                      ),
                                    ),
                                  ),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  PosPillChip(
                                    label: 'Per $unitLbl',
                                    selected: !_byTotal[i],
                                    compact: true,
                                    color: const Color(0xFF0F766E),
                                    onTap: () => setState(() => _byTotal[i] = false),
                                  ),
                                  const SizedBox(width: 6),
                                  PosPillChip(
                                    label: 'Total Rp',
                                    selected: _byTotal[i],
                                    compact: true,
                                    color: const Color(0xFF0F766E),
                                    onTap: () => setState(() => _byTotal[i] = true),
                                  ),
                                  const Spacer(),
                                  if (marginPct != null)
                                    PosStatusBadge(
                                      label: 'Margin $marginPct%',
                                      color: const Color(0xFF15803D),
                                      compact: true,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _priceCtrls[i],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: const [NfThousandsInputFormatter()],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: _byTotal[i] ? 'Total Beli *' : 'Harga Beli / $unitLbl *',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                      style: const TextStyle(fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _sellCtrls[i],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: const [NfThousandsInputFormatter()],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: 'Harga Jual / $unitLbl',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                      style: const TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ),
                              if (uc > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    'Subtotal: ${formatRupiah(_subtotalAt(i))} • HPP Batch: ${formatRupiah(uc)}/$unitLbl',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F766E),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Total Kulakan: ${formatRupiah(tot)}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      if (pur.cashFromDrawer > 0)
                        Text(
                          'Sudah Cash Laci Toko (Staf): -${formatRupiah(pur.cashFromDrawer)} → Sisa Owner: ${formatRupiah(rem)}',
                          style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: Color(0xFF15803D)),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          PosPillChip(
                            label: 'Lunas TF Owner',
                            selected: _settleMode == 'tf',
                            compact: true,
                            color: const Color(0xFF0284C7),
                            onTap: () => setState(() => _settleMode = 'tf'),
                          ),
                          PosPillChip(
                            label: 'Catat Tempo',
                            selected: _settleMode == 'tempo',
                            compact: true,
                            color: NfColors.danger,
                            onTap: () => setState(() => _settleMode = 'tempo'),
                          ),
                          PosPillChip(
                            label: 'Split TF + Tempo',
                            selected: _settleMode == 'split',
                            compact: true,
                            color: const Color(0xFF7C3AED),
                            onTap: () => setState(() => _settleMode = 'split'),
                          ),
                        ],
                      ),
                      if (_settleMode == 'split') ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tfCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [NfThousandsInputFormatter()],
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Nominal TF Owner Sekarang',
                            prefixText: 'Rp ',
                            isDense: true,
                          ),
                        ),
                      ],
                      if (tempoVal > 0) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _dueCtrl,
                          readOnly: true,
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(const Duration(days: 7)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime(2032),
                            );
                            if (d != null && mounted) {
                              setState(() {
                                _dueCtrl.text =
                                    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                              });
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Jatuh Tempo (${formatRupiah(tempoVal)}) *',
                            prefixIcon: const Icon(Icons.event_rounded, size: 18),
                            isDense: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.viewInsetsOf(context).bottom + 14),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              border: Border(
                top: BorderSide(color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08)),
              ),
            ),
            child: PosGradientButton(
              label: 'Simpan Harga, HPP & Harga Jual (${formatRupiah(tot)})',
              icon: Icons.check_circle_rounded,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              height: 46,
              loading: _saving,
              onTap: _saving ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}
