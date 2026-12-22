import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/staff_config.dart';

class StaffUpdateInfo {
  const StaffUpdateInfo({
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

/// Pembaruan APK Staff langsung di dalam aplikasi (tanpa uninstall, via FileProvider).
class StaffUpdateService {
  StaffUpdateService._();
  static final StaffUpdateService instance = StaffUpdateService._();

  static const MethodChannel _channel =
      MethodChannel('id.my.nutrifresh.staff/updater');
  static const String _prefDismissedVer = 'nf_staff_upd_dismissed_ver';
  static const String _prefDismissedAt = 'nf_staff_upd_dismissed_at';

  static bool get supportsNativeApkInstall => !kIsWeb && Platform.isAndroid;

  Future<({String versionName, int versionCode})> getInstalledVersionInfo() async {
    if (!supportsNativeApkInstall) {
      return (
        versionName: StaffConfig.appVersion,
        versionCode: StaffConfig.buildNumber,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersionInfo',
      );
      if (raw != null) {
        final vName = '${raw['versionName'] ?? ''}'.trim();
        final vCode = raw['versionCode'] is num
            ? (raw['versionCode'] as num).round()
            : int.tryParse('${raw['versionCode'] ?? 0}') ?? 0;
        if (vCode > 0) {
          return (
            versionName: vName.isNotEmpty ? vName : StaffConfig.appVersion,
            versionCode: vCode,
          );
        }
      }
    } catch (_) {}
    return (
      versionName: StaffConfig.appVersion,
      versionCode: StaffConfig.buildNumber,
    );
  }

  Future<StaffUpdateInfo> checkForUpdate() async {
    final local = await getInstalledVersionInfo();
    try {
      final res = await http.get(
        Uri.parse(
          '${StaffConfig.updateManifestUrl}?t=${DateTime.now().millisecondsSinceEpoch}',
        ),
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'NutriFreshStaffApp/${StaffConfig.appVersion}',
        },
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          final remoteCode = decoded['versionCode'] is num
              ? (decoded['versionCode'] as num).round()
              : int.tryParse('${decoded['versionCode'] ?? 0}') ?? 0;
          final remoteName = '${decoded['versionName'] ?? ''}'.trim();
          final apkUrl = '${decoded['apkUrl'] ?? ''}'.trim();
          final notes = '${decoded['notes'] ?? ''}'.trim();
          final force = decoded['force'] == true;
          final hasUpdate = remoteCode > local.versionCode && apkUrl.isNotEmpty;
          return StaffUpdateInfo(
            localVersionName: local.versionName,
            localVersionCode: local.versionCode,
            remoteVersionName: remoteName,
            remoteVersionCode: remoteCode,
            apkUrl: apkUrl,
            notes: notes,
            force: force,
            hasUpdate: hasUpdate,
          );
        }
      }
    } catch (_) {}
    return StaffUpdateInfo(
      localVersionName: local.versionName,
      localVersionCode: local.versionCode,
      remoteVersionName: local.versionName,
      remoteVersionCode: local.versionCode,
      apkUrl: '',
      notes: '',
      force: false,
      hasUpdate: false,
    );
  }

  Future<bool> shouldAutoPrompt(StaffUpdateInfo info) async {
    if (!info.hasUpdate) return false;
    if (info.force) return true;
    try {
      final sp = await SharedPreferences.getInstance();
      final ver = sp.getInt(_prefDismissedVer) ?? 0;
      final at = sp.getInt(_prefDismissedAt) ?? 0;
      if (ver == info.remoteVersionCode &&
          DateTime.now().millisecondsSinceEpoch - at < 12 * 3600 * 1000) {
        return false;
      }
    } catch (_) {}
    return true;
  }

  Future<void> markDismissed(int versionCode) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_prefDismissedVer, versionCode);
      await sp.setInt(_prefDismissedAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!supportsNativeApkInstall) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openUnknownSourcesSettings() async {
    if (!supportsNativeApkInstall) return;
    await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
  }

  Future<bool> isBatteryOptimizationIgnored() async {
    if (!supportsNativeApkInstall) return true;
    try {
      return await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!supportsNativeApkInstall) return;
    try {
      await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> installApk(String filePath) async {
    if (!supportsNativeApkInstall) {
      throw Exception('Instalasi APK hanya tersedia di Android.');
    }
    await _channel.invokeMethod<bool>('installApk', {'path': filePath});
  }

  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required bool Function() isCancelled,
  }) async {
    final dirPath = await _channel.invokeMethod<String>('getUpdateCacheDir');
    if (dirPath == null || dirPath.trim().isEmpty) {
      throw Exception('Folder penyimpanan sementara update tidak siap.');
    }
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
    try {
      await for (final f in dir.list()) {
        if (f is File && (f.path.endsWith('.apk') || f.path.endsWith('.part'))) {
          await f.delete();
        }
      }
    } catch (_) {}

    final safeVer = versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '');
    final finalName =
        safeVer.isEmpty ? 'NutriFresh_Staff.apk' : 'NutriFresh_Staff-$safeVer.apk';
    final partFile = File('${dir.path}/$finalName.part');
    final finalFile = File('${dir.path}/$finalName');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'NutriFresh-Staff-Updater/${StaffConfig.appVersion}';
    IOSink? sink;
    try {
      final req = await client.getUrl(Uri.parse(apkUrl));
      req.followRedirects = true;
      req.maxRedirects = 8;
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('Server mengembalikan kode ${resp.statusCode}.');
      }
      final total = resp.contentLength;
      sink = partFile.openWrite();
      var received = 0;
      final hdr = <int>[];
      var lastEmit = 0;

      await for (final chunk in resp) {
        if (isCancelled()) throw Exception('Unduhan dibatalkan.');
        if (hdr.length < 4) hdr.addAll(chunk.take(4 - hdr.length));
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastEmit >= 90 || (total > 0 && received >= total)) {
          lastEmit = now;
          onProgress(received, total);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      final validZip = hdr.length >= 4 &&
          hdr[0] == 0x50 &&
          hdr[1] == 0x4B &&
          hdr[2] == 0x03 &&
          hdr[3] == 0x04;
      if (!validZip || received < 100000) {
        if (await partFile.exists()) await partFile.delete();
        throw Exception('Berkas unduhan bukan paket APK yang valid.');
      }
      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      onProgress(received, total > 0 ? total : received);
      return finalFile.path;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
