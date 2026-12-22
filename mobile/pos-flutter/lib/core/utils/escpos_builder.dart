import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../../domain/models/pos_models.dart';
import 'qris_engine.dart';
import 'terbilang.dart';

/// Builder ESC/POS murni Dart (58mm = 32 char/baris, 80mm = 48 char/baris)
/// untuk Struk Penjualan, Laporan Tutup Shift (+ Rekap Khusus Durian), dan Tes Cetak.
class EscPosBuilder {
  EscPosBuilder._();

  static const List<int> _init = [0x1B, 0x40];
  static const List<int> _alignLeft = [0x1B, 0x61, 0x00];
  static const List<int> _alignCenter = [0x1B, 0x61, 0x01];
  static const List<int> _boldOn = [0x1B, 0x45, 0x01];
  static const List<int> _boldOff = [0x1B, 0x45, 0x00];
  static const List<int> _normalSize = [0x1D, 0x21, 0x00];
  static const List<int> _doubleHeight = [0x1D, 0x21, 0x01];
  static const List<int> _doubleSize = [0x1D, 0x21, 0x11];
  static const List<int> _partialCut = [0x1D, 0x56, 0x42, 0x00];

  static final Map<String, Uint8List> _logoRasterCache = {};

  /// Konversi buffer RGBA mentah menjadi perintah bitmap raster ESC/POS `GS v 0`.
  /// `width` akan dibulatkan ke kelipatan 8 byte lebar kertas thermal.
  static Uint8List encodeRgbaToEscPosRaster({
    required Uint8List rgba,
    required int width,
    required int height,
    int threshold = 175,
  }) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return Uint8List(0);
    }
    final widthBytes = (width + 7) >> 3;
    final bitmap = Uint8List(widthBytes * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final idx = (y * width + x) * 4;
        final a = rgba[idx + 3];
        if (a > 128) {
          final lum = 0.299 * rgba[idx] + 0.587 * rgba[idx + 1] + 0.114 * rgba[idx + 2];
          if (lum < threshold) {
            bitmap[y * widthBytes + (x >> 3)] |= (0x80 >> (x & 7));
          }
        }
      }
    }
    final out = BytesBuilder(copy: false)
      ..add([
        0x1D,
        0x76,
        0x30,
        0x00,
        widthBytes & 0xFF,
        (widthBytes >> 8) & 0xFF,
        height & 0xFF,
        (height >> 8) & 0xFF,
      ])
      ..add(bitmap);
    return out.toBytes();
  }

  /// Merender logo monokrom `assets/images/logo_print.png` menjadi raster ESC/POS (`GS v 0`).
  /// Hasil di-cache per ukuran kertas (`58mm` / `80mm`) agar pencetakan berulang instan.
  static Future<Uint8List> loadLogoRasterBytes({String thermalWidth = '58mm'}) async {
    final is80 = thermalWidth.trim() == '80mm';
    final cacheKey = is80 ? '80mm' : '58mm';
    final cached = _logoRasterCache[cacheKey];
    if (cached != null) return cached;

    try {
      ByteData? data;
      try {
        data = await rootBundle.load('assets/images/logo_print.png');
      } catch (_) {
        data = await rootBundle.load('assets/images/logo.png');
      }
      final srcBytes = data.buffer.asUint8List();
      final codec = await ui.instantiateImageCodec(srcBytes);
      final frame = await codec.getNextFrame();
      final srcImg = frame.image;

      final maxW = is80 ? 264.0 : 208.0;
      final maxH = is80 ? 96.0 : 76.0;
      final ratio = math.min(maxW / srcImg.width, maxH / srcImg.height).clamp(0.05, 1.0);
      final w = math.max(8, ((srcImg.width * ratio) ~/ 8) * 8);
      final h = math.max(8, (srcImg.height * ratio).round());

      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      canvas.drawImageRect(
        srcImg,
        ui.Rect.fromLTWH(0, 0, srcImg.width.toDouble(), srcImg.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final rendered = await rec.endRecording().toImage(w, h);
      final rgba = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
      srcImg.dispose();
      rendered.dispose();
      if (rgba == null) return Uint8List(0);

      final out = encodeRgbaToEscPosRaster(
        rgba: rgba.buffer.asUint8List(),
        width: w,
        height: h,
      );
      _logoRasterCache[cacheKey] = out;
      return out;
    } catch (_) {
      return Uint8List(0);
    }
  }

  static String _clean(String raw) {
    return raw
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '-')
        .replaceAll('×', 'x')
        .replaceAll(RegExp(r'[^\x20-\x7E\n\r]'), '');
  }

  static int _widthCols(String thermalWidth) =>
      thermalWidth.trim() == '80mm' ? 48 : 32;

  static void _line(BytesBuilder b, String text) {
    b.add(ascii.encode('${_clean(text)}\n'));
  }

  static void _lr(BytesBuilder b, String left, String right, int cols) {
    final l = _clean(left);
    final r = _clean(right);
    final maxLeft = cols - r.length - 1;
    final safeLeft = maxLeft <= 0
        ? ''
        : (l.length > maxLeft ? l.substring(0, maxLeft) : l);
    final spaces = (cols - safeLeft.length - r.length).clamp(1, cols);
    b.add(ascii.encode('$safeLeft${' ' * spaces}$r\n'));
  }

  static void _dash(BytesBuilder b, int cols, [String ch = '-']) {
    _line(b, ch * cols);
  }

  /// Cetak struk penjualan kasir (100% kompatibel dengan format `web/pos.html` + logo bitmap).
  static Uint8List buildSalesReceipt({
    required PosTransaction tx,
    required PosStoreSettings settings,
    required String branchName,
    required String branchAddress,
    required String branchWa,
    Uint8List? logoRasterBytes,
  }) {
    final cols = _widthCols(settings.thermalWidth);
    final b = BytesBuilder();

    b.add(_init);
    b.add(_alignCenter);
    if (logoRasterBytes != null && logoRasterBytes.isNotEmpty) {
      b.add(logoRasterBytes);
      b.add(const [0x0A]);
    }
    b.add(_boldOn);
    b.add(_doubleHeight);
    _line(b, settings.storeName.isEmpty ? 'NUTRIFRESH BUAH' : settings.storeName.toUpperCase());
    b.add(_normalSize);
    b.add(_boldOff);

    if (settings.receiptHeaderSub.trim().isNotEmpty) {
      _line(b, settings.receiptHeaderSub.trim());
    }
    if (branchName.trim().isNotEmpty) {
      _line(b, branchName.trim());
    }
    if (branchAddress.trim().isNotEmpty) {
      for (final chunk in _wrap(branchAddress.trim(), cols)) {
        _line(b, chunk);
      }
    }
    if (branchWa.trim().isNotEmpty) {
      _line(b, 'WA: ${branchWa.trim()}');
    }

    b.add(_alignLeft);
    _dash(b, cols, '=');
    _lr(b, 'Nota', tx.id, cols);
    _lr(b, 'Waktu', formatDateTimeId(tx.date), cols);
    _lr(b, 'Kasir', tx.cashier, cols);
    if (tx.salesChannel.isNotEmpty && tx.salesChannel != 'Offline / Toko') {
      _lr(b, 'Channel', tx.salesChannel, cols);
    }
    if (tx.customerName.isNotEmpty && tx.customerName != 'Pelanggan Umum') {
      _lr(b, 'Pelanggan', tx.customerName, cols);
    }
    if (tx.buyerMode != 'reguler') {
      _lr(b, 'Tipe', tx.buyerMode.toUpperCase(), cols);
    }
    _lr(b, 'Bayar', tx.paymentMethod, cols);
    _dash(b, cols);

    for (final it in tx.items) {
      if (it.isShippingItem) {
        b.add(_boldOn);
        _lr(b, it.name, formatRupiah(it.subtotal), cols);
        b.add(_boldOff);
        if (it.itemNote.trim().isNotEmpty) {
          _line(b, '  *${it.itemNote.trim()}');
        }
        continue;
      }
      b.add(_boldOn);
      _line(b, it.name);
      b.add(_boldOff);
      final qtyStr = formatQtyUnit(it.qty, it.unit);
      final subStr = formatRupiah(it.subtotal);
      final priceUnit = formatPriceUnitLabel(it.unit);
      var leftStr = '  $qtyStr x ${formatRupiah(it.price)}/$priceUnit';
      if (leftStr.length + subStr.length + 1 > cols) {
        final compactPrice = formatRupiah(it.price).replaceFirst('Rp ', '');
        leftStr = '  $qtyStr x $compactPrice/$priceUnit';
      }
      if (leftStr.length + subStr.length + 1 > cols) {
        final shortQty = qtyStr.replaceAll('Butir', 'Btr');
        final shortUnit = priceUnit == 'Butir' ? 'Btr' : priceUnit;
        final compactPrice = formatRupiah(it.price).replaceFirst('Rp ', '');
        leftStr = '  $shortQty x $compactPrice/$shortUnit';
      }
      if (leftStr.length + subStr.length + 1 > cols) {
        _line(b, leftStr);
        _lr(b, '', subStr, cols);
      } else {
        _lr(b, leftStr, subStr, cols);
      }
      if (it.itemDiscount > 0) {
        _lr(b, '  Diskon item', '-${formatRupiah(it.itemDiscount)}', cols);
      }
      if (it.itemNote.trim().isNotEmpty) {
        _line(b, '  *${it.itemNote.trim()}');
      }
    }

    _dash(b, cols);
    _lr(b, 'Subtotal', formatRupiah(tx.subtotalItems), cols);
    if (tx.memberDiscount > 0) {
      _lr(b, 'Diskon Member', '-${formatRupiah(tx.memberDiscount)}', cols);
    }
    if (tx.voucherDiscount > 0) {
      _lr(
        b,
        'Voucher ${tx.voucherCode}',
        '-${formatRupiah(tx.voucherDiscount)}',
        cols,
      );
    }
    if (tx.pointsRedeemDiscount > 0) {
      _lr(
        b,
        'Tukar ${tx.pointsRedeemed} Poin',
        '-${formatRupiah(tx.pointsRedeemDiscount)}',
        cols,
      );
    }
    if (tx.overallDiscount > 0) {
      _lr(b, 'Diskon Nota', '-${formatRupiah(tx.overallDiscount)}', cols);
    }
    if (tx.prepaidDp > 0) {
      _lr(b, 'DP Dibayar', '-${formatRupiah(tx.prepaidDp)}', cols);
    }

    _dash(b, cols, '=');
    b.add(_boldOn);
    b.add(_doubleHeight);
    _lr(b, 'TOTAL', formatRupiah(tx.remainingDue > 0 ? tx.remainingDue : tx.total), cols);
    b.add(_normalSize);
    b.add(_boldOff);
    _dash(b, cols);

    if (tx.paymentMethod == 'Tunai') {
      _lr(b, 'Tunai Diterima', formatRupiah(tx.cash), cols);
      _lr(b, 'Kembali', formatRupiah(tx.change), cols);
    } else if (tx.paymentMethod == 'Split') {
      _lr(b, 'Split QRIS', formatRupiah(tx.splitQris), cols);
      _lr(b, 'Split Tunai', formatRupiah(tx.splitCash), cols);
    } else if (tx.paymentMethod == 'Piutang') {
      _lr(b, 'Status', tx.piutangStatus == 'lunas' ? 'LUNAS' : 'BELUM LUNAS', cols);
      if (tx.piutangDueDate.isNotEmpty) {
        _lr(b, 'Jatuh Tempo', tx.piutangDueDate, cols);
      }
    } else if (tx.referenceNote.isNotEmpty) {
      _lr(b, 'Ref', tx.referenceNote, cols);
    }

    if (tx.buyerMode == 'member' && (tx.pointsEarned > 0 || tx.pointsRedeemed > 0 || tx.pointsAfter > 0)) {
      _dash(b, cols);
      b.add(_boldOn);
      _line(b, 'RINGKASAN POIN MEMBER');
      b.add(_boldOff);
      _lr(b, 'Poin Awal', '${tx.pointsBefore} pt', cols);
      if (tx.pointsRedeemed > 0) {
        _lr(b, 'Dipakai', '-${tx.pointsRedeemed} pt', cols);
      }
      if (tx.pointsEarned > 0) {
        _lr(b, 'Didapat', '+${tx.pointsEarned} pt', cols);
      }
      _lr(b, 'Saldo Poin', '${tx.pointsAfter} pt', cols);
    }

    _dash(b, cols);
    b.add(_alignCenter);
    final footer = settings.receiptFooterText.trim().isEmpty
        ? 'Terima kasih sudah berbelanja di NutriFresh!'
        : settings.receiptFooterText.trim();
    for (final chunk in _wrap(footer, cols)) {
      _line(b, chunk);
    }
    _line(b, 'IG/TikTok: @nutrifresh.id');
    _line(b, 'nutrifresh.my.id');
    b.add([0x1B, 0x64, 0x04]); // feed 4 lines
    b.add(_partialCut);
    return b.toBytes();
  }

  /// Cetak struk Laporan Tutup Shift Kasir + Rekap Khusus Durian.
  static Uint8List buildShiftClosingReceipt({
    required PosShiftLog log,
    required PosStoreSettings settings,
    required String branchName,
    Uint8List? logoRasterBytes,
  }) {
    final cols = _widthCols(settings.thermalWidth);
    final b = BytesBuilder();

    b.add(_init);
    b.add(_alignCenter);
    if (logoRasterBytes != null && logoRasterBytes.isNotEmpty) {
      b.add(logoRasterBytes);
      b.add(const [0x0A]);
    }
    b.add(_boldOn);
    b.add(_doubleHeight);
    _line(b, 'LAPORAN TUTUP SHIFT');
    b.add(_normalSize);
    _line(b, settings.storeName.isEmpty ? 'NUTRIFRESH POS' : settings.storeName.toUpperCase());
    b.add(_boldOff);
    if (branchName.isNotEmpty) _line(b, branchName);

    b.add(_alignLeft);
    _dash(b, cols, '=');
    _lr(b, 'ID Shift', log.id, cols);
    _lr(b, 'Kasir', log.cashier, cols);
    _lr(b, 'Buka', formatDateTimeId(log.openedAt), cols);
    _lr(b, 'Tutup', formatDateTimeId(log.closedAt), cols);
    _dash(b, cols);

    b.add(_boldOn);
    _line(b, 'REKONSILIASI LACI KAS');
    b.add(_boldOff);
    _lr(b, 'Modal Awal', formatRupiah(log.initialCash), cols);
    _lr(b, 'Penjualan Tunai', formatRupiah(log.cashSales), cols);
    if (log.cashInManual > 0) {
      _lr(b, 'Kas Masuk Manual', formatRupiah(log.cashInManual), cols);
    }
    _lr(b, 'Kas Keluar', '-${formatRupiah(log.cashExpenses)}', cols);
    _dash(b, cols);
    _lr(b, 'Seharusnya di Laci', formatRupiah(log.expectedCash), cols);
    b.add(_boldOn);
    _lr(b, 'Fisik Dihitung', formatRupiah(log.actualCash), cols);
    _lr(b, 'Selisih (${log.status})', formatRupiah(log.discrepancy), cols);
    b.add(_boldOff);

    if (log.qrisSales > 0 || log.transferSales > 0) {
      _dash(b, cols);
      _line(b, 'RINGKASAN NON-TUNAI');
      if (log.qrisSales > 0) _lr(b, 'QRIS', formatRupiah(log.qrisSales), cols);
      if (log.transferSales > 0) _lr(b, 'Transfer/EDC', formatRupiah(log.transferSales), cols);
    }
    if (log.depositToOffice > 0) {
      _dash(b, cols);
      b.add(_boldOn);
      _lr(b, 'Setor ke Office', formatRupiah(log.depositToOffice), cols);
      b.add(_boldOff);
    }

    if (log.durianRecap != null && log.durianRecap!.txCount > 0) {
      final dr = log.durianRecap!;
      _dash(b, cols, '=');
      b.add(_boldOn);
      _line(b, 'REKAP KHUSUS NUTRI DURIAN');
      b.add(_boldOff);
      _lr(b, 'Nota Durian', '${dr.txCount} nota (${dr.mixedTxCount} campur)', cols);
      _lr(b, 'Omset Murni', formatRupiah(dr.totalNet), cols);
      _lr(b, '  - Tunai', formatRupiah(dr.cash), cols);
      _lr(b, '  - QRIS', formatRupiah(dr.qris), cols);
      if (dr.transfer > 0) _lr(b, '  - Transfer', formatRupiah(dr.transfer), cols);
    }

    if (log.note.trim().isNotEmpty) {
      _dash(b, cols);
      _line(b, 'Catatan: ${log.note.trim()}');
    }

    _dash(b, cols);
    b.add(_alignCenter);
    _line(b, 'Kasir          Kepala Toko/Owner');
    _line(b, '');
    _line(b, '');
    _line(b, '(...........)    (...........)');
    b.add([0x1B, 0x64, 0x04]);
    b.add(_partialCut);
    return b.toBytes();
  }

  /// Tes cetak cepat dari layar Pengaturan Printer Bluetooth.
  static Uint8List buildTestPrint({
    required String printerName,
    required String thermalWidth,
    required String storeName,
    Uint8List? logoRasterBytes,
  }) {
    final cols = _widthCols(thermalWidth);
    final b = BytesBuilder();
    b.add(_init);
    b.add(_alignCenter);
    if (logoRasterBytes != null && logoRasterBytes.isNotEmpty) {
      b.add(logoRasterBytes);
      b.add(const [0x0A]);
    }
    b.add(_boldOn);
    b.add(_doubleSize);
    _line(b, 'NUTRIFRESH');
    b.add(_normalSize);
    _line(b, 'TES PRINTER POS FLUTTER');
    b.add(_boldOff);
    b.add(_alignLeft);
    _dash(b, cols, '=');
    _lr(b, 'Toko', storeName.isEmpty ? 'NutriFresh' : storeName, cols);
    _lr(b, 'Printer', printerName, cols);
    _lr(b, 'Lebar Kertas', '$thermalWidth ($cols char)', cols);
    _lr(b, 'Waktu', formatDateTimeId(DateTime.now()), cols);
    _dash(b, cols);
    b.add(_alignCenter);
    _line(b, 'Koneksi Bluetooth SPP 100% SIAP!');
    b.add([0x1B, 0x64, 0x04]);
    b.add(_partialCut);
    return b.toBytes();
  }

  /// Cetak Label Pengiriman Pesanan Online (`58mm`/`80mm`) untuk ditempel di paket buah.
  static Uint8List buildShippingLabel({
    required PosOnlineOrder order,
    required PosStoreSettings settings,
    required String branchName,
  }) {
    final cols = _widthCols(settings.thermalWidth);
    final b = BytesBuilder();
    b.add(_init);
    b.add(_alignCenter);
    b.add(_boldOn);
    b.add(_doubleHeight);
    _line(b, 'LABEL KIRIM NUTRIFRESH');
    b.add(_normalSize);
    _line(b, '#${order.orderCode}');
    b.add(_boldOff);
    if (branchName.isNotEmpty) _line(b, branchName);

    b.add(_alignLeft);
    _dash(b, cols, '=');
    b.add(_boldOn);
    _line(b, 'PENERIMA: ${order.customerName}');
    b.add(_boldOff);
    if (order.customerPhone.isNotEmpty) _line(b, 'WA: ${order.customerPhone}');
    _lr(b, 'Layanan', order.deliveryMode, cols);
    if (order.courierName.isNotEmpty) {
      _lr(b, 'Kurir', order.courierName, cols);
    }
    if (order.address.trim().isNotEmpty) {
      _line(b, 'Alamat:');
      for (final chunk in _wrap(order.address.trim(), cols)) {
        _line(b, '  $chunk');
      }
    }
    _dash(b, cols);
    b.add(_boldOn);
    _line(b, 'ISI PAKET (${order.effectiveItems.length} item):');
    b.add(_boldOff);
    for (final it in order.effectiveItems) {
      _line(b, '- ${formatQtyUnit(it.qty, it.unit)} ${it.name}');
      if (it.itemNote.isNotEmpty) _line(b, '  *${it.itemNote}');
    }
    _dash(b, cols, '=');
    b.add(_alignCenter);
    b.add(_boldOn);
    b.add(_doubleHeight);
    if (order.isCodUnpaid) {
      _line(b, 'TAGIH COD: ${formatRupiah(order.grandTotal)}');
    } else {
      _line(b, 'LUNAS / NON-TUNAI');
    }
    b.add(_normalSize);
    b.add(_boldOff);
    if (order.cashierNote.isNotEmpty) {
      for (final chunk in _wrap('Catatan: ${order.cashierNote}', cols)) {
        _line(b, chunk);
      }
    }
    b.add([0x1B, 0x64, 0x04]);
    b.add(_partialCut);
    return b.toBytes();
  }

  /// Cetak Stiker PO Parsel (kartu ucapan + jadwal kirim + alamat penerima).
  static Uint8List buildPoSticker({
    required PosParcelOrder po,
    required PosStoreSettings settings,
    required String branchName,
  }) {
    final cols = _widthCols(settings.thermalWidth);
    final b = BytesBuilder();
    b.add(_init);
    b.add(_alignCenter);
    b.add(_boldOn);
    b.add(_doubleHeight);
    _line(b, 'PARSEL BUAH NUTRIFRESH');
    b.add(_normalSize);
    _line(b, '#${po.orderCode}');
    b.add(_boldOff);
    if (branchName.isNotEmpty) _line(b, branchName);

    b.add(_alignLeft);
    _dash(b, cols, '=');
    _lr(b, 'Jadwal', '${po.deliveryDate} ${po.deliveryTime}', cols);
    _lr(b, 'Pemesan', po.customerName, cols);
    if (po.institution.isNotEmpty) _lr(b, 'Instansi', po.institution, cols);
    if (po.customerPhone.isNotEmpty) _lr(b, 'WA', po.customerPhone, cols);
    _lr(
      b,
      'Bayar',
      po.remainingDue > 0
          ? '${po.paymentStatus} (Sisa ${formatShortRupiah(po.remainingDue)})'
          : 'LUNAS',
      cols,
    );
    _dash(b, cols);
    for (final it in po.items) {
      b.add(_boldOn);
      _line(b, '${it.qty}x ${it.title} (${it.deliveryMode})');
      b.add(_boldOff);
      if (it.cardMessage.isNotEmpty) {
        _line(b, 'Ucapan:');
        for (final c in _wrap(it.cardMessage, cols)) {
          _line(b, '  "$c"');
        }
      }
      for (final d in it.destinations) {
        if (d.recipientName.isNotEmpty) _line(b, 'Kepada: ${d.recipientName} (${d.qty}x)');
        if (d.address.isNotEmpty) {
          for (final c in _wrap(d.address, cols)) {
            _line(b, '  $c');
          }
        }
      }
    }
    _dash(b, cols);
    b.add(_alignCenter);
    _line(b, 'Terima kasih - NutriFresh');
    b.add([0x1B, 0x64, 0x04]);
    b.add(_partialCut);
    return b.toBytes();
  }

  /// Cetak Stiker Harga Rak & Barcode Code-128 via protokol ESC/POS Thermal (58mm/80mm).
  static Uint8List buildProductBarcodeEscPos({
    required PosProduct product,
    required String storeName,
    String thermalWidth = '58mm',
    int copies = 1,
  }) {
    final cols = _widthCols(thermalWidth);
    final codeRaw = product.barcode.trim().isNotEmpty
        ? product.barcode.trim()
        : (product.pluCode.trim().isNotEmpty ? product.pluCode.trim() : product.id);
    final safeCode = codeRaw.replaceAll(RegExp(r'[^A-Za-z0-9\-]'), '');
    final b = BytesBuilder();
    final n = copies.clamp(1, 50);

    for (var i = 0; i < n; i++) {
      b.add(_init);
      b.add(_alignCenter);
      _line(b, storeName.toUpperCase());
      b.add(_boldOn);
      for (final line in _wrap(product.name, cols)) {
        _line(b, line);
      }
      b.add(_doubleHeight);
      _line(b, '${formatRupiah(product.price)} / ${product.displayUnitLabel}');
      b.add(_normalSize);
      b.add(_boldOff);

      // Native ESC/POS Code-128 Barcode (GS k 73 len {B + data)
      if (safeCode.isNotEmpty) {
        final codeBytes = ascii.encode(safeCode);
        b.add([0x1D, 0x68, 56]); // Barcode height = 56 dots
        b.add([0x1D, 0x77, 2]); // Module width = 2
        b.add([0x1D, 0x48, 2]); // HRI text below barcode
        b.add([0x1D, 0x6B, 73, codeBytes.length + 2, 0x7B, 0x42]);
        b.add(codeBytes);
        b.add([0x0A]);
      }
      if (product.pluCode.isNotEmpty) {
        _line(b, 'PLU: ${product.pluCode}');
      }
      _dash(b, cols);
      b.add([0x1B, 0x64, 0x03]);
      b.add(_partialCut);
    }
    return b.toBytes();
  }

  /// Cetak Stiker Harga Rak & Barcode Code-128 via protokol TSPL Label Gap (`SIZE/GAP/BARCODE/PRINT`).
  static Uint8List buildProductBarcodeTspl({
    required PosProduct product,
    required String storeName,
    String sizePreset = '40x30',
    int copies = 1,
  }) {
    final parts = sizePreset.split('x');
    final mmW = int.tryParse(parts.isNotEmpty ? parts[0] : '40') ?? 40;
    final mmH = int.tryParse(parts.length > 1 ? parts[1] : '30') ?? 30;
    final codeRaw = product.barcode.trim().isNotEmpty
        ? product.barcode.trim()
        : (product.pluCode.trim().isNotEmpty ? product.pluCode.trim() : product.id);
    final safeCode = codeRaw.replaceAll(RegExp(r'[^A-Za-z0-9\-]'), '');
    final title = _clean(product.name).replaceAll('"', '');
    final store = _clean(storeName).replaceAll('"', '');
    final priceTxt = '${formatRupiah(product.price)}/${product.displayUnitLabel}';
    final n = copies.clamp(1, 50);

    final sb = StringBuffer()
      ..write('SIZE $mmW mm,$mmH mm\r\n')
      ..write('GAP 2 mm,0 mm\r\n')
      ..write('DIRECTION 1\r\n')
      ..write('CLS\r\n')
      ..write('TEXT 16,10,"2",0,1,1,"$store"\r\n')
      ..write('TEXT 16,36,"3",0,1,1,"${title.length > 22 ? title.substring(0, 22) : title}"\r\n')
      ..write('TEXT 16,72,"3",0,1,1,"$priceTxt"\r\n');
    if (safeCode.isNotEmpty) {
      sb.write('BARCODE 16,110,"128",54,1,0,2,2,"$safeCode"\r\n');
    }
    sb.write('PRINT 1,$n\r\n');
    return Uint8List.fromList(latin1.encode(sb.toString()));
  }

  static List<String> _wrap(String text, int maxCols) {
    final clean = _clean(text);
    final words = clean.split(RegExp(r'\s+'));
    final lines = <String>[];
    var current = '';
    for (final w in words) {
      if (w.isEmpty) continue;
      if (current.isEmpty) {
        current = w;
      } else if (current.length + 1 + w.length <= maxCols) {
        current = '$current $w';
      } else {
        lines.add(current);
        current = w;
      }
    }
    if (current.isNotEmpty) lines.add(current);
    return lines;
  }
}
