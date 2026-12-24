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
