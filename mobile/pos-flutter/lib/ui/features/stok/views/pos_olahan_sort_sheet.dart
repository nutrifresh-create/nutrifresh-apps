import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_product_picker_sheet.dart';

/// Sheet Sortir Buah Kematangan ke Wadah Olahan (Jus & Buah Potong).
/// - Memindahkan buah yang mulai terlalu matang dari Rak Display -> Wadah Olahan (tanpa bikin SKU baru!)
/// - Opsional mencatat gram bagian busuk yang dibuang saat sortir
/// - Saat kasir menjual Jus / Buah Potong, POS otomatis memotong Wadah Olahan dulu baru Rak Display!
class PosOlahanSortSheet extends StatefulWidget {
  const PosOlahanSortSheet({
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
        maxWidth: MediaQuery.sizeOf(context).width >= 760 ? 640 : null,
        builder: (_) => PosOlahanSortSheet(vm: vm, initialProduct: initialProduct),
      );

  @override
  State<PosOlahanSortSheet> createState() => _PosOlahanSortSheetState();
}

class _PosOlahanSortSheetState extends State<PosOlahanSortSheet> {
  PosProduct? _selected;
  String _unitMode = 'Gram'; // 'Gram' | 'Kg'
  final _olahanCtrl = TextEditingController();
  final _wasteCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  bool _clearing = false;
  String? _confirmClearId;

  List<PosProduct> get _fruits => widget.vm.products
      .where((p) =>
          p.active &&
          !p.isSupply &&
          !p.isMadeToOrderJuice &&
          !p.isParcel &&
          !p.isCutFruit)
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  PosProduct? _liveSelected(List<PosProduct> fruits) {
    final s = _selected;
    if (s == null) return fruits.isNotEmpty ? fruits.first : null;
    return firstOrNullOf(fruits.where((f) => f.id == s.id)) ?? s;
  }

  @override
  void initState() {
    super.initState();
    final fruits = _fruits;
    _selected = widget.initialProduct ?? (fruits.isNotEmpty ? fruits.first : null);
    _unitMode = _selected?.unit.toLowerCase() == 'gram' ? 'Gram' : (_selected?.unit ?? 'Pcs');
  }

  @override
  void dispose() {
    _olahanCtrl.dispose();
    _wasteCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  double _parseQtyBase(PosProduct? p, String raw, {bool forceGram = false}) {
    final clean = raw.trim().replaceAll(',', '.');
    if (clean.isEmpty) return 0;
    if (p == null) return 0;
    if (p.unit.toLowerCase() == 'gram') {
      if (!forceGram && _unitMode == 'Kg') {
        return (double.tryParse(clean) ?? 0) * 1000.0;
      }
      return parseFormattedInt(raw).toDouble();
    }
    return double.tryParse(clean) ?? 0;
  }

  Future<void> _submit() async {
    final p = _liveSelected(_fruits);
    if (p == null) {
      PosToast.show(context, 'Pilih buah terlebih dahulu.', isWarning: true);
      return;
    }
    final olahanQty = _parseQtyBase(p, _olahanCtrl.text);
    final wasteQty = _parseQtyBase(p, _wasteCtrl.text, forceGram: true);
    if (olahanQty <= 0 && wasteQty <= 0) {
      PosToast.show(
        context,
        'Masukkan berat buah yang masuk Wadah Olahan.',
        isWarning: true,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.vm.moveToOlahanStock(
        product: p,
        olahanQty: olahanQty,
        wasteQty: wasteQty,
        note: _noteCtrl.text.trim(),
      );
      if (!mounted) return;
      NfMotion.success();
      PosToast.show(
        context,
        '${formatQtyUnit(olahanQty, p.unit)} ${p.name} masuk Wadah Olahan!',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handleClearOlahan(PosProduct p) async {
    if (_clearing || p.olahanStock <= 0) return;
    if (_confirmClearId != p.id) {
      NfMotion.tap();
      setState(() => _confirmClearId = p.id);
      return;
    }
    setState(() => _clearing = true);
    try {
      final cleared = await widget.vm.clearOlahanStock(
        product: p,
        note: _noteCtrl.text.trim(),
      );
      if (!mounted) return;
      NfMotion.success();
      setState(() {
        _confirmClearId = null;
      });
      PosToast.show(
        context,
        'Wadah Olahan ${p.name} dinolkan (susut ${formatQtyUnit(cleared, p.unit)} tercatat).',
      );
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final fruits = _fruits;
    final inOlahan = fruits.where((f) => f.olahanStock > 0).toList()
      ..sort((a, b) => b.olahanStock.compareTo(a.olahanStock));
    final sel = _liveSelected(fruits);
    final isGram = sel?.unit.toLowerCase() == 'gram';
    final isArmedClear = sel != null && _confirmClearId == sel.id;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        maxChildSize: 0.94,
        minChildSize: 0.50,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const PosSectionHeader(
              title: 'Sortir ke Wadah Olahan (Jus / Potong)',
              subtitle:
                  'Pisahkan buah mulai kematangan dari rak display agar otomatis diprioritaskan untuk Jus & Buah Potong.',
              color: Color(0xFFD97706),
            ),
            const SizedBox(height: 12),

            // Daftar stok yang sedang ada di Wadah Olahan
            if (inOlahan.isNotEmpty) ...[
              PosCard(
                padding: const EdgeInsets.all(11),
                radius: 16,
                tintColor: const Color(0xFFD97706)
                    .withValues(alpha: isDark ? 0.18 : 0.08),
                borderColor: const Color(0xFFD97706).withValues(alpha: 0.35),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Isi Wadah Olahan Saat Ini (${inOlahan.length} Buah) — Ketuk untuk pilih / kosongkan',
                      style: const TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFB45309),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in inOlahan)
                          NfPressScale(
                            onTap: () => setState(() {
                              _selected = f;
                              _confirmClearId = null;
                              _unitMode =
                                  f.unit.toLowerCase() == 'gram' ? 'Gram' : f.unit;
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4.5,
                              ),
                              decoration: BoxDecoration(
                                color: sel?.id == f.id
                                    ? const Color(0xFFD97706)
                                    : (isDark ? NfColors.cardDark : Colors.white),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: const Color(0xFFD97706)
                                      .withValues(alpha: sel?.id == f.id ? 0.9 : 0.40),
                                ),
                              ),
                              child: Text(
                                '${f.name}: ${formatQtyUnit(f.olahanStock, f.unit)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: sel?.id == f.id ? Colors.white : null,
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
            ],

            // Pemilih Buah
            NfPressScale(
              onTap: () async {
                final picked = await PosProductPickerSheet.show(
                  context,
                  products: fruits,
                  title: 'Pilih Buah yang Disortir',
                  accent: const Color(0xFFD97706),
                  selected: sel,
                );
                if (picked != null && mounted) {
                  setState(() {
                    _selected = picked;
                    _confirmClearId = null;
                    _unitMode =
                        picked.unit.toLowerCase() == 'gram' ? 'Gram' : picked.unit;
                  });
                }
              },
              child: PosCard(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                radius: 15,
                child: Row(
                  children: [
                    const PosSquircleIcon(
                      icon: Icons.eco_rounded,
                      color: Color(0xFFD97706),
                      size: 38,
                      iconSize: 19,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sel?.name ?? 'Pilih Buah...',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (sel != null)
                            Text(
                              'Display: ${formatQtyUnit(sel.stock, sel.unit)} • Olahan: ${formatQtyUnit(sel.olahanStock, sel.unit)}',
                              style: TextStyle(fontSize: 11.2, color: muted),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
            ),

            // Tombol cepat "Wadah Habis (0)" saat buah terpilih masih ada sisa di Wadah Olahan
            if (sel != null && sel.olahanStock > 0) ...[
              const SizedBox(height: 10),
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 15,
                tintColor: const Color(0xFFDC2626)
                    .withValues(alpha: isDark ? 0.18 : 0.06),
                borderColor: const Color(0xFFDC2626)
                    .withValues(alpha: isArmedClear ? 0.70 : 0.30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.cleaning_services_rounded,
                          size: 16,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Wadah Fisik ${sel.name} Sudah Habis?',
                            style: const TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                        PosStatusBadge(
                          label: formatQtyUnit(sel.olahanStock, sel.unit),
                          color: const Color(0xFFDC2626),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Nolkan sisa sistem (selisih kulit/biji) ke laporan susut tanpa mengubah stok Rak Display.',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: PosGradientButton(
                            label: isArmedClear
                                ? 'Ketuk Lagi: Nolkan ${formatQtyUnit(sel.olahanStock, sel.unit)}'
                                : 'Wadah Habis (0)',
                            icon: isArmedClear
                                ? Icons.check_circle_rounded
                                : Icons.delete_sweep_rounded,
                            colors: isArmedClear
                                ? const [Color(0xFFB91C1C), Color(0xFFDC2626)]
                                : const [Color(0xFFDC2626), Color(0xFFEA580C)],
                            height: 40,
                            loading: _clearing,
                            onTap: () => _handleClearOlahan(sel),
                          ),
                        ),
                        if (isArmedClear) ...[
                          const SizedBox(width: 8),
                          NfPressScale(
                            onTap: () => setState(() => _confirmClearId = null),
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: muted.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                'Batal',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: muted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            if (isGram) ...[
              Row(
                children: [
                  const Text(
                    'Satuan Input',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  for (final u in ['Gram', 'Kg'])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: PosPillChip(
                        label: u,
                        selected: _unitMode == u,
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () => setState(() => _unitMode = u),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],

            TextField(
              controller: _olahanCtrl,
              keyboardType: TextInputType.numberWithOptions(
                decimal: !isGram || _unitMode == 'Kg',
              ),
              inputFormatters: isGram && _unitMode == 'Gram'
                  ? const [NfThousandsInputFormatter()]
                  : null,
              decoration: InputDecoration(
                labelText: 'Masuk Wadah Olahan (${isGram ? _unitMode : (sel?.unit ?? 'Pcs')}) *',
                hintText: isGram && _unitMode == 'Gram'
                    ? 'Contoh: 1.500 (otomatis potong Display -> masuk Olahan)'
                    : 'Contoh: 1.5',
                prefixIcon: const Icon(Icons.kitchen_rounded),
              ),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _wasteCtrl,
              keyboardType: TextInputType.numberWithOptions(decimal: !isGram),
              inputFormatters: isGram ? const [NfThousandsInputFormatter()] : null,
              decoration: InputDecoration(
                labelText:
                    'Bagian Busuk Dibuang — Opsional (${isGram ? 'Gram' : (sel?.unit ?? 'Pcs')})',
                hintText: 'Kosongkan jika semua masih layak olah',
                prefixIcon: const Icon(Icons.delete_outline_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Catatan Sortir (opsional)',
                hintText: 'Mis. Mulai lembek dari rak display pagi',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 18),
            PosGradientButton(
              label: 'Pindahkan ke Wadah Olahan',
              icon: Icons.move_down_rounded,
              colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
