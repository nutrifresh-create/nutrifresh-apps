/// Konfigurasi publik Supabase yang dipakai bersama dengan Web, POS, Staff & Office.
abstract final class SupabaseConfig {
  static const String url = 'https://dsidhlpgdanmgndrbksx.supabase.co';
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
      'eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRzaWRobHBnZGFubWduZHJia3N4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMzU4MjksImV4cCI6MjExMDgxMTgyOX0.'
      'lMPZB67yKcaT55sJjSZG-p0QJuuEc4Tfvez3GA_GA7o';

  static const String tenantId = 'nutrifresh';
  static const String defaultBranchId = 'cabang-1';
  static const String oauthRedirectUrl =
      'id.my.nutrifresh.customer://login-callback';
}
