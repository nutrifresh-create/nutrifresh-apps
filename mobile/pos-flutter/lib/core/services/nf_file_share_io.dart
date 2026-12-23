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

/// Buka berkas yang baru diunduh menggunakan aplikasi pembuka bawaan Android (Excel/Sheets/PDF/Galeri).
Future<bool> nfOpenDownloadedFile(NfDownloadedFile file) async {
  if (!Platform.isAndroid || file.nativeUri.isEmpty) return false;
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
  final tmp = File('${Directory.systemTemp.path}/$safeName');
  await tmp.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(tmp.path, name: safeName, mimeType: mimeType)],
    text: text,
  );
}
