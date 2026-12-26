/// Konfigurasi publik Supabase, Google OAuth & rilis APK NutriFresh Office Flutter.
class OfficeConfig {
  OfficeConfig._();

  static const String supabaseUrl = 'https://dsidhlpgdanmgndrbksx.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o';
  static const String tenantId = 'nutrifresh';

  static const String googleWebClientId =
      '458092033684-aicptmd1m4fe4ctvcmilj6l3fe6bjfpd.apps.googleusercontent.com';

  /// Package ID permanen resmi NutriFresh Office (menggantikan Office WebView lama).
  static const String packageId = 'id.my.nutrifresh.office';
  static const String oauthRedirectUrl =
      'id.my.nutrifresh.office://login-callback';

  static const String appVersion = '2.3.4';
  static const int buildNumber = 20000007;

  static const String updateManifestUrl =
      'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-apks/update-office.json';
  static const String desktopUpdateManifestUrl =
      'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-desktop/update-desktop-office.json';
  static const String downloadPageUrl = 'https://nutrifresh.my.id/download-owner';
  static const String webOrigin = 'https://nutrifresh.my.id';
  static const String posWebUrl = 'https://nutrifresh.my.id/pos/';

  static const String storageBucket = 'nutrifresh-media';
  static const String defaultBranchId = 'cabang-1';
}
