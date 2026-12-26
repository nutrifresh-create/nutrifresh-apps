import '../../ui/features/catalog/view_models/shop_view_model.dart';

/// Metadata rilis pembaruan aplikasi (implementasi Web/iOS PWA tanpa `dart:io`).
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

/// Stub Web/iOS PWA untuk `AppUpdateService` — versi Web selalu otomatis mutakhir dari Cloudflare Pages.
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String currentAppVersion = '2.6.13';
  static const int currentBuildNumber = 20000014;

  static bool get supportsNativeApkInstall => false;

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

  static AppUpdateInfo parseRelease(
    Map<String, dynamic>? rel, {
    String localVersionName = currentAppVersion,
    int localVersionCode = currentBuildNumber,
  }) {
    return AppUpdateInfo(
      localVersionName: localVersionName,
      localVersionCode: localVersionCode,
      remoteVersionName: localVersionName,
      remoteVersionCode: localVersionCode,
      apkUrl: '',
      fallbackWebUrl: 'https://nutrifresh.my.id/download',
      notes: '',
      force: false,
      hasUpdate: false,
    );
  }

  Future<({String versionName, int versionCode})> getInstalledVersionInfo() async {
    return (versionName: currentAppVersion, versionCode: currentBuildNumber);
  }

  Future<AppUpdateInfo> checkForUpdate(ShopViewModel shopVm) async {
    return parseRelease(null);
  }

  Future<bool> shouldAutoPrompt(AppUpdateInfo info) async => false;
  Future<void> markDismissed(int versionCode) async {}
  Future<bool> canRequestPackageInstalls() async => false;
  Future<void> openUnknownSourcesSettings() async {}

  Future<void> installApk(String filePath) async {
    throw Exception('Instalasi APK langsung hanya tersedia di Android.');
  }

  Future<String> downloadApk({
    required String apkUrl,
    required String versionName,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required bool Function() isCancelled,
  }) async {
    throw Exception('Unduhan APK langsung hanya tersedia di Android.');
  }
}
