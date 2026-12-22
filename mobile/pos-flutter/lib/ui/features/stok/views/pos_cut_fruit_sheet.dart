import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Modal Produksi Buah Potong Mika (1 Mika 1 Jenis & 1 Mika Mix/Campur dari Buah Kualitas Turun).
/// - Dapat memilih menu Buah Potong yang sudah ada atau langsung "+ Buat Menu Baru" di tempat.
/// - Otomatis memotong stok buah induk & mika/garpu/wrapping, menghitung Total Bahan & Saran Harga Jual.
/// - Mendukung input opsional "Bagian Busuk Dibuang (Gram)" saat mengupas buah kualitas turun agar stok akurat!
class PosCutFruitSheet extends StatefulWidget {
  const PosCutFruitSheet({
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
  }) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        maxWidth: MediaQuery.sizeOf(context).width >= 760 ? 780 : null,
        builder: (_) => PosCutFruitSheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosCutFruitSheet> createState() => _PosCutFruitSheetState();
}

class _PosCutFruitSheetState extends State<PosCutFruitSheet> {
  String _cutMode = 'single'; // 'single' (1 Mika 1 Jenis) | 'mix' (1 Mika Mix Campur)
  String _sourceQuality = 'turun_grade'; // 'turun_grade' | 'segar'
  bool _creatingNew = false;
  String _menuSearch = '';
  String _ingFilter = 'all'; // 'all' | 'fruit' | 'pack'
  String _ingSearch = '';

  PosProduct? _target;
  PosProduct? _pickIng;
  PosProduct? _trimWasteProd;

  final _newNameCtrl = TextEditingController();
  final _countCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController();
  final _serviceCtrl = TextEditingController(text: '2.000');
  final _ingQtyCtrl = TextEditingController(text: '200');
  final _trimWasteCtrl = TextEditingController();

  final List<PosRecipeIngredient> _ingredients = [];
  bool _saving = false;

  List<PosProduct> get _cutFruitMenus {
    return widget.vm.products.where((p) {
      final c = p.category.toLowerCase();
      final n = p.name.toLowerCase();
      return c.contains('potong') || n.contains('potong') || n.contains('mika') || n.contains('salad');
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<PosProduct> get _sourceCandidates {
    final q = _ingSearch.trim().toLowerCase();
    return widget.vm.products.where((p) {
      if (p.id == _target?.id) return false;
      final isPack = p.isSupply;
      if (_ingFilter == 'fruit' && isPack) return false;
      if (_ingFilter == 'pack' && !isPack) return false;
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<PosProduct> get _fruitOnly {
    return widget.vm.products
        .where((p) => !p.isSupply && p.active && p.id != _target?.id)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  void initState() {
    super.initState();
    final menus = _cutFruitMenus;
    final initial = widget.initialProduct ?? (menus.isNotEmpty ? menus.first : null);
    if (initial != null) {
      _selectTarget(initial, initialSetup: true);
    } else {
      _creatingNew = true;
      _priceCtrl.text = formatIntThousands(10000);
    }
    final fruits = _fruitOnly;
    if (fruits.isNotEmpty) {
      _pickIng = fruits.first;
    }
    for (final c in [_countCtrl, _priceCtrl, _serviceCtrl, _trimWasteCtrl]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _newNameCtrl.dispose();
    _countCtrl.dispose();
    _priceCtrl.dispose();
    _serviceCtrl.dispose();
    _ingQtyCtrl.dispose();
    _trimWasteCtrl.dispose();
    super.dispose();
  }

  void _selectTarget(PosProduct p, {bool initialSetup = false}) {
    _creatingNew = false;
    _target = p;
    _priceCtrl.text = p.price > 0 ? formatIntThousands(p.price.round()) : formatIntThousands(10000);
    final raw = p.rawData;
    final savedMode = asStr(raw['cutFruitType']);
    if (savedMode == 'mix' || savedMode == 'single') {
      _cutMode = savedMode;
    } else if (p.name.toLowerCase().contains('mix') || p.name.toLowerCase().contains('campur')) {
      _cutMode = 'mix';
    }
    final savedFee = asInt(raw['cutFruitServiceFee']);
    if (savedFee > 0) _serviceCtrl.text = formatIntThousands(savedFee);

    _ingredients.clear();
    final rawRec = raw['cutFruitRecipe'];
    if (rawRec is List) {
      for (final r in rawRec) {
        if (r is Map) {
          _ingredients.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(r)));
        }
      }
    }
    if (!initialSetup && mounted) setState(() {});
  }

  int get _buildCount => parseFormattedInt(_countCtrl.text).clamp(1, 999);
  int get _serviceFee => parseFormattedInt(_serviceCtrl.text);

  double get _retailBasisPerMika {
    var total = 0.0;
    for (final ing in _ingredients) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      final basisPrice = p.price > 0 ? p.price : p.cost;
      total += (ing.qty / unitDivisor(p.unit)) * basisPrice;
    }
    return total;
  }

  double get _hppBasisPerMika {
    var total = 0.0;
    for (final ing in _ingredients) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      total += (ing.qty / unitDivisor(p.unit)) * p.cost;
    }
    return total;
  }

  int get _suggestedSellPrice {
    final raw = _retailBasisPerMika + _serviceFee;
    return raw > 0 ? roundToThousand(raw) : 0;
  }

  void _addIngredient() {
    final p = _pickIng;
    if (p == null) return;
    final isGram = p.unit.toLowerCase() == 'gram';
    final qty = isGram
        ? parseFormattedInt(_ingQtyCtrl.text).toDouble()
        : parseFormattedDecimal(_ingQtyCtrl.text);
    if (qty <= 0) {
      PosToast.show(context, 'Masukkan takaran bahan lebih dari 0.', isWarning: true);
      return;
    }
    setState(() {
      final idx = _ingredients.indexWhere((e) => e.id == p.id);
      if (idx >= 0) {
        _ingredients[idx] = PosRecipeIngredient(
          id: p.id,
          name: p.name,
          qty: _ingredients[idx].qty + qty,
        );
      } else {
        _ingredients.add(PosRecipeIngredient(id: p.id, name: p.name, qty: qty));
      }
      if (!p.isSupply && _trimWasteProd == null) {
        _trimWasteProd = p;
      }
    });
    NfMotion.tap();
  }

  Future<void> _submit() async {
    final sellPrice = parseFormattedInt(_priceCtrl.text).toDouble();
    final trimGram = parseFormattedInt(_trimWasteCtrl.text).toDouble();

    setState(() => _saving = true);
    try {
      final saved = await widget.vm.produceCutFruitBatch(
        existingProduct: _creatingNew ? null : _target,
        newProductName: _creatingNew ? _newNameCtrl.text.trim() : '',
        sellPrice: sellPrice,
        buildCount: _buildCount,
        ingredientsPerMika: List<PosRecipeIngredient>.from(_ingredients),
        cutFruitMode: _cutMode,
        sourceQuality: _sourceQuality,
        serviceFeePerMika: _serviceFee,
        trimWasteProduct: trimGram > 0 ? _trimWasteProd : null,
        trimWasteBaseQty: trimGram,
      );
      if (mounted) {
        NfMotion.success();
        PosToast.show(
          context,
          'Produksi $_buildCount Pack "${saved.name}" berhasil & stok bahan terpotong!',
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
    const accent = Color(0xFFEA580C);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    final filteredMenus = _cutFruitMenus.where((m) {
      if (_menuSearch.trim().isEmpty) return true;
      return m.name.toLowerCase().contains(_menuSearch.trim().toLowerCase());
    }).toList();

    final candidates = _sourceCandidates;
    if (_pickIng != null && !candidates.any((x) => x.id == _pickIng!.id)) {
      _pickIng = candidates.isNotEmpty ? candidates.first : null;
    } else if (_pickIng == null && candidates.isNotEmpty) {
      _pickIng = candidates.first;
    }
    final pickIsGram = _pickIng?.unit.toLowerCase() == 'gram';

    // Hitung peringatan stok kurang
    final shortages = <String>[];
    for (final ing in _ingredients) {
      final p = firstOrNullOf(widget.vm.products.where((x) => x.id == ing.id));
      if (p == null) continue;
      final need = ing.qty * _buildCount;
      if (p.stock < need) {
        shortages.add('${p.name} (butuh ${formatQtyUnit(need, p.unit)}, sisa ${formatQtyUnit(p.stock, p.unit)})');
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.60,
      builder: (_, sc) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    const PosSquircleIcon(
                      icon: Icons.restaurant_rounded,
                      color: accent,
                      size: 40,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Produksi Buah Potong Mika',
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Olah buah kualitas turun jadi mika 1 jenis atau mix • potong stok otomatis',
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
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: sc,
              padding: EdgeInsets.fromLTRB(18, 4, 18, bottom + 22),
              children: [
                // 1. Mode 1 Jenis vs Mix & Kondisi Buah Sumber
                NfSlidingSegment(
                  options: const ['single', 'mix'],
                  labels: const ['1 Mika • 1 Jenis Buah', '1 Mika • Mix Campur'],
                  selected: _cutMode,
                  accentColor: accent,
                  height: 40,
                  fontSize: 12,
                  onSelect: (m) => setState(() => _cutMode = m),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    PosPillChip(
                      label: 'Dari Buah Kualitas Turun (Salvage)',
                      icon: Icons.recycling_rounded,
                      selected: _sourceQuality == 'turun_grade',
                      color: const Color(0xFFD97706),
                      compact: true,
                      onTap: () => setState(() => _sourceQuality = 'turun_grade'),
                    ),
                    PosPillChip(
                      label: 'Dari Buah Segar',
                      icon: Icons.eco_rounded,
                      selected: _sourceQuality == 'segar',
                      color: const Color(0xFF15803D),
                      compact: true,
                      onTap: () => setState(() => _sourceQuality = 'segar'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 2. Pilih Menu Buah Potong / + Buat Menu Baru
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '1. Pilih Menu Buah Potong',
                        style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _creatingNew = true;
                          _target = null;
                          if (_priceCtrl.text.isEmpty) {
                            _priceCtrl.text = formatIntThousands(10000);
                          }
                        });
                      },
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text(
                        'Buat Menu Baru',
                        style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                if (filteredMenus.isNotEmpty || _menuSearch.isNotEmpty) ...[
                  TextField(
                    onChanged: (v) => setState(() => _menuSearch = v),
                    decoration: const InputDecoration(
                      hintText: 'Cari menu buah potong...',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 7,
                      crossAxisSpacing: 7,
                      mainAxisExtent: 58,
                    ),
                    itemCount: filteredMenus.length.clamp(0, 8),
                    itemBuilder: (_, i) {
                      final m = filteredMenus[i];
                      final selected = !_creatingNew && _target?.id == m.id;
                      final recCount = (m.rawData['cutFruitRecipe'] is List)
                          ? (m.rawData['cutFruitRecipe'] as List).length
                          : 0;
                      return NfPressScale(
                        scale: 0.97,
                        onTap: () => _selectTarget(m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withValues(alpha: isDark ? 0.24 : 0.12)
                                : (isDark ? NfColors.cardDark : Colors.white),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? accent
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : Colors.black.withValues(alpha: 0.08)),
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                m.name,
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
                                'Stok ${formatQtyUnit(m.stock, m.unit)} • ${recCount > 0 ? '$recCount bahan' : formatRupiah(m.price)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.4, color: muted, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                ],

                if (_creatingNew) ...[
                  TextField(
                    controller: _newNameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: _cutMode == 'mix'
                          ? 'Nama Menu Buah Potong Mix Baru *'
                          : 'Nama Menu Buah Potong Baru *',
                      hintText: _cutMode == 'mix'
                          ? 'Mis. Buah Potong Mix 4 Buah (Mika)'
                          : 'Mis. Semangka Potong Mika / Melon Potong',
                      prefixIcon: const Icon(Icons.restaurant_menu_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // 3. Jumlah Mika + Harga Jual / Mika
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          IconButton.filledTonal(
                            onPressed: () {
                              final next = (_buildCount - 1).clamp(1, 999);
                              _countCtrl.text = '$next';
                            },
                            icon: const Icon(Icons.remove_rounded, size: 18),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _countCtrl,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: const [NfThousandsInputFormatter(maxDigits: 4)],
                              decoration: const InputDecoration(
                                labelText: 'Jml Mika',
                                isDense: true,
                              ),
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            onPressed: () {
                              final next = (_buildCount + 1).clamp(1, 999);
                              _countCtrl.text = '$next';
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Harga Jual / Mika',
                          prefixText: 'Rp ',
                          isDense: true,
                        ),
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 4. Komposisi Bahan per 1 Mika (Buah + Mika/Garpu/Wrapping)
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Komposisi Bahan (per 1 Mika)',
                              style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
                            ),
                          ),
                          for (final f in const [
                            (id: 'all', l: 'Semua'),
                            (id: 'fruit', l: 'Buah'),
                            (id: 'pack', l: 'Mika/Bahan'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: PosPillChip(
                                label: f.l,
                                selected: _ingFilter == f.id,
                                color: accent,
                                compact: true,
                                onTap: () => setState(() => _ingFilter = f.id),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        onChanged: (v) => setState(() => _ingSearch = v),
                        decoration: const InputDecoration(
                          hintText: 'Cari buah (Semangka, Melon...) atau Mika/Garpu...',
                          prefixIcon: Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('cut_ing_${_pickIng?.id ?? ''}_${candidates.length}'),
                              initialValue: candidates.take(80).any((x) => x.id == _pickIng?.id)
                                  ? _pickIng?.id
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Pilih Buah / Kemasan',
                                isDense: true,
                              ),
                              items: candidates
                                  .take(80)
                                  .map((x) => DropdownMenuItem(
                                        value: x.id,
                                        child: Text(
                                          '${x.name} (${formatQtyUnit(x.stock, x.unit)})',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12.2),
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (id) {
                                final found = firstOrNullOf(candidates.where((x) => x.id == id));
                                setState(() {
                                  _pickIng = found;
                                  if (found != null) {
                                    _ingQtyCtrl.text = found.unit.toLowerCase() == 'gram'
                                        ? (_cutMode == 'mix' ? '100' : '250')
                                        : '1';
                                  }
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 84,
                            child: TextField(
                              controller: _ingQtyCtrl,
                              keyboardType: pickIsGram
                                  ? TextInputType.number
                                  : const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: pickIsGram
                                  ? const [NfThousandsInputFormatter(maxDigits: 6)]
                                  : null,
                              decoration: InputDecoration(
                                labelText: pickIsGram ? 'Gram' : (_pickIng?.unit ?? 'Pcs'),
                                isDense: true,
                              ),
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            onPressed: _addIngredient,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              minimumSize: const Size(52, 46),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text('+ Isi', style: TextStyle(fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_ingredients.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.04)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _cutMode == 'mix'
                                ? 'Tambahkan beberapa buah sumber + mika/garpu untuk 1 Mika Mix.'
                                : 'Tambahkan buah sumber + mika/garpu untuk 1 Mika.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.4, color: muted),
                          ),
                        )
                      else
                        for (var i = 0; i < _ingredients.length; i++)
                          Builder(
                            builder: (_) {
                              final ing = _ingredients[i];
                              final prod = firstOrNullOf(
                                widget.vm.products.where((x) => x.id == ing.id),
                              );
                              final unit = prod?.unit ?? 'Gram';
                              final totalNeed = ing.qty * _buildCount;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: isDark ? 0.14 : 0.06),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ing.name,
                                              style: const TextStyle(
                                                fontSize: 12.4,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            Text(
                                              '${formatQtyUnit(ing.qty, unit)} / mika • Total potong: ${formatQtyUnit(totalNeed, unit)}',
                                              style: TextStyle(fontSize: 10.8, color: muted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            setState(() => _ingredients.removeAt(i)),
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          color: NfColors.danger,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                      const SizedBox(height: 10),
                      // Biaya Jasa + Saran Harga Jual
                      TextField(
                        controller: _serviceCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Biaya Jasa Kupas & Kemas / Mika (Rp) — Opsional',
                          prefixText: 'Rp ',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15803D).withValues(alpha: isDark ? 0.16 : 0.08),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Saran Harga Jual / Mika',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: muted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    formatRupiah(_suggestedSellPrice),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                  if (widget.vm.canSeeHpp)
                                    Text(
                                      'HPP Modal Bahan: ${formatRupiah(_hppBasisPerMika.round())}/mika',
                                      style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                            ),
                            if (_suggestedSellPrice > 0)
                              PosPillChip(
                                label: 'Pakai Harga Ini',
                                selected: true,
                                color: const Color(0xFF15803D),
                                compact: true,
                                onTap: () => _priceCtrl.text =
                                    formatIntThousands(_suggestedSellPrice),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 5. Opsional: Bagian Busuk Dibuang Saat Mengupas (Gram)
                const SizedBox(height: 12),
                PosCard(
                  tintColor: NfColors.danger.withValues(alpha: isDark ? 0.12 : 0.05),
                  borderColor: NfColors.danger.withValues(alpha: 0.24),
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, color: NfColors.danger, size: 17),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Bagian Busuk / Kupas Dibuang (Opsional — Gram)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: NfColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Isi jika ada bagian buah busuk yang dibuang saat kupas supaya stok buah induk & laporan susut klop.',
                        style: TextStyle(fontSize: 10.6, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('cut_trim_${_trimWasteProd?.id ?? ''}_${_fruitOnly.length}'),
                              initialValue: _fruitOnly.take(80).any((x) => x.id == _trimWasteProd?.id)
                                  ? _trimWasteProd?.id
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Buah yang dibuang busuknya',
                                isDense: true,
                              ),
                              items: _fruitOnly
                                  .take(80)
                                  .map((x) => DropdownMenuItem(
                                        value: x.id,
                                        child: Text(x.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                      ))
                                  .toList(),
                              onChanged: (id) => setState(
                                () => _trimWasteProd = firstOrNullOf(_fruitOnly.where((x) => x.id == id)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 105,
                            child: TextField(
                              controller: _trimWasteCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: const [NfThousandsInputFormatter(maxDigits: 6)],
                              decoration: const InputDecoration(
                                labelText: 'Busuk (gr)',
                                hintText: 'Mis. 350',
                                isDense: true,
                              ),
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (shortages.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  PosCard(
                    tintColor: const Color(0xFFD97706).withValues(alpha: 0.12),
                    borderColor: const Color(0xFFD97706).withValues(alpha: 0.35),
                    padding: const EdgeInsets.all(10),
                    radius: 14,
                    child: Text(
                      'Catatan stok menipis: ${shortages.join('; ')} (tetap dapat diproses dengan stok minus).',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFB45309),
                      ),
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
                label: 'Proses Produksi $_buildCount Mika & Potong Stok',
                icon: Icons.check_circle_rounded,
                colors: const [accent, Color(0xFFD97706)],
                height: 50,
                loading: _saving,
                disabled: _ingredients.isEmpty,
                onTap: _submit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
