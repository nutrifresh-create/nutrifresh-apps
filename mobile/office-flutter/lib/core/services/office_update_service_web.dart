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

  static bool get supportsNativeApkInstall => false;
  static bool get isDesktopPlatform => false;
  static bool get supportsInAppUpdate => false;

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

  Future<OfficeUpdateInfo?> checkForUpdate({bool respectSnooze = true}) async => null;
  Future<void> markDismissed(int versionCode) async {}
  Future<bool> canRequestPackageInstalls() async => false;
  Future<void> openUnknownSourcesSettings() async {}
  Future<bool> isIgnoringBatteryOptimizations() async => true;
  Future<void> requestIgnoreBatteryOptimizations() async {}
  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int received, int total) onProgress,
    bool Function()? isCancelled,
  }) async =>
      throw UnsupportedError('Web tidak mendukung pemasangan APK.');
  Future<void> installApk(String filePath) async {}
}
