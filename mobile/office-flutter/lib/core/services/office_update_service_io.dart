import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/office_config.dart';

class OfficeUpdateInfo {
  const OfficeUpdateInfo({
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
      : (remoteVersionName.startsWith('v') ? remoteVersionName : 'v$remoteVersionName');
}

class OfficeUpdateService {
  OfficeUpdateService._();
  static final OfficeUpdateService instance = OfficeUpdateService._();

  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.office/updater');
  static const String _prefDismissVer = 'nf_office_upd_dismiss_ver';
  static const String _prefDismissAt = 'nf_office_upd_dismiss_at';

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
      return (OfficeConfig.appVersion, OfficeConfig.buildNumber);
    }
    try {
      final raw = await _ch.invokeMapMethod<String, dynamic>('getAppVersionInfo');
      final name = '${raw?['versionName'] ?? ''}'.trim();
      final code = (raw?['versionCode'] is num) ? (raw!['versionCode'] as num).toInt() : 0;
      return (
        name.isNotEmpty ? name : OfficeConfig.appVersion,
        code > 0 ? code : OfficeConfig.buildNumber,
      );
    } catch (_) {
      return (OfficeConfig.appVersion, OfficeConfig.buildNumber);
    }
  }

  Future<OfficeUpdateInfo?> checkForUpdate({bool respectSnooze = true}) async {
    try {
      final (localName, localCode) = await _readLocalVersion();
      final uri = Uri.parse(
        '${OfficeConfig.updateManifestUrl}?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final rel = jsonDecode(utf8.decode(res.bodyBytes));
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

      final info = OfficeUpdateInfo(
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
          return null;
        }
      }
      return info;
    } catch (_) {
      return null;
    }
  }

  Future<void> markDismissed(int versionCode) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_prefDismissVer, versionCode);
      await sp.setInt(_prefDismissAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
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
      throw UnsupportedError('Hanya didukung di Android.');
    }
    final dirPath = await _ch.invokeMethod<String>('getUpdateCacheDir');
    if (dirPath == null || dirPath.isEmpty) {
      throw Exception('Folder penyimpanan update tidak tersedia.');
    }
    final safeVer = versionName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('$dirPath/NutriFresh_Office_$safeVer.apk');
    final tmp = File('${file.path}.part');
    if (tmp.existsSync()) tmp.deleteSync();

    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(apkUrl));
      req.headers['Accept'] = 'application/vnd.android.package-archive, */*';
      final res = await client.send(req).timeout(const Duration(seconds: 35));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Server mengembalikan HTTP ${res.statusCode}.');
      }
      final total = res.contentLength ?? -1;
      var received = 0;
      sink = tmp.openWrite();
      await for (final chunk in res.stream) {
        if (isCancelled != null && isCancelled()) {
          await sink.close();
          if (tmp.existsSync()) tmp.deleteSync();
          throw Exception('Unduhan dibatalkan.');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received < 100000) {
        throw Exception('File APK terlalu kecil atau rusak.');
      }
      if (file.existsSync()) file.deleteSync();
      await tmp.rename(file.path);
      return file.path;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close();
    }
  }

  Future<void> installApk(String filePath) async {
    if (!supportsNativeApkInstall) return;
    await _ch.invokeMethod<void>('installApk', {'path': filePath});
  }
}
