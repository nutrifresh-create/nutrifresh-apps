import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/pos_config.dart';

class PosUpdateInfo {
  const PosUpdateInfo({
    required this.localVersionName,
    required this.localVersionCode,
    required this.remoteVersionName,
    required this.remoteVersionCode,
    required this.apkUrl,
    required this.notes,
    required this.force,
    required this.hasUpdate,
  });

  final String localVersionName;
  final int localVersionCode;
  final String remoteVersionName;
  final int remoteVersionCode;
  final String apkUrl;
  final String notes;
  final bool force;
  final bool hasUpdate;

  String get displayLocalVersion =>
      localVersionName.startsWith('v') ? localVersionName : 'v$localVersionName';

  String get displayRemoteVersion => remoteVersionName.isEmpty
      ? displayLocalVersion
      : (remoteVersionName.startsWith('v')
          ? remoteVersionName
          : 'v$remoteVersionName');
}

class PosUpdateService {
  PosUpdateService._();
  static final PosUpdateService instance = PosUpdateService._();

  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.pos/updater');
  static const String _prefDismissVer = 'nf_pos_upd_dismiss_ver';
  static const String _prefDismissAt = 'nf_pos_upd_dismiss_at';

  static bool get supportsNativeApkInstall => !kIsWeb && Platform.isAndroid;

  static int compareSemver(String a, String b) {
    final pa = a.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    final pb = b.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    for (var i = 0; i < 3; i++) {
      final na = i < pa.length ? int.tryParse(pa[i].replaceAll(RegExp(r'\D'), '')) ?? 0 : 0;
      final nb = i < pb.length ? int.tryParse(pb[i].replaceAll(RegExp(r'\D'), '')) ?? 0 : 0;
      if (na != nb) return na.compareTo(nb);
    }
    return 0;
  }

  Future<(String, int)> _readLocalVersion() async {
    if (!supportsNativeApkInstall) {
      return (PosConfig.appVersion, PosConfig.buildNumber);
    }
    try {
      final raw = await _ch.invokeMapMethod<String, dynamic>('getAppVersionInfo');
      final name = '${raw?['versionName'] ?? ''}'.trim();
      final code = (raw?['versionCode'] is num) ? (raw!['versionCode'] as num).toInt() : 0;
      return (
        name.isNotEmpty ? name : PosConfig.appVersion,
        code > 0 ? code : PosConfig.buildNumber,
      );
    } catch (_) {
      return (PosConfig.appVersion, PosConfig.buildNumber);
    }
  }

  Future<PosUpdateInfo?> checkForUpdate({bool respectSnooze = true}) async {
    try {
      final (localName, localCode) = await _readLocalVersion();
      final uri = Uri.parse(
        '${PosConfig.updateManifestUrl}?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final rel = jsonDecode(res.body);
      if (rel is! Map<String, dynamic>) return null;

      final remoteCode = rel['versionCode'] is num
          ? (rel['versionCode'] as num).round()
          : int.tryParse('${rel['versionCode'] ?? 0}') ?? 0;
      final remoteName = '${rel['versionName'] ?? ''}'.trim();
      final apkUrl = '${rel['apkUrl'] ?? ''}'.trim();
      final notes = '${rel['notes'] ?? ''}'.trim();
      final force = rel['force'] == true;

      final newerByCode = remoteCode > 0 && remoteCode > localCode;
      final newerBySemver = remoteName.isNotEmpty &&
          (remoteCode <= 0 || remoteCode >= localCode) &&
          compareSemver(remoteName, localName) > 0;
      final hasUpdate = (newerByCode || newerBySemver) && apkUrl.isNotEmpty;

      final info = PosUpdateInfo(
        localVersionName: localName,
        localVersionCode: localCode,
        remoteVersionName: remoteName.isNotEmpty ? remoteName : localName,
        remoteVersionCode: remoteCode > 0 ? remoteCode : localCode,
        apkUrl: apkUrl,
        notes: notes,
        force: force,
        hasUpdate: hasUpdate,
      );

      if (respectSnooze && info.hasUpdate && !info.force) {
        final sp = await SharedPreferences.getInstance();
        final disVer = sp.getInt(_prefDismissVer) ?? 0;
        final disAt = sp.getInt(_prefDismissAt) ?? 0;
        final within = DateTime.now().millisecondsSinceEpoch - disAt <
            const Duration(hours: 12).inMilliseconds;
        if (disVer == info.remoteVersionCode && within) {
          return PosUpdateInfo(
            localVersionName: info.localVersionName,
            localVersionCode: info.localVersionCode,
            remoteVersionName: info.remoteVersionName,
            remoteVersionCode: info.remoteVersionCode,
            apkUrl: info.apkUrl,
            notes: info.notes,
            force: info.force,
            hasUpdate: false,
          );
        }
      }
      return info;
    } catch (_) {
      return null;
    }
  }

  Future<void> markDismissed(int versionCode) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_prefDismissVer, versionCode);
    await sp.setInt(_prefDismissAt, DateTime.now().millisecondsSinceEpoch);
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!supportsNativeApkInstall) return false;
    try {
      return await _ch.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openUnknownSourcesSettings() async {
    if (!supportsNativeApkInstall) return;
    try {
      await _ch.invokeMethod<void>('openUnknownSourcesSettings');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!supportsNativeApkInstall) return true;
    try {
      return await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!supportsNativeApkInstall) return;
    try {
      await _ch.invokeMethod<void>('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int received, int total) onProgress,
    bool Function()? isCancelled,
  }) async {
    if (!supportsNativeApkInstall) {
      throw Exception('Pembaruan APK langsung hanya didukung di Android.');
    }
    final dirPath = await _ch.invokeMethod<String>('getUpdateCacheDir');
    if (dirPath == null || dirPath.isEmpty) {
      throw Exception('Folder cache unduhan tidak tersedia.');
    }
    final safeVer = versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final file = File('$dirPath/NutriFresh_POS_$safeVer.apk');
    if (await file.exists()) await file.delete();

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(apkUrl));
      req.headers.set('User-Agent', 'NutriFresh-POS-Flutter/${PosConfig.appVersion}');
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('Gagal mengunduh APK (HTTP ${resp.statusCode}).');
      }
      final total = resp.contentLength;
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in resp) {
          if (isCancelled?.call() == true) {
            await sink.close();
            if (await file.exists()) await file.delete();
            throw Exception('Unduhan dibatalkan.');
          }
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (await file.length() < 500 * 1024) {
        throw Exception('File APK terunduh tidak lengkap.');
      }
      return file.path;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> installApk(String filePath) async {
    if (!supportsNativeApkInstall) return;
    await _ch.invokeMethod<void>('installApk', {'path': filePath});
  }
}
