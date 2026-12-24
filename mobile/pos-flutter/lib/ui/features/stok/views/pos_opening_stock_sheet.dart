import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Modal **Saldo Awal Stok Riil (Go-Live / Reset Trial)** —
/// Memudahkan transisi dari masa trial ke stok fisik nyata di rak:
/// 1. Tombol **Nolkan Stok Trial** (khusus Owner) — mengeset stok buah/bahan ke 0
///    **tanpa** mencatat kerugian susut (Waste) & **tanpa** memotong kas.
/// 2. **Input Massal 1 Layar** — isi berat fisik (Kg) / jumlah fisik (Pcs/Butir/Pack) + HPP modal
///    untuk banyak produk sekaligus lalu simpan 1 klik sebagai `Saldo Awal Stok Riil`.
class PosOpeningStockSheet extends StatefulWidget {
  const PosOpeningStockSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<bool?> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<bool>(
        context: context,
        builder: (_) => PosOpeningStockSheet(vm: vm),
      );

  @override
  State<PosOpeningStockSheet> createState() => _PosOpeningStockSheetState();
}

class _PosOpeningStockSheetState extends State<PosOpeningStockSheet> {
  final _searchCtrl = TextEditingController();
  final _noteCtrl = TextEditingController(text: 'Stok Fisik Awal Go-Live');
  String _catFilter = 'ALL'; // ALL | LOKAL | IMPOR | DURIAN | POTONG | BAHAN | NONZERO
  bool _saving = false;
  bool _resetting = false;

  /// Draft teks per productId agar input tetap terjaga saat filter/scroll berganti
  final Map<String, TextEditingController> _qtyCtrls = {};
  final Map<String, TextEditingController> _costCtrls = {};
  final Map<String, double> _draftBaseQty = {};
  final Map<String, double> _draftCost = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    _noteCtrl.dispose();
    for (final c in _qtyCtrls.values) {
      c.dispose();
    }
    for (final c in _costCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<PosProduct> get _eligibleProducts {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = widget.vm.products.where((p) {
      if (!p.active) return false;
      if (p.isParcel || p.isMadeToOrderJuice) return false;
      if (q.isNotEmpty) {
        final match = p.name.toLowerCase().contains(q) ||
            p.barcode.toLowerCase().contains(q) ||
            p.category.toLowerCase().contains(q);
        if (!match) return false;
      }
      switch (_catFilter) {
        case 'LOKAL':
          return p.category == 'Buah Lokal' && !p.isDurian;
        case 'IMPOR':
          return p.category == 'Buah Impor' && !p.isDurian;
        case 'DURIAN':
          return p.isDurian;
        case 'POTONG':
          return p.category.toLowerCase().contains('potong');
        case 'BAHAN':
          return p.isSupply;
        case 'NONZERO':
          return p.stock.abs() >= 0.001;
        default:
          return true;
      }
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  String _formatStockInputInit(PosProduct p) {
    final isGram = p.unit.toLowerCase() == 'gram';
    if (isGram) {
      final kg = p.stock / 1000.0;
      if (kg == kg.roundToDouble()) return '${kg.round()}';
      return kg.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return '${p.stock.round()}';
  }

  TextEditingController _ctrlForQty(PosProduct p) {
    return _qtyCtrls.putIfAbsent(
      p.id,
      () => TextEditingController(text: _formatStockInputInit(p)),
    );
  }

  TextEditingController _ctrlForCost(PosProduct p) {
    return _costCtrls.putIfAbsent(
      p.id,
      () => TextEditingController(
        text: p.cost > 0 ? formatIntThousands(p.cost.round()) : '',
      ),
    );
  }

  int get _changedCount {
    final ids = <String>{};
    for (final p in widget.vm.products) {
      if (_draftBaseQty.containsKey(p.id) && (_draftBaseQty[p.id]! - p.stock).abs() >= 0.001) {
        ids.add(p.id);
      }
      if (widget.vm.canSeeHpp &&
          _draftCost.containsKey(p.id) &&
          _draftCost[p.id]! > 0 &&
          (_draftCost[p.id]! - p.cost).abs() > 0.5) {
        ids.add(p.id);
      }
    }
    return ids.length;
  }

  void _syncControllersAfterReload() {
    for (final p in widget.vm.products) {
      if (_qtyCtrls.containsKey(p.id)) {
        _qtyCtrls[p.id]!.text = _formatStockInputInit(p);
      }
      if (_costCtrls.containsKey(p.id)) {
        _costCtrls[p.id]!.text = p.cost > 0 ? formatIntThousands(p.cost.round()) : '';
      }
    }
    _draftBaseQty.clear();
    _draftCost.clear();
  }

  Future<void> _handleResetTrial({required bool includeSupplies}) async {
    final labelScope = includeSupplies ? 'SEMUA Buah & Bahan/Perlengkapan' : 'SEMUA Buah (Bahan tetap aman)';
    final ok = await showPosConfirmSheet(
      context,
      title: 'Nolkan Stok Trial Cabang Ini?',
      message:
          'Seluruh stok $labelScope di cabang aktif akan direset menjadi 0 tanpa mencatat kerugian susut (Waste) dan tanpa mengubah kas.\n\nSetelah itu Anda bisa langsung mengisi berat/jumlah fisik riil di bawah ini.',
      confirmLabel: 'Ya, Nolkan ke 0',
      icon: Icons.restart_alt_rounded,
      color: const Color(0xFFD97706),
    );
    if (!ok || !mounted) return;
    setState(() => _resetting = true);
    try {
      final count = await widget.vm.resetTrialStockToZero(
        includeSupplies: includeSupplies,
      );
      if (!mounted) return;
      _syncControllersAfterReload();
      NfMotion.success();
      PosToast.show(
        context,
        count > 0
            ? '$count item berhasil dinolkan (0 log susut). Silakan isi stok fisik riil!'
            : 'Semua stok pada cakupan ini sudah 0.',
      );
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  Future<void> _handleSaveAll() async {
    final entries = <({PosProduct product, double targetBaseQty, double? newCost})>[];
    for (final p in widget.vm.products) {
      final hasQty = _draftBaseQty.containsKey(p.id) && (_draftBaseQty[p.id]! - p.stock).abs() >= 0.001;
      final hasCost = widget.vm.canSeeHpp &&
          _draftCost.containsKey(p.id) &&
          _draftCost[p.id]! > 0 &&
          (_draftCost[p.id]! - p.cost).abs() > 0.5;
      if (hasQty || hasCost) {
        entries.add((
          product: p,
          targetBaseQty: hasQty ? _draftBaseQty[p.id]! : p.stock,
          newCost: hasCost ? _draftCost[p.id] : null,
        ));
      }
    }
    if (entries.isEmpty) {
      PosToast.show(context, 'Belum ada perubahan stok atau HPP yang diisi.', isWarning: true);
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await widget.vm.submitBulkOpeningStock(
        entries,
        note: _noteCtrl.text,
      );
      if (!mounted) return;
      _syncControllersAfterReload();
      NfMotion.success();
      PosToast.show(
        context,
        'Saldo Awal Stok Riil $saved produk berhasil disimpan (0 log waste)!',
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

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final items = _eligibleProducts;
    final changed = _changedCount;
    final nonZeroFruitCount = vm.products
        .where((p) => p.active && !p.isParcel && !p.isMadeToOrderJuice && !p.isSupply && p.stock.abs() >= 0.001)
        .length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.60,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 14, 6),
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    const PosSquircleIcon(
                      icon: Icons.inventory_rounded,
                      color: Color(0xFF0F766E),
                      size: 40,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saldo Awal Stok Riil (Go-Live)',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Input stok fisik awal massal • Tanpa log susut & tanpa potong kas',
                            style: TextStyle(fontSize: 11.2, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                // 1. KARTU RESET STOK TRIAL (KHUSUS OWNER)
                if (vm.isStrictOwner) ...[
                  PosCard(
                    padding: const EdgeInsets.all(13),
                    tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.08),
                    borderColor: const Color(0xFFD97706).withValues(alpha: 0.32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.restart_alt_rounded, color: Color(0xFFD97706), size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Tahap 1: Nolkan Stok Trial ($nonZeroFruitCount buah ≠ 0)',
                                style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Bersihkan angka trial (mis. 1.000 Kg atau minus trial) menjadi 0 sebelum mengisi stok fisik riil di rak. Tidak masuk Laporan Susut/Waste.',
                          style: TextStyle(fontSize: 11, color: muted, height: 1.35),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: (_resetting || _saving)
                                  ? null
                                  : () => _handleResetTrial(includeSupplies: false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFB45309),
                                side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.5)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                              label: Text(
                                _resetting ? 'Memproses...' : 'Nolkan Buah Saja',
                                style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: (_resetting || _saving)
                                  ? null
                                  : () => _handleResetTrial(includeSupplies: true),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: NfColors.danger,
                                side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.delete_sweep_rounded, size: 16),
                              label: const Text(
                                'Nolkan Buah + Bahan',
                                style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // 2. CATATAN & PENCARIAN
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Saldo Awal (Tercatat di Kartu Stok)',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Cari nama buah, bahan, atau kode PLU...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in const [
                        ('ALL', 'Semua'),
                        ('LOKAL', 'Lokal'),
                        ('IMPOR', 'Impor'),
                        ('DURIAN', 'Durian'),
                        ('POTONG', 'Potong'),
                        ('BAHAN', 'Bahan'),
                        ('NONZERO', 'Stok ≠ 0'),
                      ]) ...[
                        PosPillChip(
                          label: f.$2,
                          selected: _catFilter == f.$1,
                          compact: true,
                          color: const Color(0xFF0F766E),
                          onTap: () => setState(() => _catFilter = f.$1),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 3. DAFTAR INPUT STOK FISIK MASSAL
                if (items.isEmpty)
                  PosCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'Tidak ada produk pada filter ini.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.4, color: muted),
                      ),
                    ),
                  )
                else
                  for (final p in items)
                    Builder(
                      builder: (_) {
                        final isGram = p.unit.toLowerCase() == 'gram';
                        final unitLbl = isGram ? 'Kg' : p.unit;
                        final qCtrl = _ctrlForQty(p);
                        final cCtrl = _ctrlForCost(p);
                        final hasQtyChange = _draftBaseQty.containsKey(p.id) &&
                            (_draftBaseQty[p.id]! - p.stock).abs() >= 0.001;
                        final hasCostChange = vm.canSeeHpp &&
                            _draftCost.containsKey(p.id) &&
                            _draftCost[p.id]! > 0 &&
                            (_draftCost[p.id]! - p.cost).abs() > 0.5;
                        final isDirty = hasQtyChange || hasCostChange;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PosCard(
                            padding: const EdgeInsets.all(11),
                            radius: 16,
                            borderColor: isDirty
                                ? const Color(0xFF0F766E).withValues(alpha: 0.65)
                                : null,
                            tintColor: isDirty
                                ? const Color(0xFF0F766E).withValues(alpha: isDark ? 0.14 : 0.05)
                                : null,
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
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13.4,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          Text(
                                            '${p.category} • Stok sistem: ${formatQtyUnit(p.stock, p.unit)}',
                                            style: TextStyle(fontSize: 10.8, color: muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isDirty)
                                      PosStatusBadge(
                                        label: hasQtyChange
                                            ? '→ ${formatQtyUnit(_draftBaseQty[p.id]!, p.unit)}'
                                            : 'HPP Diubah',
                                        color: const Color(0xFF0F766E),
                                        compact: true,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: qCtrl,
                                        keyboardType: TextInputType.numberWithOptions(
                                          decimal: isGram,
                                        ),
                                        onChanged: (v) {
                                          final raw = parseFormattedDecimal(v);
                                          final baseQty = isGram
                                              ? (raw * 1000.0).roundToDouble()
                                              : raw.roundToDouble();
                                          setState(() => _draftBaseQty[p.id] = baseQty < 0 ? 0 : baseQty);
                                        },
                                        decoration: InputDecoration(
                                          isDense: true,
                                          labelText: 'Stok Fisik ($unitLbl)',
                                          hintText: isGram ? 'Mis. 12.5' : 'Mis. 20',
                                          suffixText: unitLbl,
                                        ),
                                        style: const TextStyle(
                                          fontSize: 13.8,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    if (vm.canSeeHpp) ...[
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TextField(
                                          controller: cCtrl,
                                          keyboardType: TextInputType.number,
                                          inputFormatters: const [NfThousandsInputFormatter()],
                                          onChanged: (v) {
                                            final cVal = parseFormattedInt(v).toDouble();
                                            setState(() {
                                              if (cVal > 0) {
                                                _draftCost[p.id] = cVal;
                                              } else {
                                                _draftCost.remove(p.id);
                                              }
                                            });
                                          },
                                          decoration: InputDecoration(
                                            isDense: true,
                                            labelText: 'HPP / ${formatPriceUnitLabel(p.unit)}',
                                            prefixText: 'Rp ',
                                          ),
                                          style: const TextStyle(
                                            fontSize: 13.4,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
              ],
            ),
          ),
          // STICKY FOOTER SIMPAN MASSAL
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 16,
            ),
            decoration: BoxDecoration(
              color: isDark ? NfColors.cardDark : Colors.white,
              border: Border(
                top: BorderSide(
                  color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08),
                ),
              ),
            ),
            child: PosGradientButton(
              label: changed > 0
                  ? 'Simpan $changed Saldo Awal Stok Riil'
                  : 'Isi Stok Fisik di Atas untuk Menyimpan',
              icon: Icons.check_circle_rounded,
              colors: changed > 0
                  ? const [Color(0xFF0F766E), Color(0xFF15803D)]
                  : const [Color(0xFF64748B), Color(0xFF475569)],
              height: 46,
              loading: _saving,
              onTap: (_saving || _resetting || changed == 0) ? null : _handleSaveAll,
            ),
          ),
        ],
      ),
    );
  }
}
