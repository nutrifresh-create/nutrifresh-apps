import 'dart:js_interop';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';
import 'package:web/web.dart' as web;

/// Bagikan PNG via Web Share API (Safari iOS / Chrome Android) atau fallback unduh langsung.
Future<void> nfSharePngBytes(
  Uint8List bytes, {
  required String fileName,
  required String text,
}) async {
  await nfShareDocumentBytes(
    bytes,
    fileName: fileName,
    mimeType: 'image/png',
    text: text,
  );
}

/// Bagikan atau unduh file dokumen (.xls / .csv / .png) di platform Web.
Future<void> nfShareDocumentBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  required String text,
}) async {
  try {
    await Share.shareXFiles(
      [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
      text: text,
    );
    return;
  } catch (_) {
    // Fallback unduh langsung di browser (desktop / Safari lama)
  }
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}
