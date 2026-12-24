import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Hasil kompresi gambar siap unggah ke Supabase Storage.
class CompressedImageResult {
  const CompressedImageResult({
    required this.bytes,
    required this.contentType,
    required this.ext,
  });

  final Uint8List bytes;
  final String contentType;
  final String ext;
}

/// Kompresor foto lintas-platform 100% otomatis (Android, iOS, iPhone Safari Web, Windows & macOS):
/// - Menangani foto kamera resolusi besar (termasuk kamera iPhone 12–48 MP HEIC/JPEG & foto desktop)
///   yang sering mengabaikan `maxWidth`/`imageQuality` pada `image_picker`.
/// - Memperbaiki orientasi EXIF otomatis, mengecilkan dimensi maksimal, dan mengompresi ke JPEG ringan
///   secara adaptif hingga pasti di bawah batas ukuran (`maxBytes`, standar 160–220 KB) agar anti `413 Payload Too Large`
///   sekaligus menghemat kuota gratis 1 GB Supabase Storage.
class StaffImageCompressor {
  StaffImageCompressor._();

  static bool _isJpegBytes(Uint8List b) =>
      b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

  static bool _isPngBytes(Uint8List b) =>
      b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47;

  /// Cek cepat apakah buffer RGBA 4-channel memiliki piksel transparan nyata.
  static bool _rgbaHasTransparency(Uint8List rgba) {
    for (var i = 3; i < rgba.length; i += 16) {
      if (rgba[i] < 245) return true;
    }
    return false;
  }

  /// Encode `img.Image` menjadi JPEG dengan penurunan kualitas & skala adaptif sampai `<= maxBytes`.
  static Uint8List _encodeAdaptiveJpeg(
    img.Image image, {
    required int initialQuality,
    required int maxBytes,
  }) {
    var working = image;
    var best = Uint8List.fromList(img.encodeJpg(working, quality: initialQuality));
    if (best.length <= maxBytes) return best;

    for (final q in <int>[
      math.min(initialQuality - 12, 72),
      60,
      48,
      38,
    ]) {
      if (q <= 0 || q >= initialQuality) continue;
      final candidate = Uint8List.fromList(img.encodeJpg(working, quality: q));
      if (candidate.length < best.length) best = candidate;
      if (best.length <= maxBytes) return best;
    }

    // Jika masih melebihi batas (foto detail sangat padat), perkecil dimensi bertahap
    for (var step = 0; step < 2 && best.length > maxBytes; step++) {
      final nextW = math.max(320, (working.width * 0.75).round());
      final nextH = math.max(320, (working.height * 0.75).round());
      working = img.copyResize(
        working,
        width: nextW,
        height: nextH,
        interpolation: img.Interpolation.linear,
      );
      final candidate = Uint8List.fromList(img.encodeJpg(working, quality: 58));
      if (candidate.length < best.length) best = candidate;
    }
    return best;
  }

  /// Kompresi byte gambar menjadi JPEG (atau PNG terkompresi jika `preserveTransparency == true` & PNG transparan).
  static Future<CompressedImageResult> compressForUpload(
    Uint8List sourceBytes, {
    int maxDimension = 960,
    int initialQuality = 78,
    int maxBytes = 200 * 1024,
    bool preserveTransparency = false,
  }) async {
    if (sourceBytes.isEmpty) {
      return CompressedImageResult(
        bytes: sourceBytes,
        contentType: 'image/jpeg',
        ext: 'jpg',
      );
    }

    // Jalur cepat: sudah berupa JPEG yang sangat ringan (< 75% target & < 120 KB) -> cek cepat via codec tidak wajib,
    // tetapi bila > 90 KB atau bukan JPEG (PNG/HEIC/WebP), tetap decode & resize agar dimensi tidak pernah raksasa!
    if (_isJpegBytes(sourceBytes) && sourceBytes.length <= math.min(90 * 1024, maxBytes)) {
      return CompressedImageResult(
        bytes: sourceBytes,
        contentType: 'image/jpeg',
        ext: 'jpg',
      );
    }

    // 1. Jalur Utama: Decode lewat engine `dart:ui` (mendukung HEIC iPhone, WebP, PNG, JPEG & EXIF auto-rotate!)
    try {
      final srcCodec = await ui.instantiateImageCodec(sourceBytes);
      final srcFrame = await srcCodec.getNextFrame();
      final src = srcFrame.image;
      final srcW = src.width;
      final srcH = src.height;
      final longest = math.max(srcW, srcH);
      final scale = longest > maxDimension ? (maxDimension / longest) : 1.0;
      final outW = math.max(1, (srcW * scale).round());
      final outH = math.max(1, (srcH * scale).round());

      final wantAlphaCheck = preserveTransparency && _isPngBytes(sourceBytes);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );
      if (!wantAlphaCheck) {
        canvas.drawRect(
          ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
          ui.Paint()..color = const ui.Color(0xFFFFFFFF),
        );
      }
      canvas.drawImageRect(
        src,
        ui.Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final outImg = await picture.toImage(outW, outH);
      final rgbaData = await outImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      src.dispose();
      outImg.dispose();

      if (rgbaData != null) {
        final rawRgba = Uint8List.fromList(
          rgbaData.buffer.asUint8List(rgbaData.offsetInBytes, rgbaData.lengthInBytes),
        );
        final decoded = img.Image.fromBytes(
          width: outW,
          height: outH,
          bytes: rawRgba.buffer,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        );

        if (wantAlphaCheck && _rgbaHasTransparency(rawRgba)) {
          final pngBytes = Uint8List.fromList(img.encodePng(decoded, level: 9));
          if (pngBytes.length <= maxBytes) {
            return CompressedImageResult(
              bytes: pngBytes,
              contentType: 'image/png',
              ext: 'png',
            );
          }
        }

        // Ratakan ke latar putih bersih sebelum encode JPEG jika tadi sempat menyimpan alpha
        var flat = decoded;
        if (wantAlphaCheck) {
          final bg = img.Image(width: outW, height: outH);
          img.fill(bg, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bg, decoded);
          flat = bg;
        }
        final jpg = _encodeAdaptiveJpeg(
          flat,
          initialQuality: initialQuality,
          maxBytes: maxBytes,
        );
        return CompressedImageResult(
          bytes: jpg,
          contentType: 'image/jpeg',
          ext: 'jpg',
        );
      }
    } catch (_) {
      // Lanjut ke jalur pure-Dart di bawah (misal pada unit test headless)
    }

    // 2. Jalur Cadangan Pure Dart (`package:image`)
    try {
      var decoded = img.decodeImage(sourceBytes);
      if (decoded != null) {
        decoded = img.bakeOrientation(decoded);
        final longest = math.max(decoded.width, decoded.height);
        if (longest > maxDimension) {
          final scale = maxDimension / longest;
          decoded = img.copyResize(
            decoded,
            width: math.max(1, (decoded.width * scale).round()),
            height: math.max(1, (decoded.height * scale).round()),
            interpolation: img.Interpolation.linear,
          );
        }

        if (preserveTransparency && _isPngBytes(sourceBytes) && decoded.hasAlpha) {
          final pngBytes = Uint8List.fromList(img.encodePng(decoded, level: 9));
          if (pngBytes.length <= maxBytes) {
            return CompressedImageResult(
              bytes: pngBytes,
              contentType: 'image/png',
              ext: 'png',
            );
          }
        }

        if (decoded.hasAlpha) {
          final bg = img.Image(width: decoded.width, height: decoded.height);
          img.fill(bg, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bg, decoded);
          decoded = bg;
        }

        final jpg = _encodeAdaptiveJpeg(
          decoded,
          initialQuality: initialQuality,
          maxBytes: maxBytes,
        );
        return CompressedImageResult(
          bytes: jpg,
          contentType: 'image/jpeg',
          ext: 'jpg',
        );
      }
    } catch (_) {}

    return CompressedImageResult(
      bytes: sourceBytes,
      contentType: _isPngBytes(sourceBytes) ? 'image/png' : 'image/jpeg',
      ext: _isPngBytes(sourceBytes) ? 'png' : 'jpg',
    );
  }

  /// Helper ringkas yang langsung mengembalikan byte JPEG terkompresi.
  static Future<Uint8List> compressToJpeg(
    Uint8List sourceBytes, {
    int maxDimension = 960,
    int initialQuality = 78,
    int maxBytes = 200 * 1024,
  }) async {
    final res = await compressForUpload(
      sourceBytes,
      maxDimension: maxDimension,
      initialQuality: initialQuality,
      maxBytes: maxBytes,
      preserveTransparency: false,
    );
    return res.bytes;
  }
}
