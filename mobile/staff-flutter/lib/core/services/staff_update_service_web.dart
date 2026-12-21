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

/// Stub Web untuk StaffUpdateService (tanpa `dart:io`).
class StaffUpdateService {
  StaffUpdateService._();
  static final StaffUpdateService instance = StaffUpdateService._();

  static bool get supportsNativeApkInstall => false;

  Future<({String versionName, int versionCode})> getInstalledVersionInfo() async =>
      (versionName: StaffConfig.appVersion, versionCode: StaffConfig.buildNumber);

  Future<StaffUpdateInfo> checkForUpdate() async => const StaffUpdateInfo(
        localVersionName: StaffConfig.appVersion,
        localVersionCode: StaffConfig.buildNumber,
        remoteVersionName: StaffConfig.appVersion,
        remoteVersionCode: StaffConfig.buildNumber,
        apkUrl: '',
        notes: '',
        force: false,
        hasUpdate: false,
      );

  Future<bool> shouldAutoPrompt(StaffUpdateInfo info) async => false;
  Future<void> markDismissed(int versionCode) async {}
  Future<bool> canRequestPackageInstalls() async => false;
  Future<void> openUnknownSourcesSettings() async {}
  Future<bool> isBatteryOptimizationIgnored() async => true;
  Future<void> requestIgnoreBatteryOptimizations() async {}
  Future<void> installApk(String filePath) async {}

  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required bool Function() isCancelled,
  }) async {
    throw Exception('Unduhan APK hanya tersedia di Android.');
  }
}
