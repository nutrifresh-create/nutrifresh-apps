import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_picker_sheet.dart';

/// Modal Dapur Produksi Jus Segar, Rakit Parsel & Bongkar Parsel — Selevel & Melampaui Web POS!
/// - Grid kartu resep 2-kolom + pencarian menu + `+ Buat Menu / Parsel Baru` di tempat
/// - Stepper besar `− [qty] +` + Harga Jual editable + Drawer Resep Collapsible (2-tap instant!)
/// - Filter bahan `Semua | Buah | Bahan & Cup/Wadah` + Searchable Picker + Gram/Kg toggle
/// - Total Nilai Isi, Saran Harga Jual + tombol 1-tap `Pakai Harga Ini`, HPP Modal (Owner),
///   peringatan bahan tidak cukup real-time, serta integrasi langsung ke PO Parsel (`linkedPo`).
class PosKitchenSheet extends StatefulWidget {
  const PosKitchenSheet({
    super.key,
    required this.vm,
    this.initialMode = 0,
    this.initialProduct,
    this.linkedPo,
    this.pendingParcelTask,
  });

  final PosViewModel vm;
  final int initialMode; // 0 = Produksi Jus, 1 = Rakit Parsel, 2 = Bongkar Parsel
  final PosProduct? initialProduct;
  final PosParcelOrder? linkedPo;
  final PosPendingParcelTask? pendingParcelTask;

  static Future<bool?> show(
    BuildContext context, {
    required PosViewModel vm,
    int initialMode = 0,
    PosProduct? initialProduct,
    PosParcelOrder? linkedPo,
    PosPendingParcelTask? pendingParcelTask,
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosKitchenSheet(
          vm: vm,
          initialMode:
              (linkedPo != null || pendingParcelTask != null) ? 1 : initialMode,
          initialProduct: initialProduct,
          linkedPo: linkedPo,
          pendingParcelTask: pendingParcelTask,
        ),
      );

  @override
  State<PosKitchenSheet> createState() => _PosKitchenSheetState();
}

class _PosKitchenSheetState extends State<PosKitchenSheet> {
  late int _mode; // 0 = Produksi Jus, 1 = Rakit Parsel, 2 = Bongkar Parsel
  PosProduct? _target;
  String _menuSearch = '';
  int _buildCount = 1;
  final _sellPriceCtrl = TextEditingController();
  final _serviceFeeCtrl = TextEditingController(text: '0');

  bool _recipeExpanded = true;
  String _ingCategoryFilter = 'ALL'; // ALL | FRUIT | SUPPLY
  PosProduct? _pickIng;
  String _ingUnitMode = 'Gram'; // Gram | Kg (untuk bahan Gram)
  final _ingQtyCtrl = TextEditingController();
  final List<PosRecipeIngredient> _ings = [];
  bool _saving = false;

  bool get _isDisassemble => _mode == 2;

  List<PosProduct> get _targets {
    final ql = _menuSearch.trim().toLowerCase();
    final tierParents = <String>{
      for (final x in widget.vm.products)
        if (x.active && x.isParcelTierVariant && x.parcelParentKey.isNotEmpty)
          x.parcelParentKey,
    };
    final list = widget.vm.products.where((p) {
      if (!p.active) return false;
      if (_mode == 0 && !p.isMadeToOrderJuice) return false;
      if (_mode != 0 && !p.isParcel) return false;
      // Di Rakit/Bongkar Parsel, pilih langsung SKU kelas harga (mis. Parcel Keranjang 200rb), bukan kartu induk generik!
      if (_mode != 0 &&
          !p.isParcelTierVariant &&
          p.parcelParentKey.isNotEmpty &&
          tierParents.contains(p.parcelParentKey)) {
        return false;
      }
      if (ql.isNotEmpty && !p.name.toLowerCase().contains(ql)) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        final pc = a.parcelParentKey.compareTo(b.parcelParentKey);
        if (pc != 0) return pc;
        if (a.price != b.price) return a.price.compareTo(b.price);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  }

  List<PosProduct> get _filteredMaterials {
    return widget.vm.products.where((p) {
      if (!p.active || p.id == _target?.id) return false;
      if (_mode == 0 && p.isParcel) return false;
      if (_ingCategoryFilter == 'FRUIT') {
        return !p.isSupply && !p.isMadeToOrderJuice && !p.isParcel;
      }
      if (_ingCategoryFilter == 'SUPPLY') {
        return p.isSupply;
      }
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  void initState() {
    super.initState();
    _mode = (widget.linkedPo != null || widget.pendingParcelTask != null)
        ? 1
        : widget.initialMode.clamp(0, 2);
    if (widget.pendingParcelTask != null) {
      _buildCount = widget.pendingParcelTask!.qty.clamp(1, 99);
    }
    final preferredProd = widget.initialProduct ??
        (widget.pendingParcelTask != null
            ? firstOrNullOf(
                widget.vm.products.where(
                  (x) => x.id == widget.pendingParcelTask!.productId,
                ),
              )
            : null);
    _initForMode(preferred: preferredProd);
  }

  void _initForMode({PosProduct? preferred}) {
    final all = _targets;

    PosProduct? t;
    if (preferred != null) {
      t = firstOrNullOf(all.where((x) => x.id == preferred.id));
    }
    if (t == null && widget.linkedPo != null && widget.linkedPo!.items.isNotEmpty) {
      final firstPoName = widget.linkedPo!.items.first.title.toLowerCase();
      t = firstOrNullOf(all.where((x) => firstPoName.contains(x.name.toLowerCase()))) ??
          firstOrNullOf(all);
    }
    t ??= firstOrNullOf(all);
    _selectTarget(t, notify: false);
    final mats = _filteredMaterials;
    _pickIng = firstOrNullOf(mats);
    _ingUnitMode = _pickIng?.unit.toLowerCase() == 'gram' ? 'Gram' : (_pickIng?.unit ?? 'Pcs');
  }

  void _selectTarget(PosProduct? t, {bool notify = true}) {
    void apply() {
      _target = t;
      _ings.clear();
      if (t != null) {
        final rec = _mode == 0 ? t.juiceRecipe : t.parcelRecipe;
        _ings.addAll(rec);
        _sellPriceCtrl.text = t.price > 0 ? formatIntThousands(t.price.round()) : '';
        final rawFee = _mode == 0
            ? asInt(t.rawData['juiceServiceFee'])
            : asInt(t.rawData['parcelServiceFee']);
        _serviceFeeCtrl.text = rawFee > 0 ? formatIntThousands(rawFee) : '0';
        // Otomatis lipat drawer resep jika sudah ada resep tersimpan agar 2-tap siap produksi!
        _recipeExpanded = _ings.isEmpty || _isDisassemble;
      } else {
        _sellPriceCtrl.clear();
        _serviceFeeCtrl.text = '0';
        _recipeExpanded = true;
      }
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  @override
  void dispose() {
    _sellPriceCtrl.dispose();
    _serviceFeeCtrl.dispose();
    _ingQtyCtrl.dispose();
    super.dispose();
  }

  int get _materialRetailPerUnit {
    var total = 0.0;
    for (final ing in _ings) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      total += (ing.qty / unitDivisor(p.unit)) * p.price;
    }
    return total.round();
  }

  int get _materialHppPerUnit {
    var total = 0.0;
    for (final ing in _ings) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      total += (ing.qty / unitDivisor(p.unit)) * p.cost;
    }
    return total.round();
  }

  int get _serviceFeePerUnit => parseFormattedInt(_serviceFeeCtrl.text);

  /// Saran harga jual (dibulatkan ke Rp 500 terdekat): Nilai Eceran Bahan + Biaya Jasa!
  int get _suggestedSellPrice {
    final raw = _materialRetailPerUnit + _serviceFeePerUnit;
    if (raw <= 0) return 0;
    return ((raw / 500.0).ceil() * 500);
  }

  List<String> get _shortageWarnings {
    if (_isDisassemble) return const [];
    final out = <String>[];
    for (final ing in _ings) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      final needed = ing.qty * _buildCount;
      if (p.stock < needed) {
        out.add(
          '${p.name} butuh ${formatQtyUnit(needed, p.unit)}, sisa ${formatQtyUnit(p.stock, p.unit)}',
        );
      }
    }
    return out;
  }

  Future<void> _pickIngredientModal() async {
    final mats = _filteredMaterials;
    final picked = await PosProductPickerSheet.show(
      context,
      products: mats,
      selected: _pickIng,
      title: _mode == 0 ? 'Pilih Buah / Bahan Jus' : 'Pilih Buah / Wadah Parsel',
      hintText: 'Cari buah, gula, susu, cup, keranjang, pita...',
      accent: _mode == 0 ? const Color(0xFF15803D) : const Color(0xFF7C3AED),
    );
    if (picked != null && mounted) {
      setState(() {
        _pickIng = picked;
        _ingUnitMode = picked.unit.toLowerCase() == 'gram' ? 'Gram' : picked.unit;
      });
    }
  }

  void _addIngredient() {
    final p = _pickIng;
    if (p == null) {
      PosToast.show(context, 'Pilih buah / bahan terlebih dahulu.', isWarning: true);
      return;
    }
    final isGram = p.unit.toLowerCase() == 'gram';
    double baseQty;
    if (isGram && _ingUnitMode == 'Gram') {
      baseQty = parseFormattedInt(_ingQtyCtrl.text).toDouble();
    } else if (isGram && _ingUnitMode == 'Kg') {
      baseQty = (parseFormattedDecimal(_ingQtyCtrl.text) * 1000).roundToDouble();
    } else {
      baseQty = parseFormattedDecimal(_ingQtyCtrl.text);
    }
    if (baseQty <= 0) {
      PosToast.show(context, 'Isi takaran bahan per 1 unit > 0.', isWarning: true);
      return;
    }
    NfMotion.tap();
    setState(() {
      _ings.removeWhere((x) => x.id == p.id);
      _ings.add(PosRecipeIngredient(id: p.id, qty: baseQty, name: p.name));
      _ingQtyCtrl.clear();
    });
  }

  Future<void> _openCreateQuickMenu() async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: _mode == 0 ? '10.000' : '150.000');
    final isParcel = _mode != 0;

    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          14,
          18,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isParcel ? 'Buat Paket Parsel Baru' : 'Buat Menu Jus Baru',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isParcel ? 'Nama Paket Parsel *' : 'Nama Menu Jus *',
                hintText: isParcel ? 'Contoh: Parsel Lebaran Premium' : 'Contoh: Jus Alpukat Kocok',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: priceCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const [NfThousandsInputFormatter()],
              decoration: InputDecoration(
                labelText: isParcel ? 'Harga Jual / Paket (Rp)' : 'Harga Jual / Cup (Rp)',
                prefixText: 'Rp ',
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: isParcel ? 'Simpan Paket Parsel' : 'Simpan Menu Jus',
              icon: Icons.add_circle_rounded,
              height: 44,
              colors: isParcel
                  ? const [Color(0xFF7C3AED), Color(0xFF5B21B6)]
                  : const [Color(0xFF15803D), Color(0xFF0F766E)],
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty && mounted) {
      try {
        final created = await widget.vm.createQuickKitchenProduct(
          name: nameCtrl.text.trim(),
          isParcel: isParcel,
          sellPrice: parseFormattedInt(priceCtrl.text).toDouble(),
        );
        if (mounted) {
          _selectTarget(created);
          setState(() => _recipeExpanded = true);
          PosToast.show(context, '"${created.name}" siap diracik resepnya!');
        }
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
    nameCtrl.dispose();
    priceCtrl.dispose();
  }

  Future<void> _submit() async {
    final t = _target;
    if (t == null) {
      PosToast.show(context, 'Pilih menu tujuan terlebih dahulu.', isWarning: true);
      return;
    }
    if (_buildCount <= 0) {
      PosToast.show(context, 'Jumlah minimal 1.', isWarning: true);
      return;
    }
    if (_ings.isEmpty) {
      PosToast.show(
        context,
        'Tambahkan minimal 1 komposisi buah/bahan di bagian Atur Bahan.',
        isWarning: true,
      );
      setState(() => _recipeExpanded = true);
      return;
    }
    setState(() => _saving = true);
    try {
      if (_isDisassemble) {
        await widget.vm.disassembleParcelBatch(
          parcelProduct: t,
          count: _buildCount,
          restoreIngredients: List<PosRecipeIngredient>.from(_ings),
        );
        if (mounted) {
          PosToast.show(context, 'Bongkar $_buildCount ${t.name} selesai & bahan kembali ke stok!');
        }
      } else {
        final sellPrice = parseFormattedInt(_sellPriceCtrl.text).toDouble();
        await widget.vm.produceKitchenBatch(
          targetProduct: t,
          buildCount: _buildCount,
          ingredients: List<PosRecipeIngredient>.from(_ings),
          serviceFeePerUnit: _serviceFeePerUnit,
          sellPriceOverride: sellPrice > 0 ? sellPrice : null,
          isParcel: _mode == 1,
          linkedPo: widget.linkedPo,
          skipAddFinishedStock: widget.pendingParcelTask != null,
          resolvePendingParcelTaskId: widget.pendingParcelTask?.id,
        );
        if (mounted) {
          PosToast.show(
            context,
            widget.pendingParcelTask != null
                ? 'Isi Parsel Dadakan (${t.name}) dicatat & stok buah terpotong!'
                : widget.linkedPo != null
                    ? 'PO #${widget.linkedPo!.orderCode} selesai dirakit & bahan terpotong otomatis!'
                    : '${_mode == 1 ? 'Rakit' : 'Produksi'} $_buildCount ${t.unit} ${t.name} berhasil masuk stok!',
          );
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = _mode == 0
        ? const Color(0xFF15803D)
        : (_mode == 1 ? const Color(0xFF7C3AED) : const Color(0xFFD97706));
    final targets = _targets;
    final t = _target;
    final unitLbl = _mode == 0 ? 'Cup' : (t?.unit ?? 'Paket');
    final shortages = _shortageWarnings;
    final suggested = _suggestedSellPrice;
    final matRetail = _materialRetailPerUnit;
    final matHpp = _materialHppPerUnit;
    final pickIsGram = _pickIng?.unit.toLowerCase() == 'gram';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.58,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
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
                icon: _mode == 0
                    ? Icons.blender_rounded
                    : (_mode == 1 ? Icons.card_giftcard_rounded : Icons.unarchive_rounded),
                color: accent,
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _mode == 0
                          ? 'Produksi Jus Segar'
                          : (_mode == 1 ? 'Rakit Parsel & Paket' : 'Bongkar Parsel ke Stok'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      _isDisassemble
                          ? 'Kembalikan isi parsel ke stok buah & wadah secara atomik'
                          : 'Potong resep bahan otomatis + hitung saran harga jual',
                      style: TextStyle(fontSize: 11, color: muted),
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

          if (widget.linkedPo != null) ...[
            PosCard(
              padding: const EdgeInsets.all(11),
              radius: 14,
              tintColor: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.22 : 0.09),
              borderColor: const Color(0xFF7C3AED).withValues(alpha: 0.4),
              child: Row(
                children: [
                  const Icon(Icons.assignment_turned_in_rounded, color: Color(0xFF7C3AED), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Merakit Pesanan PO #${widget.linkedPo!.orderCode} (${widget.linkedPo!.customerName}). Stok buah/wadah dipotong tanpa menambah stok etalase, dan status PO otomatis menjadi Selesai Dirakit.',
                      style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ] else ...[
            Row(
              children: [
                for (final m in const [
                  (i: 0, l: 'Jus Buah', c: Color(0xFF15803D)),
                  (i: 1, l: 'Rakit Parsel', c: Color(0xFF7C3AED)),
                  (i: 2, l: 'Bongkar', c: Color(0xFFD97706)),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: PosPillChip(
                        label: m.l,
                        selected: _mode == m.i,
                        color: m.c,
                        compact: true,
                        onTap: () => setState(() {
                          _mode = m.i;
                          _menuSearch = '';
                          _initForMode();
                        }),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // 1. PILIH MENU (GRID KARTU RESEP + BUAT BARU — PERSIS WEB POS!)
          Row(
            children: [
              Expanded(
                child: Text(
                  _mode == 0 ? '1. Pilih Menu Jus' : '1. Pilih Paket Parsel',
                  style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                ),
              ),
              if (!_isDisassemble && vm.canStoreMgmt)
                TextButton.icon(
                  onPressed: _openCreateQuickMenu,
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    _mode == 0 ? 'Buat Menu Baru' : 'Buat Parsel Baru',
                    style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            onChanged: (v) => setState(() => _menuSearch = v),
            decoration: InputDecoration(
              hintText: _mode == 0 ? 'Cari menu jus...' : 'Cari paket parsel...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
          const SizedBox(height: 8),

          if (targets.isEmpty)
            PosEmptyCard(
              icon: _mode == 0 ? Icons.local_cafe_outlined : Icons.card_giftcard_outlined,
              title: _mode == 0 ? 'Menu jus belum tersedia' : 'Paket parsel belum tersedia',
              subtitle: 'Ketuk tombol "+ Buat Menu Baru" di atas untuk langsung membuat menu.',
              color: accent,
            )
          else ...[
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: targets.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 2.35,
              ),
              itemBuilder: (_, i) {
                final item = targets[i];
                final selected = _target?.id == item.id;
                final recCount = _mode == 0 ? item.juiceRecipe.length : item.parcelRecipe.length;
                return NfPressScale(
                  scale: 0.97,
                  onTap: () {
                    NfMotion.tap();
                    _selectTarget(item);
                  },
                  child: AnimatedContainer(
                    duration: NfMotion.d(NfMotion.fast),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected
                          ? accent.withValues(alpha: isDark ? 0.24 : 0.10)
                          : (isDark ? NfColors.cardDark : Colors.white),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? accent : muted.withValues(alpha: 0.24),
                        width: selected ? 1.7 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w900,
                            color: selected ? accent : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Stok: ${formatQtyUnit(item.stock, item.unit)} • ${recCount > 0 ? '$recCount bahan' : 'Atur resep'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.2, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            if (t != null) ...[
              const SizedBox(height: 12),

              // 2. STEPPER JUMLAH PRODUKSI + HARGA JUAL
              PosCard(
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
                              Text(
                                _isDisassemble
                                    ? '2. Jumlah Parsel Dibongkar *'
                                    : '2. Jumlah $unitLbl Dibuat *',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                              ),
                              Text(
                                '${t.name} • ${formatRupiah(t.price)}/$unitLbl',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.8, color: muted),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _StepCircleBtn(
                              icon: Icons.remove_rounded,
                              onTap: _buildCount > 1
                                  ? () => setState(() => _buildCount--)
                                  : null,
                            ),
                            Container(
                              constraints: const BoxConstraints(minWidth: 44),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_buildCount',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: accent,
                                ),
                              ),
                            ),
                            _StepCircleBtn(
                              icon: Icons.add_rounded,
                              onTap: () => setState(() => _buildCount++),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (!_isDisassemble) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _sellPriceCtrl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                        decoration: InputDecoration(
                          labelText: 'Harga Jual / $unitLbl (Rp) *',
                          prefixText: 'Rp ',
                          isDense: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // 3. DRAWER RESEP COLLAPSIBLE (ATUR BAHAN, TAKARAN & JASA)
              PosCard(
                padding: const EdgeInsets.all(11),
                radius: 16,
                borderColor: accent.withValues(alpha: 0.25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () {
                        NfMotion.tap();
                        setState(() => _recipeExpanded = !_recipeExpanded);
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.tune_rounded, size: 17, color: accent),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                _isDisassemble
                                    ? 'Komposisi Bahan Dikembalikan (${_ings.length} bahan)'
                                    : 'Atur Bahan, Takaran & Jasa (${_ings.length} bahan)',
                                style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900),
                              ),
                            ),
                            Icon(
                              _recipeExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedCrossFade(
                      duration: NfMotion.d(NfMotion.medium),
                      crossFadeState: _recipeExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      firstChild: const SizedBox.shrink(),
                      secondChild: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Komposisi Bahan (per 1 $unitLbl):',
                                  style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted),
                                ),
                              ),
                              for (final f in [
                                (id: 'ALL', l: 'Semua'),
                                (id: 'FRUIT', l: 'Buah'),
                                (id: 'SUPPLY', l: _mode == 0 ? 'Bahan & Cup' : 'Wadah'),
                              ]) ...[
                                const SizedBox(width: 4),
                                PosPillChip(
                                  label: f.l,
                                  selected: _ingCategoryFilter == f.id,
                                  color: accent,
                                  compact: true,
                                  onTap: () => setState(() {
                                    _ingCategoryFilter = f.id;
                                    final nextMats = _filteredMaterials;
                                    if (_pickIng == null || !nextMats.any((x) => x.id == _pickIng!.id)) {
                                      _pickIng = firstOrNullOf(nextMats);
                                      _ingUnitMode = _pickIng?.unit.toLowerCase() == 'gram'
                                          ? 'Gram'
                                          : (_pickIng?.unit ?? 'Pcs');
                                    }
                                  }),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          PosProductPickerTrigger(
                            selected: _pickIng,
                            accent: accent,
                            placeholder: 'Ketuk pilih buah / bahan...',
                            onTap: _pickIngredientModal,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _ingQtyCtrl,
                                  keyboardType: (pickIsGram && _ingUnitMode == 'Gram')
                                      ? TextInputType.number
                                      : const TextInputType.numberWithOptions(decimal: true),
                                  inputFormatters: (pickIsGram && _ingUnitMode == 'Gram')
                                      ? const [NfThousandsInputFormatter(maxDigits: 6)]
                                      : null,
                                  decoration: InputDecoration(
                                    labelText:
                                        'Takaran (${pickIsGram ? _ingUnitMode : (_pickIng?.unit ?? 'Pcs')})',
                                    hintText: pickIsGram
                                        ? (_ingUnitMode == 'Gram' ? 'Mis. 250' : 'Mis. 0.5')
                                        : 'Mis. 1',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              if (pickIsGram) ...[
                                const SizedBox(width: 6),
                                PosGramKgToggle(
                                  unitMode: _ingUnitMode == 'Kg' ? 'Kg' : 'Gram',
                                  accent: accent,
                                  onChanged: (u) => setState(() {
                                    _ingUnitMode = u;
                                    _ingQtyCtrl.clear();
                                  }),
                                ),
                              ],
                              const SizedBox(width: 6),
                              NfPressScale(
                                onTap: _addIngredient,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Text(
                                    '+ Isi',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (_ings.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: muted.withValues(alpha: 0.2)),
                              ),
                              child: Text(
                                'Belum ada komposisi bahan dipilih.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11.2, color: muted),
                              ),
                            )
                          else
                            for (var i = 0; i < _ings.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Builder(builder: (_) {
                                  final ing = _ings[i];
                                  final mat = firstOrNullOf(vm.products.where((x) => x.id == ing.id));
                                  final unit = mat?.unit ?? 'Gram';
                                  final needBatch = ing.qty * _buildCount;
                                  final isShort = !_isDisassemble && mat != null && mat.stock < needBatch;
                                  return PosCard(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    radius: 12,
                                    borderColor: isShort ? NfColors.danger.withValues(alpha: 0.5) : null,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                mat?.name ?? (ing.name.isNotEmpty ? ing.name : ing.id),
                                                style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                                              ),
                                              Text(
                                                '${formatQtyUnit(ing.qty, unit)}/$unitLbl${_buildCount > 1 ? ' • Total ${formatQtyUnit(needBatch, unit)}' : ''}${isShort ? ' (Kurang!)' : ''}',
                                                style: TextStyle(
                                                  fontSize: 10.4,
                                                  color: isShort ? NfColors.danger : muted,
                                                  fontWeight: isShort ? FontWeight.w800 : FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (mat != null)
                                          Text(
                                            formatRupiah(((ing.qty / unitDivisor(unit)) * mat.price).round()),
                                            style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: accent),
                                          ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => setState(() => _ings.removeAt(i)),
                                          icon: const Icon(Icons.close_rounded, size: 16, color: NfColors.danger),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                          if (!_isDisassemble) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: _serviceFeeCtrl,
                              onChanged: (_) => setState(() {}),
                              keyboardType: TextInputType.number,
                              inputFormatters: const [NfThousandsInputFormatter()],
                              decoration: InputDecoration(
                                labelText: _mode == 0
                                    ? 'Biaya Jasa / Cup (Rp) — Opsional'
                                    : 'Biaya Jasa Rakit / Pita (Rp) — Opsional',
                                hintText: 'Misal: 3.000',
                                prefixText: 'Rp ',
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

              if (shortages.isNotEmpty) ...[
                const SizedBox(height: 8),
                PosCard(
                  padding: const EdgeInsets.all(10),
                  radius: 13,
                  tintColor: NfColors.danger.withValues(alpha: isDark ? 0.18 : 0.08),
                  borderColor: NfColors.danger.withValues(alpha: 0.35),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, color: NfColors.danger, size: 16),
                          SizedBox(width: 6),
                          Text(
                            'Perhatian: Ada bahan stok kurang (tetap bisa minus)',
                            style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w900, color: NfColors.danger),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      for (final w in shortages)
                        Text('• $w', style: const TextStyle(fontSize: 10.6, color: NfColors.danger)),
                    ],
                  ),
                ),
              ],

              if (!_isDisassemble) ...[
                const SizedBox(height: 10),
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.07),
                  borderColor: accent.withValues(alpha: 0.30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Nilai Eceran Isi / $unitLbl:',
                            style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700, color: muted),
                          ),
                          Text(
                            formatRupiah(matRetail),
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                      if (vm.canSeeHpp && matHpp > 0) ...[
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'HPP Modal Bahan (Owner):',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: muted),
                            ),
                            Text(
                              formatRupiah(matHpp),
                              style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w900, color: accent),
                            ),
                          ],
                        ),
                      ],
                      const Divider(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saran Harga Jual:',
                                  style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  formatRupiah(suggested),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (suggested > 0)
                            NfPressScale(
                              onTap: () {
                                NfMotion.tap();
                                setState(() => _sellPriceCtrl.text = formatIntThousands(suggested));
                                PosToast.show(context, 'Harga jual diisi ${formatRupiah(suggested)}');
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: const Text(
                                  'Pakai Harga Ini',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.6,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),
              PosGradientButton(
                label: _isDisassemble
                    ? 'Bongkar $_buildCount Parsel & Kembalikan Bahan'
                    : (widget.linkedPo != null
                        ? 'Selesaikan Rakit PO & Potong Bahan'
                        : (_mode == 1
                            ? 'Rakit $_buildCount Parsel & Potong Bahan'
                            : 'Proses Produksi $_buildCount Cup & Potong Bahan')),
                icon: Icons.check_circle_rounded,
                colors: _mode == 0
                    ? const [Color(0xFF15803D), Color(0xFF0F766E)]
                    : (_mode == 1
                        ? const [Color(0xFF7C3AED), Color(0xFF5B21B6)]
                        : const [Color(0xFFD97706), Color(0xFFB45309)]),
                loading: _saving,
                onTap: _submit,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _StepCircleBtn extends StatelessWidget {
  const _StepCircleBtn({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              NfMotion.tap();
              onTap!();
            },
      borderRadius: BorderRadius.circular(99),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? Colors.grey : null,
        ),
      ),
    );
  }
}
