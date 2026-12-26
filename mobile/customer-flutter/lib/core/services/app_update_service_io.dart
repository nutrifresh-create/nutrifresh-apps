import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/features/catalog/view_models/shop_view_model.dart';

/// Metadata rilis pembaruan APK NutriFresh dari `latest-apks/update-customer.json`.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.localVersionName,
    required this.localVersionCode,
    required this.remoteVersionName,
    required this.remoteVersionCode,
    required this.apkUrl,
    required this.fallbackWebUrl,
    required this.notes,
    required this.force,
    required this.hasUpdate,
  });

  final String localVersionName;
  final int localVersionCode;
  final String remoteVersionName;
  final int remoteVersionCode;
  final String apkUrl;
  final String fallbackWebUrl;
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

/// Layanan pembaruan APK langsung di dalam aplikasi (tanpa keluar ke browser):
/// - Cek otomatis `latest-apks/update-customer.json`
/// - Unduh stream APK dengan progres real-time (`dart:io` `HttpClient`)
/// - Buka pemasang Android native via `FileProvider` (`id.my.nutrifresh.app/updater`)
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String currentAppVersion = '2.6.13';
  static const int currentBuildNumber = 20000014;

  static const MethodChannel _channel =
      MethodChannel('id.my.nutrifresh.app/updater');
  static const String _prefDismissedVer = 'nf_upd_dismissed_ver';
  static const String _prefDismissedAt = 'nf_upd_dismissed_at';
  static const Duration _snoozeDuration = Duration(hours: 12);

  static bool get supportsNativeApkInstall => !kIsWeb && Platform.isAndroid;

  static int compareSemver(String a, String b) {
    final pa =
        a.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    final pb =
        b.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('.');
    for (var i = 0; i < 3; i++) {
      final na = i < pa.length
          ? int.tryParse(pa[i].replaceAll(RegExp(r'\D'), '')) ?? 0
          : 0;
      final nb = i < pb.length
          ? int.tryParse(pb[i].replaceAll(RegExp(r'\D'), '')) ?? 0
          : 0;
      if (na != nb) return na.compareTo(nb);
    }
    return 0;
  }

  /// Parsing manifest `update-customer.json` (atau fallback GitHub Releases).
  static AppUpdateInfo parseRelease(
    Map<String, dynamic>? rel, {
    String localVersionName = currentAppVersion,
    int localVersionCode = currentBuildNumber,
  }) {
    final remoteCode = rel?['versionCode'] is num
        ? (rel!['versionCode'] as num).round()
        : int.tryParse('${rel?['versionCode'] ?? 0}') ?? 0;
    final rawVerName = '${rel?['versionName'] ?? ''}'.trim();
    final rawTag = '${rel?['tag_name'] ?? ''}'.trim();
    final remoteVerName = rawVerName.isNotEmpty
        ? rawVerName
        : rawTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    final notes = '${rel?['notes'] ?? ''}'.trim();
    final force = rel?['force'] == true;
    final htmlUrl = '${rel?['html_url'] ?? ''}'.trim();

    String apkUrl = '${rel?['apkUrl'] ?? ''}'.trim();
    if (apkUrl.isEmpty && rel?['assets'] is List) {
      for (final a in (rel!['assets'] as List).whereType<Map>()) {
        final name = '${a['name'] ?? ''}'.toLowerCase();
        if (name.endsWith('.apk') &&
            (name.contains('nutrifresh') ||
                name.contains('customer') ||
                apkUrl.isEmpty)) {
          apkUrl = '${a['browser_download_url'] ?? ''}'.trim();
        }
      }
    }

    final hasUpdate = remoteCode > 0
        ? remoteCode > localVersionCode
        : (remoteVerName.isNotEmpty &&
            compareSemver(remoteVerName, localVersionName) > 0);

    final fallbackWeb = htmlUrl.isNotEmpty
        ? htmlUrl
        : (apkUrl.isNotEmpty ? apkUrl : 'https://nutrifresh.my.id/download');

    return AppUpdateInfo(
      localVersionName: localVersionName,
      localVersionCode: localVersionCode,
      remoteVersionName: remoteVerName,
      remoteVersionCode: remoteCode,
      apkUrl: apkUrl,
      fallbackWebUrl: fallbackWeb,
      notes: notes,
      force: force,
      hasUpdate: hasUpdate && (apkUrl.isNotEmpty || fallbackWeb.isNotEmpty),
    );
  }

  Future<({String versionName, int versionCode})> getInstalledVersionInfo() async {
    if (!supportsNativeApkInstall) {
      return (versionName: currentAppVersion, versionCode: currentBuildNumber);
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
            versionName: vName.isNotEmpty ? vName : currentAppVersion,
            versionCode: vCode,
          );
        }
      }
    } catch (_) {}
    return (versionName: currentAppVersion, versionCode: currentBuildNumber);
  }

  Future<AppUpdateInfo> checkForUpdate(ShopViewModel shopVm) async {
    final local = await getInstalledVersionInfo();
    final rel = await shopVm.checkAppUpdate();
    return parseRelease(
      rel,
      localVersionName: local.versionName,
      localVersionCode: local.versionCode,
    );
  }

  Future<bool> shouldAutoPrompt(AppUpdateInfo info) async {
    if (!info.hasUpdate) return false;
    if (info.force) return true;
    try {
      final sp = await SharedPreferences.getInstance();
      final lastVer = sp.getInt(_prefDismissedVer) ?? 0;
      final lastAtMs = sp.getInt(_prefDismissedAt) ?? 0;
      if (lastVer == info.remoteVersionCode && lastAtMs > 0) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - lastAtMs;
        if (elapsed < _snoozeDuration.inMilliseconds) return false;
      }
    } catch (_) {}
    return true;
  }

  Future<void> markDismissed(int versionCode) async {
    if (versionCode <= 0) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_prefDismissedVer, versionCode);
      await sp.setInt(
        _prefDismissedAt,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!supportsNativeApkInstall) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('canRequestPackageInstalls');
      return ok ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openUnknownSourcesSettings() async {
    if (!supportsNativeApkInstall) return;
    await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
  }

  Future<void> installApk(String filePath) async {
    if (!supportsNativeApkInstall) {
      throw Exception('Instalasi APK langsung hanya tersedia di Android.');
    }
    await _channel.invokeMethod<bool>('installApk', {'path': filePath});
  }

  /// Unduh APK langsung ke folder cache internal aplikasi dengan progres byte real-time.
  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required bool Function() isCancelled,
  }) async {
    if (apkUrl.trim().isEmpty) {
      throw Exception('Tautan unduhan APK tidak tersedia.');
    }
    final parsedUri = Uri.tryParse(apkUrl.trim());
    const allowedHosts = {
      'github.com',
      'objects.githubusercontent.com',
      'release-assets.githubusercontent.com',
      'nutrifresh.my.id',
    };
    if (parsedUri == null ||
        parsedUri.scheme != 'https' ||
        !allowedHosts.contains(parsedUri.host.toLowerCase())) {
      throw Exception('Tautan unduhan APK tidak berasal dari sumber resmi NutriFresh.');
    }
    final dirPath = await _channel.invokeMethod<String>('getUpdateCacheDir');
    if (dirPath == null || dirPath.trim().isEmpty) {
      throw Exception('Folder penyimpanan sementara update tidak siap.');
    }

    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    try {
      await for (final entity in dir.list()) {
        if (entity is File &&
            (entity.path.endsWith('.apk') || entity.path.endsWith('.part'))) {
          await entity.delete();
        }
      }
    } catch (_) {}

    final safeVer = versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '');
    final finalName =
        safeVer.isEmpty ? 'NutriFresh.apk' : 'NutriFresh-$safeVer.apk';
    final partFile = File('${dir.path}/$finalName.part');
    final finalFile = File('${dir.path}/$finalName');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'NutriFresh-Android-Updater/$currentAppVersion';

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
      final headerBytes = <int>[];
      var lastEmitMs = 0;

      await for (final chunk in resp) {
        if (isCancelled()) {
          throw const _UpdateCancelledException();
        }
        if (headerBytes.length < 4) {
          headerBytes.addAll(chunk.take(4 - headerBytes.length));
        }
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastEmitMs >= 90 || (total > 0 && received >= total)) {
          lastEmitMs = nowMs;
          onProgress(received, total);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      final validZip = headerBytes.length >= 4 &&
          headerBytes[0] == 0x50 &&
          headerBytes[1] == 0x4B &&
          headerBytes[2] == 0x03 &&
          headerBytes[3] == 0x04;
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
      if (e is _UpdateCancelledException) rethrow;
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

class _UpdateCancelledException implements Exception {
  const _UpdateCancelledException();
  @override
  String toString() => 'Unduhan dibatalkan.';
}
