import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'nf_file_share_types.dart';

const MethodChannel _filesChannel = MethodChannel('id.my.nutrifresh.pos/files');

/// Unduh berkas langsung ke folder publik `Download/NutriFresh` di Android (MediaStore API 29+ tanpa izin runtime).
/// Pada platform non-Android (misal iOS/desktop), fallback menyimpan ke folder sementara & tetap siap dibagikan/dibuka.
Future<NfDownloadedFile> nfDownloadDocumentBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  String subFolder = 'NutriFresh',
}) async {
  final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._\- ()]'), '_');
  if (Platform.isAndroid) {
    try {
      final res = await _filesChannel.invokeMapMethod<String, dynamic>(
        'saveToDownloads',
        <String, dynamic>{
          'bytes': bytes,
          'fileName': safeName,
          'mimeType': mimeType,
          'subFolder': subFolder,
        },
      );
      if (res != null && res['savedDirectly'] == true) {
        return NfDownloadedFile(
          fileName: (res['fileName'] ?? safeName).toString(),
          displayPath: (res['displayPath'] ?? 'Download/$subFolder/$safeName').toString(),
          mimeType: mimeType,
          sizeBytes: bytes.length,
          nativeUri: (res['uri'] ?? '').toString(),
          savedDirectly: true,
        );
      }
    } catch (_) {
      // Lanjut fallback simpan sementara di bawah jika MethodChannel belum tersedia (misal unit test).
    }
  }

  // Desktop Windows / macOS / Linux: simpan langsung ke ~/Downloads/NutriFresh
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    try {
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        final sep = Platform.pathSeparator;
        final dir = Directory('$home${sep}Downloads$sep$subFolder');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final outFile = File('${dir.path}$sep$safeName');
        await outFile.writeAsBytes(bytes, flush: true);
        return NfDownloadedFile(
          fileName: safeName,
          displayPath: outFile.path,
          mimeType: mimeType,
          sizeBytes: bytes.length,
          nativeUri: outFile.path,
          savedDirectly: true,
        );
      }
    } catch (_) {}
  }

  final tmp = File('${Directory.systemTemp.path}/$safeName');
  await tmp.writeAsBytes(bytes, flush: true);
  return NfDownloadedFile(
    fileName: safeName,
    displayPath: tmp.path,
    mimeType: mimeType,
    sizeBytes: bytes.length,
    nativeUri: '',
    savedDirectly: false,
  );
}

/// Buka berkas yang baru diunduh menggunakan aplikasi pembuka bawaan Android / Windows / macOS.
Future<bool> nfOpenDownloadedFile(NfDownloadedFile file) async {
  if (Platform.isAndroid && file.nativeUri.isNotEmpty) {
    try {
      final ok = await _filesChannel.invokeMethod<bool>(
        'openDownloadedUri',
        <String, dynamic>{
          'uri': file.nativeUri,
          'mimeType': file.mimeType,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }
  final target = file.displayPath.isNotEmpty ? file.displayPath : file.nativeUri;
  if (target.isEmpty) return false;
  try {
    if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', target], runInShell: true);
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [target]);
      return true;
    }
    if (Platform.isLinux) {
      await Process.start('xdg-open', [target]);
      return true;
    }
  } catch (_) {}
  return false;
}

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

/// Simpan dokumen ekspor (.xlsx / .pdf / .png / .json) ke temp lalu bagikan lewat sheet native Android/iOS.
Future<void> nfShareDocumentBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  required String text,
}) async {
  final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  // Desktop Windows / macOS / Linux: simpan langsung ke ~/Downloads/NutriFresh
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    try {
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        final sep = Platform.pathSeparator;
        final dir = Directory('$home${sep}Downloads$sep$subFolder');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final outFile = File('${dir.path}$sep$safeName');
        await outFile.writeAsBytes(bytes, flush: true);
        return NfDownloadedFile(
          fileName: safeName,
          displayPath: outFile.path,
          mimeType: mimeType,
          sizeBytes: bytes.length,
          nativeUri: outFile.path,
          savedDirectly: true,
        );
      }
    } catch (_) {}
  }

  final tmp = File('${Directory.systemTemp.path}/$safeName');
  await tmp.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(tmp.path, name: safeName, mimeType: mimeType)],
    text: text,
  );
}
