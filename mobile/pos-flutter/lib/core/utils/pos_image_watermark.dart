import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// Tempelkan watermark pil logo NutriFresh di pojok kiri atas foto produk
/// (selaras dengan Web POS `web/pos.html`) memakai `dart:ui` native super cepat.
class PosImageWatermark {
  PosImageWatermark._();

  static ui.Image? _cachedLogo;

  static Future<ui.Image?> _loadLogo() async {
    if (_cachedLogo != null) return _cachedLogo;
    try {
      final data = await rootBundle.load('assets/images/logo.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      _cachedLogo = frame.image;
      return _cachedLogo;
    } catch (_) {
      return null;
    }
  }

  /// Proses byte foto produk dan kembalikan PNG bytes ber-watermark logo NutriFresh.
  /// Jika gagal decode, kembalikan byte asli tanpa memblokir simpan produk.
  static Future<Uint8List> applyNutriFreshLogo(Uint8List sourceBytes) async {
    try {
      final srcCodec = await ui.instantiateImageCodec(sourceBytes);
      final srcFrame = await srcCodec.getNextFrame();
      final src = srcFrame.image;
      final logo = await _loadLogo();
      if (logo == null) return sourceBytes;

      final w = src.width.toDouble();
      final h = src.height.toDouble();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, w, h));

      // 1. Gambar foto buah asli penuh
      canvas.drawImage(src, ui.Offset.zero, ui.Paint());

      // 2. Hitung ukuran pil logo proporsional di pojok kiri atas
      final minDim = math.min(w, h);
      final margin = math.max(12.0, minDim * 0.032);
      final targetLogoH = (minDim * 0.11).clamp(32.0, 96.0);
      final aspect = logo.height > 0 ? (logo.width / logo.height) : 1.0;
      final targetLogoW = targetLogoH * aspect;
      final padX = math.max(8.0, targetLogoH * 0.24);
      final padY = math.max(5.0, targetLogoH * 0.14);
      final pillW = targetLogoW + padX * 2;
      final pillH = targetLogoH + padY * 2;
      final radius = math.min(20.0, pillH * 0.36);

      final pillRect = ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(margin, margin, pillW, pillH),
        ui.Radius.circular(radius),
      );

      // Bayangan lembut di bawah pil logo
      canvas.drawRRect(
        pillRect.shift(const ui.Offset(0, 2)),
        ui.Paint()
          ..color = const ui.Color(0x38000000)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6),
      );

      // Pil putih bersih semi-transparan
      canvas.drawRRect(
        pillRect,
        ui.Paint()..color = const ui.Color(0xEBFFFFFF),
      );

      // Border halus emerald
      canvas.drawRRect(
        pillRect,
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const ui.Color(0x280F766E),
      );

      // Logo NutriFresh di dalam pil
      canvas.drawImageRect(
        logo,
        ui.Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
        ui.Rect.fromLTWH(
          margin + padX,
          margin + padY,
          targetLogoW,
          targetLogoH,
        ),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );

      final picture = recorder.endRecording();
      final outImage = await picture.toImage(src.width, src.height);
      final byteData = await outImage.toByteData(format: ui.ImageByteFormat.png);
      src.dispose();
      outImage.dispose();
      if (byteData == null) return sourceBytes;
      return byteData.buffer.asUint8List();
    } catch (_) {
      return sourceBytes;
    }
  }
}
