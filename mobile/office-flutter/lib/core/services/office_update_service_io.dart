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

  /// URL berkas installer sesuai platform aktif (APK di Android, `.exe` di Windows, `.dmg` di macOS).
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
  static bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS);
  static bool get supportsInAppUpdate =>
      supportsNativeApkInstall || isDesktopPlatform;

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

  static String resolveDesktopDownloadUrl(
    Map<String, dynamic> manifest, {
    required bool isMac,
  }) {
    final winUrl = '${manifest['downloadUrl'] ?? manifest['apkUrl'] ?? ''}'.trim();
    if (!isMac) return winUrl;
    final macUrl = '${manifest['macDownloadUrl'] ?? ''}'.trim();
    if (macUrl.isNotEmpty) return macUrl;
    if (winUrl.toLowerCase().endsWith('.exe')) {
      return '${winUrl.substring(0, winUrl.length - 4)}_MacBook.dmg';
    }
    return 'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-desktop/NutriFresh_Office_MacBook.dmg';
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
      final manifestBase = isDesktopPlatform
          ? OfficeConfig.desktopUpdateManifestUrl
          : OfficeConfig.updateManifestUrl;
      final uri = Uri.parse(
        '$manifestBase?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final rel = jsonDecode(utf8.decode(res.bodyBytes));
      if (rel is! Map<String, dynamic>) return null;

      final remoteCode = rel['versionCode'] is num
          ? (rel['versionCode'] as num).round()
          : int.tryParse('${rel['versionCode'] ?? 0}') ?? 0;
      final remoteName = '${rel['versionName'] ?? ''}'.trim();
      final downloadUrl = isDesktopPlatform
          ? resolveDesktopDownloadUrl(rel, isMac: Platform.isMacOS)
          : '${rel['apkUrl'] ?? ''}'.trim();
      final notes = '${rel['notes'] ?? ''}'.trim();
      final force = rel['force'] == true;

      final newerByCode = remoteCode > 0 && remoteCode > localCode;
      final newerBySemver = remoteName.isNotEmpty &&
          (remoteCode <= 0 || remoteCode >= localCode) &&
          compareSemver(remoteName, localName) > 0;
      final hasUpdate = (newerByCode || newerBySemver) && downloadUrl.isNotEmpty;

      final info = OfficeUpdateInfo(
        localVersionName: localName,
        localVersionCode: localCode,
        remoteVersionName: remoteName.isNotEmpty ? remoteName : localName,
        remoteVersionCode: remoteCode > 0 ? remoteCode : localCode,
        apkUrl: downloadUrl,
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
    if (isDesktopPlatform) return true;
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
    if (!supportsInAppUpdate) {
      throw UnsupportedError('Pembaruan langsung hanya didukung di Android, Windows, dan macOS.');
    }

    final String dirPath;
    final String ext;
    if (supportsNativeApkInstall) {
      final p = await _ch.invokeMethod<String>('getUpdateCacheDir');
      if (p == null || p.isEmpty) {
        throw Exception('Folder penyimpanan update tidak tersedia.');
      }
      dirPath = p;
      ext = 'apk';
    } else {
      dirPath = '${Directory.systemTemp.path}${Platform.pathSeparator}nutrifresh_office_updates';
      ext = Platform.isWindows ? 'exe' : 'dmg';
    }

    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
    try {
      await for (final entity in dir.list()) {
        if (entity is File &&
            (entity.path.endsWith('.$ext') || entity.path.endsWith('.part'))) {
          await entity.delete();
        }
      }
    } catch (_) {}

    final safeVer = versionName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final sep = Platform.pathSeparator;
    final file = File('$dirPath${sep}NutriFresh_Office_$safeVer.$ext');
    final tmp = File('${file.path}.part');
    if (tmp.existsSync()) tmp.deleteSync();

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    IOSink? sink;
    try {
      final req = await client.getUrl(Uri.parse(apkUrl));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set('User-Agent', 'NutriFresh-Office-Flutter/${OfficeConfig.appVersion}');
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('Server mengembalikan HTTP ${resp.statusCode}.');
      }
      final total = resp.contentLength;
      var received = 0;
      final headerBytes = <int>[];
      var lastEmitMs = 0;
      sink = tmp.openWrite();
      await for (final chunk in resp) {
        if (isCancelled != null && isCancelled()) {
          throw Exception('Unduhan dibatalkan.');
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

      if (ext == 'exe') {
        final validPe = headerBytes.length >= 2 &&
            headerBytes[0] == 0x4D &&
            headerBytes[1] == 0x5A;
        if (!validPe || received < 500000) {
          if (tmp.existsSync()) tmp.deleteSync();
          throw Exception('File installer Windows (.exe) tidak valid.');
        }
      } else if (received < 100000) {
        if (tmp.existsSync()) tmp.deleteSync();
        throw Exception('File pembaruan terlalu kecil atau rusak.');
      }

      if (file.existsSync()) file.deleteSync();
      await tmp.rename(file.path);
      onProgress(received, total > 0 ? total : received);
      return file.path;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> installApk(String filePath) async {
    if (supportsNativeApkInstall) {
      await _ch.invokeMethod<void>('installApk', {'path': filePath});
      return;
    }
    if (!kIsWeb && Platform.isWindows) {
      try {
        await Process.start(
          filePath,
          const ['/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
          mode: ProcessStartMode.detached,
        );
      } catch (_) {
        await Process.start(
          'cmd',
          ['/c', 'start', '', filePath],
          mode: ProcessStartMode.detached,
        );
      }
      Future<void>.delayed(const Duration(milliseconds: 500), () => exit(0));
      return;
    }
    if (!kIsWeb && Platform.isMacOS) {
      await Process.start(
        'open',
        [filePath],
        mode: ProcessStartMode.detached,
      );
    }
  }
}
