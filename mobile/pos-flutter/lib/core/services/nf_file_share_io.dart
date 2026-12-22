import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Simpan byte PNG ke folder temp perangkat lalu bagikan lewat sheet native Android/iOS.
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

/// Simpan dokumen ekspor (.xls / .csv / .png) ke temp lalu bagikan lewat sheet native Android/iOS.
Future<void> nfShareDocumentBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  required String text,
}) async {
  final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final tmp = File('${Directory.systemTemp.path}/$safeName');
  await tmp.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(tmp.path, name: safeName, mimeType: mimeType)],
    text: text,
  );
}
