import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_image_watermark.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_picker_sheet.dart';

/// Modal Tambah / Edit Master Produk POS.
/// - Menjaga saldo stok minus cabang pada mode Edit (perbaikan Web Bug #2).
/// - Menampilkan preview foto lama & menjaganya jika tidak diganti (perbaikan Web Bug #7).
/// - Field HPP / Modal 100% disembunyikan bila bukan Strict Owner!
class PosProductFormSheet extends StatefulWidget {
  const PosProductFormSheet({
    super.key,
    required this.vm,
    this.existing,
  });

  final PosViewModel vm;
  final PosProduct? existing;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? existing,
  }) {
    return NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (_) => PosProductFormSheet(vm: vm, existing: existing),
    );
  }

  @override
  State<PosProductFormSheet> createState() => _PosProductFormSheetState();
}

class _PosProductFormSheetState extends State<PosProductFormSheet> {
  static const _categories = [
    'Buah Lokal',
    'Buah Impor',
    'Durian',
    '🍹 Aneka Jus Buah',
    'Buah Potong / Pack',
    'Parsel & Gift',
    '📦 Bahan & Perlengkapan',
  ];

  static const _units = ['Gram', 'Butir', 'Pcs', 'Pack', 'Cup', 'Box', 'ml', 'Paket', 'Ikat'];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _initStockCtrl;
  late final TextEditingController _minStockCtrl;
  late final TextEditingController _bundleQtyCtrl;
  late final TextEditingController _bundlePriceCtrl;
  late final TextEditingController _resellerCtrl;
  late final TextEditingController _employeeCtrl;
  late final TextEditingController _priceNoteCtrl;

  late String _category;
  late String _unit;
  String _initStockUnit = 'Kg'; // 'Kg' | 'Gram' saat satuan produk Gram
  late bool _active;
  late bool _isDynamicPrice;
  bool _showAdvanced = false;
  bool _applyWatermark = true;
  Uint8List? _pickedPhoto;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;
  bool get _isGram => _unit.toLowerCase() == 'gram';

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _barcodeCtrl = TextEditingController(text: p?.barcode ?? '');
    _priceCtrl = TextEditingController(
      text: p != null && p.price > 0 ? formatIntThousands(p.price.round()) : '',
    );
    _costCtrl = TextEditingController(
      text: p != null && p.cost > 0 ? formatIntThousands(p.cost.round()) : '',
    );
    _initStockCtrl = TextEditingController(text: '0');
    final minDisplay = p == null
        ? 0.0
        : (p.unit.toLowerCase() == 'gram' ? p.minStock / 1000.0 : p.minStock);
    _minStockCtrl = TextEditingController(
      text: minDisplay > 0
          ? (minDisplay == minDisplay.roundToDouble()
              ? '${minDisplay.round()}'
              : minDisplay.toStringAsFixed(1))
          : '',
    );
    _bundleQtyCtrl = TextEditingController(text: p != null && p.bundleQty > 0 ? '${p.bundleQty}' : '');
    _bundlePriceCtrl = TextEditingController(
      text: p != null && p.bundlePrice > 0 ? formatIntThousands(p.bundlePrice.round()) : '',
    );
    _resellerCtrl = TextEditingController(
      text: p != null && p.resellerPrice > 0 ? formatIntThousands(p.resellerPrice.round()) : '',
    );
    _employeeCtrl = TextEditingController(
      text: p != null && p.employeePrice > 0 ? formatIntThousands(p.employeePrice.round()) : '',
    );
    _priceNoteCtrl = TextEditingController(text: p?.priceNote ?? '');

    _category = (p != null && _categories.contains(p.category))
        ? p.category
        : (p?.category.isNotEmpty == true ? p!.category : _categories.first);
    _unit = (p != null && _units.contains(p.unit)) ? p.unit : 'Gram';
    _active = p?.active ?? true;
    _isDynamicPrice = p?.isDynamicPrice ?? false;
    _showAdvanced = (p != null &&
        (p.bundleQty > 0 || p.resellerPrice > 0 || p.employeePrice > 0 || p.isDynamicPrice));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _barcodeCtrl.dispose();
    _priceCtrl.dispose();
    _costCtrl.dispose();
    _initStockCtrl.dispose();
    _minStockCtrl.dispose();
    _bundleQtyCtrl.dispose();
    _bundlePriceCtrl.dispose();
    _resellerCtrl.dispose();
    _employeeCtrl.dispose();
    _priceNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource src) async {
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(source: src, maxWidth: 1080, imageQuality: 82);
      if (x == null) return;
      final rawBytes = await x.readAsBytes();
      final isSupplyCat = _category.toLowerCase().contains('bahan');
      final finalBytes = (_applyWatermark && !isSupplyCat)
          ? await PosImageWatermark.applyNutriFreshLogo(rawBytes)
          : await PosImageWatermark.compressProductPhoto(rawBytes);
      if (mounted) {
        setState(() => _pickedPhoto = finalBytes);
        final kb = (finalBytes.length / 1024).round().clamp(1, 9999);
        PosToast.show(
          context,
          (_applyWatermark && !isSupplyCat)
              ? 'Foto + Watermark NutriFresh otomatis dikompresi ($kb KB)!'
              : 'Foto otomatis dikompresi ($kb KB) & siap diunggah!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal mengambil foto: $e', isError: true);
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      PosToast.show(context, 'Nama produk wajib diisi.', isWarning: true);
      return;
    }
    final barcode = _barcodeCtrl.text.trim();
    if (barcode.isNotEmpty &&
        widget.vm.isBarcodeDuplicate(barcode, excludeProductId: widget.existing?.id)) {
      PosToast.show(
        context,
        'Kode PLU/Barcode "$barcode" sudah dipakai produk lain!',
        isWarning: true,
      );
      return;
    }
    final price = parseFormattedInt(_priceCtrl.text).toDouble();
    final cost = widget.vm.canSeeHpp
        ? parseFormattedInt(_costCtrl.text).toDouble()
        : (widget.existing?.cost ?? 0);
    final rawMin = parseFormattedDecimal(_minStockCtrl.text);
    final minBase = _isGram ? (rawMin * 1000).roundToDouble() : rawMin.roundToDouble();
    final double initBase;
    if (_isGram && _initStockUnit == 'Gram') {
      initBase = parseFormattedInt(_initStockCtrl.text).toDouble();
    } else {
      final rawInit = parseFormattedDecimal(_initStockCtrl.text);
      initBase = _isGram ? (rawInit * 1000).roundToDouble() : rawInit.roundToDouble();
    }

    setState(() => _saving = true);
    try {
      await widget.vm.saveProductItem(
        existing: widget.existing,
        name: name,
        category: _category,
        unit: _unit,
        barcode: barcode,
        price: price,
        cost: cost,
        initialStock: _isEdit ? null : initBase,
        minStock: minBase,
        active: _active,
        isDynamicPrice: _isDynamicPrice,
        bundleQty: parseFormattedInt(_bundleQtyCtrl.text),
        bundlePrice: parseFormattedInt(_bundlePriceCtrl.text).toDouble(),
        resellerPrice: parseFormattedInt(_resellerCtrl.text).toDouble(),
        employeePrice: parseFormattedInt(_employeeCtrl.text).toDouble(),
        priceNote: _priceNoteCtrl.text.trim(),
        newPhotoBytes: _pickedPhoto,
      );
      if (mounted) {
        PosToast.show(
          context,
          _isEdit ? 'Produk "$name" berhasil diperbarui!' : 'Produk baru "$name" ditambahkan!',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.stok.accent;
    final existingImg = widget.existing?.imgUrl ?? '';
    final catItems = _categories.contains(_category) ? _categories : [_category, ..._categories];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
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
              PosSquircleIcon(
                icon: _isEdit ? Icons.edit_rounded : Icons.add_box_rounded,
                color: accent,
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isEdit ? 'Edit Master Produk' : 'Tambah Produk Baru',
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      _isEdit
                          ? 'Stok live & saldo minus cabang tetap terjaga aman'
                          : 'Tersinkron langsung ke Kasir & Katalog Pelanggan',
                      style: TextStyle(fontSize: 11.5, color: muted),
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

          // Foto Produk Preview (memperbaiki Web Bug #7!)
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 18,
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: _pickedPhoto != null
                        ? Image.memory(_pickedPhoto!, fit: BoxFit.cover)
                        : (existingImg.isNotEmpty
                            ? Image.network(
                                existingImg,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => PosSquircleIcon(
                                  icon: Icons.eco_rounded,
                                  color: accent,
                                  size: 68,
                                  iconSize: 28,
                                ),
                              )
                            : PosSquircleIcon(
                                icon: Icons.add_a_photo_rounded,
                                color: accent,
                                size: 68,
                                iconSize: 26,
                              )),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Foto Produk',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        _pickedPhoto != null
                            ? (_applyWatermark
                                ? 'Foto baru + Watermark NutriFresh siap diunggah'
                                : 'Foto baru siap diunggah')
                            : (existingImg.isNotEmpty
                                ? 'Foto lama terpasang aman'
                                : 'Opsional — tampil di Kasir & Katalog'),
                        style: TextStyle(fontSize: 11.2, color: muted),
                      ),
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () => setState(() => _applyWatermark = !_applyWatermark),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _applyWatermark
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 16,
                              color: _applyWatermark ? const Color(0xFF0F766E) : muted,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Auto-Watermark Logo',
                              style: TextStyle(
                                fontSize: 10.8,
                                fontWeight: FontWeight.w800,
                                color: _applyWatermark ? const Color(0xFF0F766E) : muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          PosPillChip(
                            label: 'Kamera',
                            icon: Icons.camera_alt_rounded,
                            selected: false,
                            color: accent,
                            compact: true,
                            onTap: () => _pickImage(ImageSource.camera),
                          ),
                          PosPillChip(
                            label: 'Galeri',
                            icon: Icons.photo_library_rounded,
                            selected: false,
                            color: const Color(0xFF0F766E),
                            compact: true,
                            onTap: () => _pickImage(ImageSource.gallery),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Produk / Buah *',
              hintText: 'Contoh: Anggur Muscat / Durian Bawor',
              prefixIcon: Icon(Icons.inventory_2_outlined, size: 19),
            ),
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('prd_cat_$_category'),
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: catItems
                      .map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _category = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('prd_unit_$_unit'),
                  initialValue: _unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Satuan'),
                  items: _units
                      .map((u) => DropdownMenuItem(
                            value: u,
                            child: Text(u == 'Gram' ? 'Gram (Kg)' : u),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _unit = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _priceCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  inputFormatters: const [NfThousandsInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Harga Jual / ${formatPriceUnitLabel(_unit)}',
                    prefixText: 'Rp ',
                  ),
                ),
              ),
              if (widget.vm.canSeeHpp) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _costCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    inputFormatters: const [NfThousandsInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'HPP Modal (Owner)',
                      prefixText: 'Rp ',
                      helperText: 'Rahasia Owner',
                      helperStyle: TextStyle(fontSize: 10, color: accent),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (widget.vm.canSeeHpp) ...[
            Builder(builder: (_) {
              final pr = parseFormattedInt(_priceCtrl.text);
              final co = parseFormattedInt(_costCtrl.text);
              if (pr <= 0 || co <= 0) return const SizedBox.shrink();
              final marginRp = pr - co;
              final marginPct = (marginRp / pr) * 100.0;
              final isLoss = marginRp < 0;
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (isLoss ? NfColors.danger : const Color(0xFF15803D))
                        .withValues(alpha: isDark ? 0.18 : 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isLoss ? Icons.trending_down_rounded : Icons.trending_up_rounded,
                        size: 16,
                        color: isLoss ? NfColors.danger : const Color(0xFF15803D),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Estimasi Margin (Owner): ${marginRp >= 0 ? '+' : ''}${formatRupiah(marginRp)} (${marginPct.toStringAsFixed(1)}%) / ${formatPriceUnitLabel(_unit)}',
                          style: TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w800,
                            color: isLoss ? NfColors.danger : const Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _barcodeCtrl,
                  decoration: InputDecoration(
                    labelText: 'Barcode / PLU',
                    hintText: 'Mis. 10001',
                    prefixIcon: const Icon(Icons.qr_code_rounded, size: 18),
                    suffixIcon: TextButton(
                      onPressed: () {
                        final gen = widget.vm.autoGenerateBarcode(_category);
                        setState(() => _barcodeCtrl.text = gen);
                      },
                      child: const Text('Auto', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _minStockCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Min (${_isGram ? 'Kg' : _unit})',
                    hintText: 'Mis. 5',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (!_isEdit)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _initStockCtrl,
                    keyboardType: (_isGram && _initStockUnit == 'Gram')
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: (_isGram && _initStockUnit == 'Gram')
                        ? const [NfThousandsInputFormatter(maxDigits: 7)]
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Stok Awal (${_isGram ? _initStockUnit : _unit})',
                      hintText: '0 (atau isi lewat Smart Kulak)',
                      prefixIcon: const Icon(Icons.scale_rounded, size: 18),
                    ),
                  ),
                ),
                if (_isGram) ...[
                  const SizedBox(width: 8),
                  PosGramKgToggle(
                    unitMode: _initStockUnit,
                    accent: accent,
                    onChanged: (u) => setState(() {
                      _initStockUnit = u;
                      _initStockCtrl.text = '0';
                    }),
                  ),
                ],
              ],
            )
          else
            PosCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              radius: 14,
              tintColor: widget.existing!.stock < 0
                  ? NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.08)
                  : accent.withValues(alpha: isDark ? 0.14 : 0.07),
              child: Row(
                children: [
                  Icon(
                    widget.existing!.stock < 0
                        ? Icons.warning_amber_rounded
                        : Icons.verified_user_outlined,
                    size: 18,
                    color: widget.existing!.stock < 0 ? NfColors.danger : accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Stok live: ${formatQtyUnit(widget.existing!.stock, widget.existing!.unit)} — tetap aman saat edit info (ubah stok lewat Smart Kulak / Timbang Ulang).',
                      style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Produk Aktif Dijual',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              'Tampil di kasir & katalog cabang aktif',
              style: TextStyle(fontSize: 11.2, color: muted),
            ),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),

          // Opsi Lanjutan (Promo Paket, Reseller/Karyawan, Harga Dinamis Durian)
          NfPressScale(
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showAdvanced ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Pengaturan Lanjutan (Promo Paket, Reseller, Harga Dinamis)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: accent),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Column(
              children: [
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Harga Fleksibel / Manual Kasir',
                    style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    'Kasir ketik harga bebas per transaksi (semua produk Durian sudah otomatis manual + pilih Berat/Butir)',
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                  value: _isDynamicPrice || isDurianText(_nameCtrl.text, _category),
                  onChanged: (v) => setState(() => _isDynamicPrice = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _bundleQtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Promo Beli (Qty)',
                          hintText: 'Mis. 3',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _bundlePriceCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Harga Promo Paket',
                          prefixText: 'Rp ',
                          hintText: 'Mis. 100.000',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _resellerCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Harga Reseller',
                          prefixText: 'Rp ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _employeeCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Harga Karyawan',
                          prefixText: 'Rp ',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _priceNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Harga / Etalase',
                    hintText: 'Mis. Manis legit / per box 500gr',
                  ),
                ),
              ],
            ),
            crossFadeState:
                _showAdvanced ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            duration: NfMotion.d(NfMotion.medium),
          ),

          const SizedBox(height: 18),
          PosGradientButton(
            label: _isEdit ? 'Simpan Perubahan Produk' : 'Simpan Produk Baru',
            icon: Icons.check_circle_rounded,
            colors: [accent, const Color(0xFF0369A1)],
            loading: _saving,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}
