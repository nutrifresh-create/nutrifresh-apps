import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';

/// Service autentikasi Member NutriFresh (WA+PIN, Email OTP, dan Google Sign-In Native!).
class SupabaseAuthService {
  SupabaseAuthService({SupabaseClient? client}) : _overrideClient = client;

  final SupabaseClient? _overrideClient;

  SupabaseClient get _client => _overrideClient ?? Supabase.instance.client;

  Future<Map<String, dynamic>> loginMemberPin({
    required String phone,
    required String pin,
  }) async {
    final res = await _client.rpc(
      'nf_member_login_pin',
      params: {
        'p_phone': phone.trim(),
        'p_pin': pin.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
        'p_soft_error': true,
      },
    );
    final map =
        res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    if (map['ok'] == false) {
      throw AuthFriendlyException(
        _cleanError('${map['error'] ?? 'PIN 6 digit salah.'}'),
      );
    }
    return map;
  }

  Future<Map<String, dynamic>> registerMemberPin({
    required String phone,
    required String name,
    required String pin,
    String address = '',
    String addressNote = '',
    String email = '',
  }) async {
    final res = await _client.rpc(
      'nf_member_register_pin',
      params: {
        'p_phone': phone.trim(),
        'p_name': name.trim(),
        'p_pin': pin.trim(),
        'p_address': address.trim(),
        'p_address_note': addressNote.trim(),
        'p_email': email.trim().toLowerCase(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> syncGoogleMember({
    String phone = '',
    String name = '',
    String address = '',
    String addressNote = '',
  }) async {
    final res = await _client.rpc(
      'nf_member_google_sync',
      params: {
        'p_phone': phone.trim(),
        'p_name': name.trim(),
        'p_address': address.trim(),
        'p_address_note': addressNote.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  }

  /// Keluar penuh dari Supabase Auth + GoogleSignIn agar akun tidak tersisa setelah logout.
  Future<void> signOutAll() async {
    try {
      await _client.auth.signOut();
    } catch (_) {}
    if (kIsWeb) return;
    try {
      final googleSignIn = GoogleSignIn(
        scopes: const ['email', 'profile'],
        serverClientId: SupabaseConfig.googleWebClientId,
      );
      await googleSignIn.signOut();
    } catch (_) {}
  }

  /// Sinkronkan sesi OAuth Google Web setelah browser kembali dari halaman login Google.
  Future<Map<String, dynamic>?> trySyncCurrentWebOAuthSession() async {
    if (!kIsWeb) return null;
    final user = _client.auth.currentUser;
    if (user == null) return null;
    try {
      final staffRes = await _client.rpc(
        'nf_get_my_staff_profile',
        params: {'p_tenant_id': SupabaseConfig.tenantId},
      );
      if (staffRes is Map &&
          (staffRes['found'] == true ||
              staffRes['is_staff'] == true ||
              '${staffRes['role'] ?? ''}'.trim().isNotEmpty)) {
        await signOutAll();
        return null;
      }
    } catch (_) {}
    try {
      final meta = user.userMetadata ?? const <String, dynamic>{};
      final disp = '${meta['full_name'] ?? meta['name'] ?? ''}'.trim();
      return await syncGoogleMember(name: disp);
    } catch (_) {
      return null;
    }
  }

  /// Native Google Sign-In tanpa membuka Chrome (via Android Credential Manager / Google Play Services).
  /// Dilengkapi guard email Staff agar akun internal toko tidak tertukar dengan akun Pelanggan.
  Future<Map<String, dynamic>?> signInWithGoogleNative() async {
    final googleSignIn = GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: SupabaseConfig.googleWebClientId,
    );

    final account = await googleSignIn.signIn();
    if (account == null) return null; // Dibatalkan user.

    final auth = await account.authentication;
    final idToken = auth.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthFriendlyException(
        'Token Google tidak ditemukan. Pastikan package ID & SHA-1 sudah terdaftar di Google Cloud Console.',
      );
    }

    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: auth.accessToken,
    );

    // Guard Staff/Admin: cegah email staff aktif login sebagai member (selaras web/index.html).
    try {
      final staffRes = await _client.rpc(
        'nf_get_my_staff_profile',
        params: {'p_tenant_id': SupabaseConfig.tenantId},
      );
      if (staffRes is Map &&
          (staffRes['found'] == true ||
              staffRes['is_staff'] == true ||
              '${staffRes['role'] ?? ''}'.trim().isNotEmpty)) {
        await signOutAll();
        throw const AuthFriendlyException(
          'Email ini terdaftar sebagai akun Staff/Admin NutriFresh. Gunakan email pribadi atau masuk via Nomor WA + PIN.',
        );
      }
    } on AuthFriendlyException {
      rethrow;
    } catch (_) {
      // Bukan staff / RPC tidak tersedia -> lanjutkan sync member.
    }

    return syncGoogleMember(name: account.displayName ?? '');
  }

  Future<bool> signInWithGoogleBrowserFallback() {
    final redirect = kIsWeb
        ? '${Uri.base.origin}/'
        : SupabaseConfig.oauthRedirectUrl;
    return _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirect,
    );
  }

  Future<Map<String, dynamic>> lookupRecoveryEmail(String identifier) async {
    final res = await _client.rpc(
      'nf_member_lookup_recovery_email',
      params: {
        'p_identifier': identifier.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'found': false};
  }

  Future<void> sendResetPinOtpEmail(String email) async {
    final clean = email.trim().toLowerCase();
    if (!clean.contains('@')) {
      throw const AuthFriendlyException('Alamat email tidak valid.');
    }
    await _client.auth.signInWithOtp(
      email: clean,
      // Jangan pernah membuat akun Auth yatim bila email belum terdaftar.
      shouldCreateUser: false,
    );
  }

  Future<Map<String, dynamic>> sendServerResetOtp(String identifier) async {
    final res = await _client.functions.invoke(
      'send-push',
      body: {
        'action': 'member_send_reset_otp',
        'identifier': identifier.trim(),
      },
    );
    final data = res.data;
    if (data is Map && data['ok'] == true) {
      return Map<String, dynamic>.from(data);
    }
    final err = data is Map ? '${data['error'] ?? ''}' : '';
    throw AuthFriendlyException(
      err.isNotEmpty ? err : 'Gagal mengirim kode OTP pemulihan.',
    );
  }

  Future<void> verifyServerResetOtpAndSetPin({
    required String challengeId,
    required String otpCode,
    required String newPin,
  }) async {
    final cleanOtp = otpCode.replaceAll(RegExp(r'\D'), '').trim();
    final cleanPin = newPin.trim();
    if (cleanOtp.length < 6 || cleanOtp.length > 8) {
      throw const AuthFriendlyException('Masukkan kode OTP 6–8 digit.');
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanPin)) {
      throw const AuthFriendlyException('PIN baru harus tepat 6 digit angka.');
    }
    final res = await _client.functions.invoke(
      'send-push',
      body: {
        'action': 'member_verify_reset_otp',
        'challenge_id': challengeId.trim(),
        'otp_code': cleanOtp,
      },
    );
    final data = res.data;
    if (data is! Map || data['ok'] != true) {
      final err = data is Map ? '${data['error'] ?? ''}' : '';
      throw AuthFriendlyException(
        err.isNotEmpty ? err : 'Kode OTP salah atau kedaluwarsa.',
      );
    }
    final refresh = '${data['refresh_token'] ?? ''}'.trim();
    if (refresh.isEmpty) {
      throw const AuthFriendlyException('Sesi pemulihan tidak lengkap.');
    }
    await _client.auth.setSession(refresh);
    try {
      await _client.rpc(
        'nf_member_reset_pin_via_email_otp',
        params: {
          'p_new_pin': cleanPin,
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
    } finally {
      try {
        await _client.auth.signOut();
      } catch (_) {}
    }
  }

  Future<void> verifyOtpAndResetPin({
    required String email,
    required String otpCode,
    required String newPin,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanOtp = otpCode.replaceAll(RegExp(r'\D'), '').trim();
    final cleanPin = newPin.trim();
    if (cleanOtp.length < 6 || cleanOtp.length > 8) {
      throw const AuthFriendlyException(
        'Masukkan kode OTP 6–8 digit dari email Anda.',
      );
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanPin)) {
      throw const AuthFriendlyException('PIN baru harus tepat 6 digit angka.');
    }

    try {
      await _client.auth.verifyOTP(
        email: cleanEmail,
        token: cleanOtp,
        type: OtpType.email,
      );
    } catch (_) {
      await _client.auth.verifyOTP(
        email: cleanEmail,
        token: cleanOtp,
        type: OtpType.magiclink,
      );
    }

    try {
      await _client.rpc(
        'nf_member_reset_pin_via_email_otp',
        params: {
          'p_new_pin': cleanPin,
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
    } finally {
      try {
        await _client.auth.signOut();
      } catch (_) {}
    }
  }

  Future<List<Map<String, dynamic>>> fetchPublicProducts({int limit = 120}) async {
    // Membaca dari view publik `nf_inventory_public` agar kolom internal `cost` tidak pernah diakses.
    final res = await _client
        .from('nf_inventory_public')
        .select('id, name, category, unit, price, stock, active, img_url, data')
        .eq('tenant_id', SupabaseConfig.tenantId)
        .eq('active', true)
        .order('name', ascending: true)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  static String _cleanError(String raw) {
    final msg = raw.trim();
    if (msg.contains('NO_PIN_SET')) {
      return 'Nomor ini belum punya PIN. Silakan pilih tab Daftar Baru dengan nomor WA yang sama agar poin lama terbawa.';
    }
    if (msg.contains('WRONG_PIN')) {
      return 'PIN 6 digit yang Anda masukkan salah.';
    }
    if (msg.contains('NOT_FOUND')) {
      return 'Nomor WhatsApp belum terdaftar. Silakan daftar baru.';
    }
    return msg
        .replaceFirst(RegExp(r'^[A-Z_]+:\s*'), '')
        .replaceFirst(RegExp(r'^PostgrestException\(message:\s*'), '');
  }
}

class AuthFriendlyException implements Exception {
  const AuthFriendlyException(this.message);
  final String message;

  @override
  String toString() => message;
}
