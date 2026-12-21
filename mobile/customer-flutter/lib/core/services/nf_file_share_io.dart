import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Simpan byte PNG ke folder temp perangkat lalu bagikan lewat sheet native Android/iOS.
Future<void> nfSharePngBytes(
  Uint8List bytes, {
  required String fileName,
  required String text,
}) async {
  final tmp = File('${Directory.systemTemp.path}/$fileName');
  await tmp.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(tmp.path)], text: text);
}
