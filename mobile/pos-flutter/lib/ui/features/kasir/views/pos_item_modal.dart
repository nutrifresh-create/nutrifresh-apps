import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Modal Timbang, Harga Durian Manual (Opsi Berat / Butir & Total Deal),
/// Diskon Item, Catatan & Preview Stok Minus.
class PosItemInputModal extends StatefulWidget {
  const PosItemInputModal({
    super.key,
    required this.vm,
    required this.product,
    this.existingItem,
    this.replaceIndex,
    this.presetQty,
    this.presetNominal,
  });

  final PosViewModel vm;
  final PosProduct product;
  final PosCartItem? existingItem;
  final int? replaceIndex;
  final double? presetQty;
  final int? presetNominal;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    required PosProduct product,
    PosCartItem? existingItem,
    int? replaceIndex,
    double? presetQty,
    int? presetNominal,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosItemInputModal(
        vm: vm,
        product: product,
        existingItem: existingItem,
        replaceIndex: replaceIndex,
        presetQty: presetQty,
        presetNominal: presetNominal,
      ),
    );
  }

  @override
  State<PosItemInputModal> createState() => _PosItemInputModalState();
}

class _PosItemInputModalState extends State<PosItemInputModal> {
  String _inputMode = 'qty'; // non-Durian: 'qty' | 'nominal'
  late String _selectedUnit; // Durian: 'Gram' (Berat) | 'Butir'
  String _durianPriceMode = 'unit'; // Durian: 'unit' (Harga /Kg atau /Butir) | 'deal' (Total Deal)
  String _discType = 'nominal'; // 'nominal' | 'percent'

  late final TextEditingController _qtyCtrl;
  late final TextEditingController _nomCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _lumpSumCtrl;
  late final TextEditingController _discCtrl;
  late final TextEditingController _noteCtrl;

  bool get _isDurian => widget.product.isDurian;
  bool get _isManualMode => widget.product.isManualPrice;
  String get _activeUnit => _isDurian ? _selectedUnit : widget.product.unit;
  bool get _isGram => _activeUnit.toLowerCase() == 'gram';
  bool get _isButir => _activeUnit.toLowerCase() == 'butir';
  double get _unitStep => _isGram ? 100.0 : 1.0;
  bool get _isSameUnitFamily =>
      (_activeUnit.toLowerCase() == 'gram') ==
      (widget.product.unit.toLowerCase() == 'gram');

  bool get _allowCustomPrice =>
      _isManualMode ||
      widget.vm.buyerMode == 'karyawan' ||
      widget.vm.buyerMode == 'reseller';
  bool get _showBoronganBox => !_isDurian && widget.product.isDynamicPrice && !_isGram;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    final ex = widget.existingItem;

    if (p.isDurian) {
      if (ex != null) {
        _selectedUnit = ex.unit.toLowerCase() == 'gram' ? 'Gram' : 'Butir';
      } else {
        _selectedUnit = p.unit.toLowerCase() == 'gram' ? 'Gram' : 'Butir';
      }
      if (ex != null && ex.customNominal > 0) {
        _durianPriceMode = 'deal';
      }
    } else {
      _selectedUnit = p.unit;
    }

    final defaultQty = _isGram ? 1000.0 : 1.0;
    final initQty = ex?.qty ?? widget.presetQty ?? defaultQty;
    final initNom = ex?.customNominal ?? widget.presetNominal ?? 0;

    if (initNom > 0 && !_isManualMode) {
      _inputMode = 'nominal';
    }

    _qtyCtrl = TextEditingController(
      text: _isGram
          ? formatIntThousands(initQty.round())
          : ((initQty - initQty.round()).abs() < 0.001
              ? formatIntThousands(initQty.round())
              : initQty.toStringAsFixed(1)),
    );
    _nomCtrl = TextEditingController(
      text: initNom > 0 ? formatIntThousands(initNom) : '',
    );

    if (p.isDurian) {
      // Bila produk Durian punya harga patokan resmi (Musangking 190k, Bawor 100k, Duri Hitam 220k, Lokal 25k..50k),
      // langsung isi otomatis agar kasir tinggal masukkan berat/jumlah (tetap bebas diubah manual / Total Deal!).
      final initDurPrice = (ex != null && ex.price > 0 && ex.customNominal <= 0)
          ? ex.price
          : (p.price > 0 ? p.price : 0.0);
      _priceCtrl = TextEditingController(
        text: initDurPrice > 0 ? formatIntThousands(initDurPrice.round()) : '',
      );
      _lumpSumCtrl = TextEditingController(
        text: (ex != null && ex.customNominal > 0)
            ? formatIntThousands(ex.customNominal)
            : '',
      );
    } else {
      final initPrice = ex?.price ?? widget.vm.defaultPriceForCurrentBuyer(p);
      _priceCtrl = TextEditingController(text: formatIntThousands(initPrice.round()));
      _lumpSumCtrl = TextEditingController(
        text: (ex != null && ex.customNominal > 0 && p.isDynamicPrice)
            ? formatIntThousands(ex.customNominal)
            : '',
      );
    }

    _discCtrl = TextEditingController(
      text: (ex != null && ex.itemDiscount > 0)
          ? formatIntThousands(ex.itemDiscount)
          : '',
    );
    _noteCtrl = TextEditingController(text: ex?.itemNote ?? '');

    for (final c in [_qtyCtrl, _nomCtrl, _priceCtrl, _lumpSumCtrl, _discCtrl]) {
      c.addListener(_onChanged);
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _nomCtrl.dispose();
    _priceCtrl.dispose();
    _lumpSumCtrl.dispose();
    _discCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _switchDurianUnit(String unit) {
    if (unit == _selectedUnit) return;
    NfMotion.tap();
    setState(() {
      _selectedUnit = unit;
      _qtyCtrl.text = unit == 'Gram' ? formatIntThousands(1000) : '1';
      // Bersihkan harga per satuan saat pindah Berat <-> Butir agar harga /Kg tidak terbawa ke /Butir
      if (_durianPriceMode == 'unit') {
        _priceCtrl.clear();
      }
    });
  }

  void _switchDurianPriceMode(String mode) {
    if (mode == _durianPriceMode) return;
    NfMotion.tap();
    setState(() => _durianPriceMode = mode);
  }

  int get _dealTotal {
    if (_isDurian) {
      if (_durianPriceMode != 'deal') return 0;
      return int.tryParse(_lumpSumCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    }
    if (!_showBoronganBox) return 0;
    return int.tryParse(_lumpSumCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
  }

  double get _effectiveUnitPrice {
    if (_isDurian) {
      if (_durianPriceMode == 'deal') {
        final deal = _dealTotal;
        final qty = _effectiveQty;
        if (deal > 0 && qty > 0) {
          return (roundToThousand(deal) * unitDivisor(_activeUnit) / qty)
              .roundToDouble();
        }
        return 0;
      }
      return double.tryParse(_priceCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    }
    if (_allowCustomPrice) {
      final parsed = double.tryParse(_priceCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      if (parsed > 0) return parsed;
    }
    return widget.vm.defaultPriceForCurrentBuyer(widget.product);
  }

  double get _effectiveQty {
    if (!_isManualMode && _inputMode == 'nominal') {
      final nom = int.tryParse(_nomCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      final pr = _effectiveUnitPrice;
      if (nom <= 0 || pr <= 0) return 0;
      return ((nom / pr) * unitDivisor(_activeUnit))
          .roundToDouble()
          .clamp(1.0, 9999999.0);
    }
    final parsed = _isGram
        ? parseFormattedInt(_qtyCtrl.text).toDouble()
        : parseFormattedDecimal(_qtyCtrl.text);
    return parsed < 0 ? 0 : parsed;
  }

  int get _grossAmount {
    final qty = _effectiveQty;
    if (qty <= 0) return 0;
    if (_dealTotal > 0) return roundToThousand(_dealTotal);
    if (!_isManualMode && _inputMode == 'nominal') {
      final nom = int.tryParse(_nomCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      return roundToThousand(nom);
    }
    final unitPrice = _effectiveUnitPrice;
    if (unitPrice <= 0) return 0;
    final isPriceOverridden =
        widget.product.price <= 0 || (unitPrice - widget.product.price).abs() > 0.5 || !_isSameUnitFamily;
    final isCustom = (_isDurian && isPriceOverridden) ||
        (_allowCustomPrice && isPriceOverridden);
    return calculateLineAmount(
      price: unitPrice,
      unit: _activeUnit,
      qty: qty,
      bundleQty: isCustom ? 0 : widget.product.bundleQty,
      bundlePrice: isCustom ? 0 : widget.product.bundlePrice,
    );
  }

  int get _discountAmount {
    final val = _discType == 'percent'
        ? parseFormattedDecimal(_discCtrl.text)
        : parseFormattedInt(_discCtrl.text).toDouble();
    if (val <= 0 || _grossAmount <= 0) return 0;
    if (_discType == 'percent') {
      return roundToThousand(_grossAmount * (val.clamp(0, 100) / 100.0));
    }
    return roundToThousand(val.clamp(0, _grossAmount));
  }

  int get _netSubtotal => (_grossAmount - _discountAmount).clamp(0, _grossAmount);

  void _applyBundlePromo() {
    NfMotion.tap();
    setState(() {
      _inputMode = 'qty';
      if (_isDurian) {
        _selectedUnit =
            widget.product.unit.toLowerCase() == 'gram' ? 'Gram' : 'Butir';
        _qtyCtrl.text = formatIntThousands(widget.product.bundleQty);
        _durianPriceMode = 'deal';
        _lumpSumCtrl.text = formatIntThousands(widget.product.bundlePrice.round());
        _priceCtrl.clear();
      } else {
        _qtyCtrl.text = formatIntThousands(widget.product.bundleQty);
        _lumpSumCtrl.clear();
        _priceCtrl.text = formatIntThousands(widget.product.price.round());
      }
    });
  }

  void _confirm() {
    final p = widget.product;
    final qty = _effectiveQty;
    if (qty <= 0) {
      PosToast.show(
        context,
        _isGram
            ? 'Masukkan berat aktual (Gram) yang valid.'
            : 'Masukkan jumlah ($_activeUnit) yang valid.',
        isWarning: true,
      );
      return;
    }
    if (_grossAmount <= 0) {
      PosToast.show(
        context,
        _isDurian
            ? 'Masukkan harga manual Durian terlebih dahulu.'
            : 'Masukkan jumlah atau nominal yang valid.',
        isWarning: true,
      );
      return;
    }

    var finalPrice = _effectiveUnitPrice;
    var customNom = 0;
    final isPriceOverridden =
        p.price <= 0 || (finalPrice - p.price).abs() > 0.5 || !_isSameUnitFamily;
    var isCustom = (_isDurian && isPriceOverridden) ||
        (_allowCustomPrice && isPriceOverridden);

    if (_dealTotal > 0) {
      customNom = roundToThousand(_dealTotal);
      finalPrice = (customNom * unitDivisor(_activeUnit) / qty).roundToDouble();
      isCustom = true;
    } else if (!_isManualMode && _inputMode == 'nominal') {
      customNom = roundToThousand(
        int.tryParse(_nomCtrl.text.replaceAll(RegExp(r'\D'), '')) ?? 0,
      );
    }

    final item = PosCartItem(
      productId: p.id,
      name: p.name,
      category: p.category,
      unit: _activeUnit,
      price: finalPrice,
      normalPrice: p.price,
      cost: p.cost,
      qty: qty,
      imgUrl: p.imgUrl,
      isCustomPrice: isCustom,
      isDynamicPrice: p.isManualPrice,
      bundleQty: p.bundleQty,
      bundlePrice: p.bundlePrice,
      isObral: p.isObral,
      customNominal: customNom,
      itemDiscount: _discountAmount,
      itemNote: _noteCtrl.text.trim(),
      juiceRecipe: p.juiceRecipe,
    );

    widget.vm.upsertCartItem(item, replaceIndex: widget.replaceIndex);
    NfMotion.success();
    PosToast.show(
      context,
      widget.existingItem != null
          ? '${p.name} diperbarui di keranjang.'
          : '${p.name} (${formatQtyUnit(qty, _activeUnit)}) masuk keranjang!',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final p = widget.product;
    final accent = _isDurian ? const Color(0xFFD97706) : const Color(0xFF0F766E);

    final afterStock = p.stock - _effectiveQty;
    final willGoMinus = _isSameUnitFamily &&
        p.canSellMinus &&
        !p.isMadeToOrderJuice &&
        afterStock < 0;
    final belowCost = _isSameUnitFamily &&
        p.cost > 0 &&
        _effectiveUnitPrice > 0 &&
        _effectiveUnitPrice < p.cost;

    final gramPresets = _isDurian
        ? const [
            (label: '250 gr', qty: 250.0),
            (label: '500 gr', qty: 500.0),
            (label: '1 Kg', qty: 1000.0),
            (label: '1,5 Kg', qty: 1500.0),
            (label: '2 Kg', qty: 2000.0),
            (label: '2,5 Kg', qty: 2500.0),
            (label: '3 Kg', qty: 3000.0),
            (label: '4 Kg', qty: 4000.0),
          ]
        : const [
            (label: '100 gr', qty: 100.0),
            (label: '250 gr', qty: 250.0),
            (label: '500 gr', qty: 500.0),
            (label: '750 gr', qty: 750.0),
            (label: '1 Kg', qty: 1000.0),
            (label: '1,5 Kg', qty: 1500.0),
            (label: '2 Kg', qty: 2000.0),
            (label: '3 Kg', qty: 3000.0),
          ];
    final butirPresets = const [
      (label: '1 Butir', qty: 1.0),
      (label: '2 Butir', qty: 2.0),
      (label: '3 Butir', qty: 3.0),
      (label: '4 Butir', qty: 4.0),
      (label: '5 Butir', qty: 5.0),
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 24),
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
          // Header produk
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 56,
                  height: 56,
                  color: accent.withValues(alpha: 0.12),
                  child: p.imgUrl.isNotEmpty
                      ? Image.network(
                          p.imgUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              Icon(Icons.eco_rounded, color: accent),
                        )
                      : Icon(
                          _isDurian
                              ? Icons.workspace_premium_rounded
                              : Icons.eco_rounded,
                          color: accent,
                          size: 28,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        PosStatusBadge(
                          label: _isDurian
                              ? 'Harga Manual • Berat / Butir'
                              : (p.isDynamicPrice
                                  ? 'Mulai ${formatRupiah(p.price > 0 ? p.price : 50000)}/${formatPriceUnitLabel(p.unit)}'
                                  : '${formatRupiah(_effectiveUnitPrice)}/${formatPriceUnitLabel(p.unit)}'),
                          color: accent,
                          compact: true,
                        ),
                        PosStatusBadge(
                          label: p.isMadeToOrderJuice && p.stock <= 0
                              ? 'Buat Segar'
                              : (p.stock < 0
                                  ? 'Minus ${formatQtyUnit(p.stock, p.unit)}'
                                  : 'Stok ${formatQtyUnit(p.stock, p.unit)}'),
                          color: p.stock < 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0284C7),
                          compact: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Banner 1-Ketuk Paket Hemat (mis. 4 Butir = Rp 100.000)
          if (p.hasBundlePromo) ...[
            const SizedBox(height: 12),
            NfPressScale(
              onTap: _applyBundlePromo,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFD97706), Color(0xFFEA580C)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.local_offer_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Paket Hemat: Beli ${p.bundleQty} ${p.unit} = ${formatRupiah(p.bundlePrice)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.6,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'Pakai Paket',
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
          ],

          // Opsi Satuan Durian: Berat (Kg / Gram) vs Butir!
          if (_isDurian) ...[
            const SizedBox(height: 14),
            NfSlidingSegment(
              options: const ['Gram', 'Butir'],
              labels: const ['Berat (Kg / Gram)', 'Butir'],
              selected: _selectedUnit,
              accentColor: accent,
              onSelect: _switchDurianUnit,
            ),
          ] else if (!p.isDynamicPrice) ...[
            // Mode Input Non-Durian: Berat/Jumlah vs Beli Nominal (Rp)
            const SizedBox(height: 14),
            NfSlidingSegment(
              options: const ['qty', 'nominal'],
              labels: [
                _isGram ? 'Timbang Berat (Gram)' : 'Jumlah (${p.unit})',
                'Beli Nominal (Rp)',
              ],
              selected: _inputMode,
              accentColor: accent,
              onSelect: (m) => setState(() => _inputMode = m),
            ),
          ],

          const SizedBox(height: 14),
          if (_isDurian || _inputMode == 'qty') ...[
            AnimatedSwitcher(
              duration: NfMotion.d(NfMotion.fast),
              child: (_isGram || _isButir)
                  ? Column(
                      key: ValueKey('presets_$_activeUnit'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            for (final pr in (_isGram ? gramPresets : butirPresets))
                              PosPillChip(
                                label: pr.label,
                                selected: (_effectiveQty - pr.qty).abs() < 0.01,
                                color: accent,
                                compact: true,
                                onTap: () => setState(
                                  () => _qtyCtrl.text = formatIntThousands(pr.qty.round()),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType: _isGram
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: _isGram
                        ? const [NfThousandsInputFormatter(maxDigits: 7)]
                        : null,
                    decoration: InputDecoration(
                      labelText:
                          _isGram ? 'Berat Aktual (Gram)' : 'Jumlah ($_activeUnit)',
                      suffixText: _isGram && _effectiveQty >= 1000
                          ? '= ${formatQtyUnit(_effectiveQty, _activeUnit)}'
                          : _activeUnit,
                    ),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 8),
                _stepBtn(
                  icon: Icons.remove_rounded,
                  onTap: () {
                    final next = (_effectiveQty - _unitStep)
                        .clamp(_unitStep, 999999.0);
                    _qtyCtrl.text = _isGram
                        ? formatIntThousands(next.round())
                        : '${next.round()}';
                  },
                ),
                const SizedBox(width: 6),
                _stepBtn(
                  icon: Icons.add_rounded,
                  onTap: () {
                    final next = _effectiveQty + _unitStep;
                    _qtyCtrl.text = _isGram
                        ? formatIntThousands(next.round())
                        : '${next.round()}';
                  },
                ),
              ],
            ),
          ] else ...[
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final nom in const [10000, 15000, 20000, 25000, 50000, 100000])
                  PosPillChip(
                    label: formatShortRupiah(nom),
                    selected: _nomCtrl.text.replaceAll(RegExp(r'\D'), '') == '$nom',
                    color: accent,
                    compact: true,
                    onTap: () => setState(() => _nomCtrl.text = formatIntThousands(nom)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nomCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const [NfThousandsInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Nominal Beli (Rp)',
                prefixText: 'Rp ',
                helperText: _effectiveQty > 0
                    ? 'Estimasi berat/jumlah: ${formatQtyUnit(_effectiveQty, _activeUnit)}'
                    : null,
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ],

          // === KARTU HARGA MANUAL DURIAN (Selalu tampil untuk semua Durian!) ===
          if (_isDurian) ...[
            const SizedBox(height: 14),
            PosCard(
              tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
              borderColor: const Color(0xFFD97706).withValues(alpha: 0.34),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const PosSquircleIcon(
                        icon: Icons.sell_rounded,
                        color: Color(0xFFD97706),
                        size: 32,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Harga Manual Durian',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              'Ketik harga ${_isGram ? 'per Kg' : 'per Butir'} atau langsung Total Deal',
                              style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  NfSlidingSegment(
                    options: const ['unit', 'deal'],
                    labels: [
                      _isGram ? 'Harga / Kg' : 'Harga / Butir',
                      'Total Deal (Rp)',
                    ],
                    selected: _durianPriceMode,
                    accentColor: accent,
                    height: 38,
                    fontSize: 12,
                    onSelect: _switchDurianPriceMode,
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: NfMotion.d(NfMotion.fast),
                    child: _durianPriceMode == 'unit'
                        ? Column(
                            key: ValueKey('durian_unit_$_activeUnit'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _priceCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: InputDecoration(
                                  labelText: _isGram
                                      ? 'Harga Manual per Kg (Rp)'
                                      : 'Harga Manual per Butir (Rp)',
                                  hintText: _isGram
                                      ? 'Mis. 120.000'
                                      : 'Mis. 150.000',
                                  prefixText: 'Rp ',
                                  suffixIcon: _priceCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.close_rounded, size: 18),
                                          onPressed: () => setState(() => _priceCtrl.clear()),
                                        )
                                      : null,
                                  helperText: (_effectiveQty > 0 && _effectiveUnitPrice > 0)
                                      ? '${formatQtyUnit(_effectiveQty, _activeUnit)} × ${formatRupiah(_effectiveUnitPrice)}/${formatPriceUnitLabel(_activeUnit)} = ${formatRupiah(_grossAmount)}'
                                      : 'Wajib diisi harga kesepakatan kasir',
                                ),
                                style: const TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              if (_isSameUnitFamily && p.hasBundlePromo) ...[
                                const SizedBox(height: 8),
                                PosStatusBadge(
                                  label:
                                      'Promo Paket Otomatis: ${p.bundleQty} ${formatPriceUnitLabel(_activeUnit)} = ${formatRupiah(p.bundlePrice)}',
                                  icon: Icons.local_offer_rounded,
                                  color: const Color(0xFF15803D),
                                  compact: true,
                                ),
                              ],
                              if (_isSameUnitFamily && p.price > 0) ...[
                                const SizedBox(height: 8),
                                PosPillChip(
                                  label:
                                      'Pakai Ref ${formatRupiah(p.price)}/${formatPriceUnitLabel(_activeUnit)}',
                                  icon: Icons.bolt_rounded,
                                  selected: (_effectiveUnitPrice - p.price).abs() < 1,
                                  color: accent,
                                  compact: true,
                                  onTap: () => setState(
                                    () => _priceCtrl.text = formatIntThousands(p.price.round()),
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            key: ValueKey('durian_deal_$_activeUnit'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _lumpSumCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: const [NfThousandsInputFormatter()],
                                decoration: InputDecoration(
                                  labelText:
                                      'Total Deal untuk ${formatQtyUnit(_effectiveQty > 0 ? _effectiveQty : (_isGram ? 1000 : 1), _activeUnit)} (Rp)',
                                  hintText: 'Mis. 150.000',
                                  prefixText: 'Rp ',
                                  suffixIcon: _lumpSumCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.close_rounded, size: 18),
                                          onPressed: () =>
                                              setState(() => _lumpSumCtrl.clear()),
                                        )
                                      : null,
                                  helperText: (_dealTotal > 0 && _effectiveQty > 0)
                                      ? 'Setara ${formatRupiah(_effectiveUnitPrice)}/${formatPriceUnitLabel(_activeUnit)}'
                                      : 'Harga borongan / deal langsung (tanpa perlu diskon manual)',
                                ),
                                style: const TextStyle(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (belowCost) ...[
                    const SizedBox(height: 8),
                    _buildBelowCostBanner(p),
                  ],
                ],
              ),
            ),
          ] else if (_allowCustomPrice) ...[
            // Kotak Harga Dinamis Non-Durian / Harga Reseller / Harga Karyawan
            const SizedBox(height: 14),
            PosCard(
              tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
              borderColor: const Color(0xFFD97706).withValues(alpha: 0.30),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const PosSquircleIcon(
                        icon: Icons.sell_rounded,
                        color: Color(0xFFD97706),
                        size: 32,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.isDynamicPrice
                              ? 'Harga Kesepakatan Kasir (Fleksibel)'
                              : 'Harga Khusus ${widget.vm.buyerMode.toUpperCase()}',
                          style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _priceCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [NfThousandsInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'Harga Satuan per ${formatPriceUnitLabel(_activeUnit)} (Rp)',
                      prefixText: 'Rp ',
                    ),
                    style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                  ),
                  if (_showBoronganBox) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _lumpSumCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [NfThousandsInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Atau Harga Borongan Total (opsional)',
                        prefixText: 'Rp ',
                      ),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ],
                  if (belowCost) ...[
                    const SizedBox(height: 8),
                    _buildBelowCostBanner(p),
                  ],
                ],
              ),
            ),
          ],

          // Preview Stok Minus (v164.0)
          if (willGoMinus) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: isDark ? 0.18 : 0.09),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.30)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.inventory_2_outlined, color: Color(0xFFDC2626), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Stok sistem akan menjadi ${formatQtyUnit(afterStock, p.unit)} (Jual Minus diizinkan — otomatis lunas saat input Kulak).',
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Diskon Per Item (dilindungi RBAC canManualDiscountCart) & Catatan
          if (widget.vm.canManualDiscountCart) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _discCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: _discType == 'nominal'
                        ? const [NfThousandsInputFormatter()]
                        : null,
                    decoration: InputDecoration(
                      labelText: _discType == 'percent' ? 'Diskon Item (%)' : 'Diskon Item (Rp)',
                      prefixText: _discType == 'percent' ? null : 'Rp ',
                      suffixText: _discType == 'percent' ? '%' : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 112,
                  child: NfSlidingSegment(
                    options: const ['nominal', 'percent'],
                    labels: const ['Rp', '%'],
                    selected: _discType,
                    accentColor: accent,
                    height: 48,
                    onSelect: (v) => setState(() => _discType = v),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            decoration: InputDecoration(
              labelText: _isDurian
                  ? 'Catatan Durian (opsional, mis. Kupas / Manis Pahit / Matang Pohon)'
                  : 'Catatan item (opsional, mis. Kupas / Matang Pohon)',
            ),
          ),

          const SizedBox(height: 18),
          // Ringkasan subtotal & tombol simpan
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isDurian
                          ? 'Subtotal (${formatQtyUnit(_effectiveQty, _activeUnit)})'
                          : 'Subtotal Item',
                      style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                    ),
                    if (_discountAmount > 0)
                      Text(
                        'Hemat ${formatRupiah(_discountAmount)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF15803D),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                  ],
                ),
                NfRollingPrice(
                  amount: _netSubtotal,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: isDark ? Color.lerp(accent, Colors.white, 0.35)! : accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PosGradientButton(
            label: widget.existingItem != null
                ? 'Perbarui di Keranjang'
                : 'Tambah ke Keranjang',
            icon: Icons.add_shopping_cart_rounded,
            colors: _isDurian
                ? const [Color(0xFFD97706), Color(0xFFEA580C)]
                : const [Color(0xFF0F766E), Color(0xFF15803D)],
            disabled: _netSubtotal <= 0,
            onTap: _confirm,
          ),
        ],
      ),
    );
  }

  Widget _buildBelowCostBanner(PosProduct p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: NfColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: NfColors.danger, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              // RBAC KETAT: HPP hanya tampil ke Strict Owner!
              widget.vm.canSeeHpp
                  ? 'Peringatan: di bawah modal HPP (${formatRupiah(p.cost)})'
                  : 'Peringatan: harga di bawah batas modal toko.',
              style: const TextStyle(
                color: NfColors.danger,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBtn({required IconData icon, required VoidCallback onTap}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NfPressScale(
      onTap: () {
        NfMotion.tap();
        onTap();
      },
      child: Container(
        width: 46,
        height: 48,
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.09)
              : const Color(0xFFEAF3EE),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, size: 22),
      ),
    );
  }
}
