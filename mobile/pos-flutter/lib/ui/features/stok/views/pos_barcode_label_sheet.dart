import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/escpos_builder.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Studio Cetak Stiker Barcode & Label Harga Rak (Satuan & Massal Multi-SKU).
/// Mendukung protokol ESC/POS Thermal, TSPL Label Gap (`SIZE/GAP/BARCODE/PRINT`),
/// serta ekspor gambar PNG stiker untuk dibagikan atau dicetak lewat komputer.
class PosBarcodeLabelSheet extends StatefulWidget {
  const PosBarcodeLabelSheet({
    super.key,
    required this.vm,
    this.initialProduct,
  });

  final PosViewModel vm;
  final PosProduct? initialProduct;

  static Future<void> show(
    BuildContext context, {
    required PosViewModel vm,
    PosProduct? initialProduct,
  }) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosBarcodeLabelSheet(
          vm: vm,
          initialProduct: initialProduct,
        ),
      );

  @override
  State<PosBarcodeLabelSheet> createState() => _PosBarcodeLabelSheetState();
}

class _PosBarcodeLabelSheetState extends State<PosBarcodeLabelSheet> {
  final _previewKey = GlobalKey();
  late String _protocol; // 'escpos' | 'tspl'
  late String _sizePreset; // '30x20' | '40x30' | '50x30' | '58x40'
  String _search = '';
  final Map<String, int> _copiesById = {};
  bool _printing = false;
  bool _sharingPng = false;

  @override
  void initState() {
    super.initState();
    _protocol = widget.vm.settings.labelPrinterProtocol;
    _sizePreset = widget.vm.settings.labelSizePreset;
    if (widget.initialProduct != null) {
      _copiesById[widget.initialProduct!.id] = 1;
    }
  }

  List<PosProduct> get _allSelectable {
    return widget.vm.products
        .where((p) => !p.isHiddenInternal)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  PosProduct? get _previewProduct {
    if (widget.initialProduct != null) return widget.initialProduct;
    for (final entry in _copiesById.entries) {
      if (entry.value > 0) {
        final found = firstOrNullOf(widget.vm.products.where((p) => p.id == entry.key));
        if (found != null) return found;
      }
    }
    return _allSelectable.isNotEmpty ? _allSelectable.first : null;
  }

  int get _totalStickers =>
      _copiesById.values.fold<int>(0, (sum, c) => sum + (c > 0 ? c : 0));

  Future<void> _printAll() async {
    final entries = _copiesById.entries.where((e) => e.value > 0).toList();
    if (entries.isEmpty) {
      PosToast.show(context, 'Pilih minimal 1 produk untuk dicetak stikernya.', isWarning: true);
      return;
    }
    setState(() => _printing = true);
    try {
      var printedCount = 0;
      for (final e in entries) {
        final prod = firstOrNullOf(widget.vm.products.where((p) => p.id == e.key));
        if (prod == null) continue;
        final bytes = _protocol == 'tspl'
            ? EscPosBuilder.buildProductBarcodeTspl(
                product: prod,
                storeName: widget.vm.settings.storeName,
                sizePreset: _sizePreset,
                copies: e.value,
              )
            : EscPosBuilder.buildProductBarcodeEscPos(
                product: prod,
                storeName: widget.vm.settings.storeName,
                thermalWidth: widget.vm.thermalWidth,
                copies: e.value,
              );
        await widget.vm.printRawThermalBytes(bytes);
        printedCount += e.value;
      }
      if (mounted) {
        NfMotion.success();
        PosToast.show(context, '$printedCount stiker barcode ($_protocol) terkirim ke printer!');
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _sharePreviewPng() async {
    final prod = _previewProduct;
    if (prod == null) return;
    setState(() => _sharingPng = true);
    try {
      final boundary = _previewKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('Pratinjau stiker belum siap.');
      final img = await boundary.toImage(pixelRatio: 3.0);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('Gagal merender gambar stiker.');
      await nfSharePngBytes(
        bd.buffer.asUint8List(),
        fileName: 'Stiker_${prod.name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}.png',
        text: 'Stiker Harga & Barcode ${prod.name} (${formatRupiah(prod.price)}/${prod.displayUnitLabel})',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor PNG: $e', isError: true);
    } finally {
      if (mounted) setState(() => _sharingPng = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0284C7);
    final preview = _previewProduct;

    final q = _search.trim().toLowerCase();
    final filtered = _allSelectable.where((p) {
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.barcode.toLowerCase().contains(q) ||
          p.pluCode.toLowerCase().contains(q);
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.58,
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
                    const PosSquircleIcon(icon: Icons.qr_code_rounded, color: accent, size: 42, iconSize: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.initialProduct != null
                                ? 'Cetak Stiker Harga & Barcode'
                                : 'Cetak Stiker Barcode Massal',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Dipilih: ${_copiesById.values.where((v) => v > 0).length} produk ($_totalStickers stiker)',
                            style: TextStyle(fontSize: 11.4, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: sc,
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
              children: [
                // 1. LIVE STICKER PREVIEW
                if (preview != null)
                  RepaintBoundary(
                    key: _previewKey,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.black87, width: 1.4),
                      ),
                      child: Column(
                        children: [
                          Text(
                            widget.vm.settings.storeName.toUpperCase(),
                            style: const TextStyle(
                              color: Color(0xFF0F766E),
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            preview.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${formatRupiah(preview.price)} / ${preview.displayUnitLabel}',
                            style: const TextStyle(
                              color: Color(0xFF15803D),
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Visual bar code representation
                          SizedBox(
                            height: 38,
                            child: CustomPaint(
                              size: const Size(210, 38),
                              painter: _Code128PreviewPainter(
                                code: preview.barcode.isNotEmpty
                                    ? preview.barcode
                                    : (preview.pluCode.isNotEmpty ? preview.pluCode : preview.id),
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'PLU: ${preview.pluCode.isNotEmpty ? preview.pluCode : '-'}  •  ${preview.barcode.isNotEmpty ? preview.barcode : preview.id}',
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 10.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),

                // 2. PROTOKOL & UKURAN STIKER
                PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Protokol & Ukuran Stiker', style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: PosPillChip(
                              label: 'ESC/POS Thermal',
                              selected: _protocol == 'escpos',
                              color: const Color(0xFF0F766E),
                              compact: true,
                              onTap: () => setState(() => _protocol = 'escpos'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: PosPillChip(
                              label: 'TSPL Label Gap',
                              selected: _protocol == 'tspl',
                              color: accent,
                              compact: true,
                              onTap: () => setState(() => _protocol = 'tspl'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final sz in const ['30x20', '40x30', '50x30', '58x40'])
                            PosPillChip(
                              label: '$sz mm',
                              selected: _sizePreset == sz,
                              color: const Color(0xFF4F46E5),
                              compact: true,
                              onTap: () => setState(() => _sizePreset = sz),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 3. PILIH PRODUK & JUMLAH COPY
                if (widget.initialProduct == null) ...[
                  TextField(
                    onChanged: (v) => setState(() => _search = v),
                    decoration: const InputDecoration(
                      hintText: 'Cari buah / PLU untuk cetak stiker massal...',
                      prefixIcon: Icon(Icons.search_rounded, size: 19),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                for (final p in (widget.initialProduct != null
                    ? [widget.initialProduct!]
                    : filtered.take(50)))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: PosCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      radius: 15,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                                Text(
                                  '${formatRupiah(p.price)}/${p.displayUnitLabel} • PLU ${p.pluCode.isNotEmpty ? p.pluCode : '-'}',
                                  style: TextStyle(fontSize: 11.2, color: muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              final cur = _copiesById[p.id] ?? 0;
                              if (cur > 0) setState(() => _copiesById[p.id] = cur - 1);
                            },
                            icon: const Icon(Icons.remove_rounded, size: 16),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${_copiesById[p.id] ?? 0}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              final cur = _copiesById[p.id] ?? 0;
                              setState(() => _copiesById[p.id] = cur + 1);
                            },
                            icon: const Icon(Icons.add_rounded, size: 16),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sharingPng ? null : _sharePreviewPng,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.image_rounded, size: 18),
                      label: const Text('Unduh PNG', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: PosGradientButton(
                      label: 'Cetak $_totalStickers Stiker',
                      icon: Icons.print_rounded,
                      colors: const [accent, Color(0xFF0F766E)],
                      height: 48,
                      loading: _printing,
                      disabled: _totalStickers == 0,
                      onTap: _printAll,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Code128PreviewPainter extends CustomPainter {
  const _Code128PreviewPainter({required this.code});
  final String code;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    final chars = code.isEmpty ? '000000' : code;
    final totalBars = chars.length * 6 + 10;
    final barW = size.width / totalBars;
    var x = 0.0;
    for (var i = 0; i < totalBars; i++) {
      final hash = (i < 4 || i > totalBars - 5)
          ? (i % 2 == 0)
          : (((chars.codeUnitAt(i % chars.length) + i * 7) % 3) != 0);
      if (hash) {
        canvas.drawRect(Rect.fromLTWH(x, 0, barW * 0.82, size.height), paint);
      }
      x += barW;
    }
  }

  @override
  bool shouldRepaint(covariant _Code128PreviewPainter oldDelegate) => oldDelegate.code != code;
}
