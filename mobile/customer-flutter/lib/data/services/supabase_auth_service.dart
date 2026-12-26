import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';

/// Service autentikasi Member NutriFresh (WA+PIN, Reverse WA Verify, Email OTP, dan Google Sign-In Native!).
class SupabaseAuthService {
  SupabaseAuthService({SupabaseClient? client}) : _overrideClient = client;

  final SupabaseClient? _overrideClient;

  SupabaseClient get _client => _overrideClient ?? Supabase.instance.client;

  /// Normalisasi nomor HP Indonesia ke format `628...`.
  static String normalizeIndoPhone(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '';
    if (d.startsWith('0')) {
      d = '62${d.substring(1)}';
    } else if (d.startsWith('8')) {
      d = '62$d';
    }
    return d;
  }

  /// Validasi ketat nomor HP Indonesia (blokir pola angka palsu berulang/berurutan).
  static bool isValidIndoPhone(String raw) {
    final v = normalizeIndoPhone(raw);
    if (!RegExp(r'^628[1-9][0-9]{7,11}$').hasMatch(v)) return false;
    final local = v.substring(2);
    if (RegExp(r'([0-9])\1{6,}').hasMatch(local)) return false;
    if (local.contains('12345678') ||
        local.contains('23456789') ||
        local.contains('87654321') ||
        local.contains('98765432') ||
        local.contains('01234567')) {
      return false;
    }
    return true;
  }

  Future<Map<String, dynamic>> fetchWaVerifyConfig() async {
    try {
      final res = await _client.functions.invoke(
        'whatsapp-verify',
        body: {
          'action': 'get_config',
          'tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (res.data is Map) {
        return Map<String, dynamic>.from(res.data as Map);
      }
    } catch (_) {}
    return const <String, dynamic>{'enabled': false, 'bot_phone': ''};
  }

  Future<Map<String, dynamic>> startWaRegisterVerification({
    required String phone,
    required String name,
    required String pin,
    String address = '',
    String addressNote = '',
    String email = '',
  }) async {
    try {
      final res = await _client.functions.invoke(
        'whatsapp-verify',
        body: {
          'action': 'start_register',
          'tenant_id': SupabaseConfig.tenantId,
          'phone': phone.trim(),
          'name': name.trim(),
          'pin': pin.trim(),
          'address': address.trim(),
          'address_note': addressNote.trim(),
          'email': email.trim().toLowerCase(),
        },
      );
      final map =
          res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      if (map['fallback_direct'] == true) return map;
      if (map['ok'] != true) {
        throw AuthFriendlyException(
          _cleanError('${map['error'] ?? 'Gagal memulai verifikasi WhatsApp.'}'),
        );
      }
      return map;
    } on FunctionException catch (e) {
      throw AuthFriendlyException(_extractFunctionError(e, 'Gagal memulai verifikasi WhatsApp.'));
    }
  }

  Future<Map<String, dynamic>> startWaResetPinVerification({
    required String phone,
    required String newPin,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'whatsapp-verify',
        body: {
          'action': 'start_reset_pin',
          'tenant_id': SupabaseConfig.tenantId,
          'phone': phone.trim(),
          'new_pin': newPin.trim(),
        },
      );
      final map =
          res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      if (map['fallback_direct'] == true) return map;
      if (map['ok'] != true) {
        throw AuthFriendlyException(
          _cleanError('${map['error'] ?? 'Gagal memulai verifikasi reset PIN via WhatsApp.'}'),
        );
      }
      return map;
    } on FunctionException catch (e) {
      throw AuthFriendlyException(
        _extractFunctionError(e, 'Gagal memulai verifikasi reset PIN via WhatsApp.'),
      );
    }
  }

  Future<Map<String, dynamic>> startWaChangePhoneVerification({
    required String currentPhone,
    required String newPhone,
    required String sessionToken,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'whatsapp-verify',
        body: {
          'action': 'start_change_phone',
          'tenant_id': SupabaseConfig.tenantId,
          'current_phone': currentPhone.trim(),
          'new_phone': newPhone.trim(),
          'session_token': sessionToken.trim(),
        },
      );
      final map =
          res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      if (map['ok'] != true) {
        throw AuthFriendlyException(
          _cleanError('${map['error'] ?? 'Gagal memulai verifikasi nomor WhatsApp.'}'),
        );
      }
      return map;
    } on FunctionException catch (e) {
      throw AuthFriendlyException(
        _extractFunctionError(e, 'Gagal memulai verifikasi nomor WhatsApp.'),
      );
    }
  }

  Future<Map<String, dynamic>> checkWaVerificationStatus({
    required String verificationId,
    required String pollSecret,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'whatsapp-verify',
        body: {
          'action': 'check_status',
          'tenant_id': SupabaseConfig.tenantId,
          'verification_id': verificationId.trim(),
          'poll_secret': pollSecret.trim(),
        },
      );
      return res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{'status': 'pending'};
    } on FunctionException catch (e) {
      throw AuthFriendlyException(_extractFunctionError(e, 'Gagal memeriksa status verifikasi.'));
    }
  }

  static String _extractFunctionError(FunctionException e, String fallback) {
    final det = e.details;
    if (det is Map && det['error'] != null) {
      return _cleanError('${det['error']}');
    }
    if (det is String && det.trim().isNotEmpty) {
      return _cleanError(det);
    }
    return fallback;
  }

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

  /// Kirim kode OTP verifikasi ke alamat email yang ingin ditautkan / diubah pada Data Member.
  Future<void> sendEmailVerificationOtp(String email) async {
    final clean = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(clean)) {
      throw const AuthFriendlyException('Format alamat email tidak valid.');
    }
    try {
      await _client.auth.signInWithOtp(
        email: clean,
        shouldCreateUser: true,
      );
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('rate limit') ||
          msg.contains('too many') ||
          msg.contains('seconds')) {
        throw const AuthFriendlyException(
          'Tunggu sebentar (60 detik) sebelum meminta kode OTP email lagi.',
        );
      }
      throw AuthFriendlyException(
        e.message.isNotEmpty ? e.message : 'Gagal mengirim kode OTP ke email.',
      );
    }
  }

  /// Verifikasi kode OTP 6–8 digit dari email lalu tautkan & tandai `emailVerified = true` di server.
  Future<Map<String, dynamic>> verifyEmailOtpAndLinkMember({
    required String phone,
    required String email,
    required String otpCode,
    required String sessionToken,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanOtp = otpCode.replaceAll(RegExp(r'\D'), '').trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(cleanEmail)) {
      throw const AuthFriendlyException('Format alamat email tidak valid.');
    }
    if (cleanOtp.length < 6 || cleanOtp.length > 8) {
      throw const AuthFriendlyException(
        'Masukkan kode OTP 6–8 digit yang dikirim ke email Anda.',
      );
    }

    try {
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
    } on AuthException {
      throw const AuthFriendlyException(
        'Kode OTP email salah atau sudah kedaluwarsa. Periksa kotak masuk/spam Anda.',
      );
    } catch (_) {
      throw const AuthFriendlyException(
        'Kode OTP email salah atau sudah kedaluwarsa. Coba kirim ulang kode baru.',
      );
    }

    try {
      final raw = await _client.rpc(
        'nf_member_verify_and_set_email',
        params: {
          'p_phone': normalizeIndoPhone(phone),
          'p_session_token': sessionToken.trim(),
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
      throw const AuthFriendlyException(
        'Gagal menyinkronkan email terverifikasi.',
      );
    } on PostgrestException catch (e) {
      throw AuthFriendlyException(_cleanError(e.message));
    } finally {
      try {
        await _client.auth.signOut();
      } catch (_) {}
    }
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
    if (msg.contains('EMAIL_IN_USE')) {
      return 'Email ini sudah tertaut ke akun member lain.';
    }
    if (msg.contains('UNAUTHORIZED_EMAIL')) {
      return 'Verifikasi kode OTP email diperlukan terlebih dahulu.';
    }
    if (msg.contains('UNAUTHORIZED')) {
      return 'Sesi member habis. Silakan keluar lalu masuk ulang.';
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
