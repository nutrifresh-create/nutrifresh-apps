/// Konfigurasi publik Supabase & Google Sign-In yang dipakai bersama Web, POS, Staff & Office.
abstract final class SupabaseConfig {
  static const String url = 'https://dsidhlpgdanmgndrbksx.supabase.co';
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
      'eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.'
      'lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o';

  /// Web Client ID Google yang sama dengan APK Capacitor lama (Credential Manager / google_sign_in).
  static const String googleWebClientId =
      '458092033684-aicptmd1m4fe4ctvcmilj6l3fe6bjfpd.apps.googleusercontent.com';

  static const String tenantId = 'nutrifresh';
  static const String defaultBranchId = 'cabang-1';
  static const String oauthRedirectUrl =
      'id.my.nutrifresh.customer://login-callback';
}
