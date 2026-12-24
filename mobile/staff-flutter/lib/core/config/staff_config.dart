/// Konfigurasi publik Supabase, Google OAuth & rilis APK Staff NutriFresh.
class StaffConfig {
  StaffConfig._();

  static const String supabaseUrl = 'https://dsidhlpgdanmgndrbksx.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o';
  static const String tenantId = 'nutrifresh';

  static const String googleWebClientId =
      '458092033684-aicptmd1m4fe4ctvcmilj6l3fe6bjfpd.apps.googleusercontent.com';
  static const String oauthRedirectUrl = 'id.my.nutrifresh.staff://login-callback';

  static const String packageId = 'id.my.nutrifresh.staff';
  static const String appVersion = '2.1.4';
  static const int buildNumber = 20000006;

  static const String updateManifestUrl =
      'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-apks/update-staff.json';
  static const String downloadPageUrl = 'https://nutrifresh.my.id/download-staff';

  static const double defaultStoreLat = -7.705366;
  static const double defaultStoreLng = 109.014959;
  static const double defaultStoreRadiusMeters = 50.0;

  static const String storageBucket = 'nutrifresh-media';
}
