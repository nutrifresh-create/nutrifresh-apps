/// Konfigurasi publik Supabase, Google OAuth & rilis APK NutriFresh POS Flutter.
class PosConfig {
  PosConfig._();

  static const String supabaseUrl = 'https://dsidhlpgdanmgndrbksx.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o';
  static const String tenantId = 'nutrifresh';

  static const String googleWebClientId =
      '458092033684-aicptmd1m4fe4ctvcmilj6l3fe6bjfpd.apps.googleusercontent.com';

  /// Package ID permanen resmi NutriFresh POS (menggantikan POS WebView lama).
  static const String packageId = 'id.my.nutrifresh.pos';
  static const String oauthRedirectUrl =
      'id.my.nutrifresh.pos://login-callback';

  static const String appVersion = '2.8.11';
  static const int buildNumber = 20000032;

  static const String updateManifestUrl =
      'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-apks/update-pos.json';
  static const String desktopUpdateManifestUrl =
      'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-desktop/update-desktop-pos.json';
  static const String downloadPageUrl = 'https://nutrifresh.my.id/download-owner';
  static const String webOrigin = 'https://nutrifresh.my.id';

  static const String storageBucket = 'nutrifresh-media';
  static const String defaultBranchId = 'cabang-1';
  static const String pinSalt = 'NF_CILACAP_2026_SALT::';
}
