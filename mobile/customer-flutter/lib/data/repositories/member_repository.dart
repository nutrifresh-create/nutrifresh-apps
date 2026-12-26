import 'package:flutter/foundation.dart';

import '../../domain/models/member_account.dart';
import '../services/session_storage_service.dart';
import '../services/supabase_auth_service.dart';

/// Hasil percobaan Login Google native agar UI tahu kapan user batal vs fallback ke browser.
class GoogleAuthResult {
  const GoogleAuthResult({
    this.member,
    this.cancelled = false,
    this.needsPhoneLink = false,
    this.fallbackNotice,
  });

  final MemberAccount? member;
  final bool cancelled;
  final bool needsPhoneLink;
  final String? fallbackNotice;
}

/// Repository tunggal untuk sesi Member.
class MemberRepository {
  MemberRepository({
    required SupabaseAuthService authService,
    required SessionStorageService storage,
  })  : _authService = authService,
        _storage = storage;

  final SupabaseAuthService _authService;
  final SessionStorageService _storage;

  Future<MemberAccount?> restoreSession() async {
    final cached = await _storage.readMember();
    if (cached != null) return cached;
    if (kIsWeb) {
      final synced = await _authService.trySyncCurrentWebOAuthSession();
      final rawMember = synced?['member'];
      if (rawMember is Map) {
        final member =
            MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
        await _storage.saveMember(member);
        final tok = '${synced?['sessionToken'] ?? ''}'.trim();
        if (tok.isNotEmpty) {
          await _storage.saveSessionToken(tok);
        }
        return member;
      }
    }
    return null;
  }

  Future<String> readSessionToken() => _storage.readSessionToken();

  Future<void> saveMemberCache(MemberAccount member) =>
      _storage.saveMember(member);

  Future<void> saveSessionToken(String token) => _storage.saveSessionToken(token);

  Future<bool> isGuestMode() => _storage.isGuestMode();

  Future<void> enterGuestMode() => _storage.setGuestMode(true);

  Future<void> logout() async {
    await _authService.signOutAll();
    await _storage.clearSession();
    await _storage.clearAccountScopedData();
  }

  Future<MemberAccount> loginWithPin({
    required String phone,
    required String pin,
  }) async {
    final payload = await _authService.loginMemberPin(phone: phone, pin: pin);
    final rawMember = payload['member'];
    if (rawMember is! Map) {
      throw const AuthFriendlyException(
        'Data member tidak ditemukan. Periksa nomor WA dan PIN Anda.',
      );
    }
    final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
    await _storage.saveMember(member);
    final tok = '${payload['sessionToken'] ?? ''}'.trim();
    if (tok.isNotEmpty) {
      await _storage.saveSessionToken(tok);
    }
    return member;
  }

  Future<MemberAccount> registerWithPin({
    required String phone,
    required String name,
    required String pin,
    String address = '',
    String addressNote = '',
    String email = '',
  }) async {
    final payload = await _authService.registerMemberPin(
      phone: phone,
      name: name,
      pin: pin,
      address: address,
      addressNote: addressNote,
      email: email,
    );
    final rawMember = payload['member'];
    if (rawMember is! Map) {
      throw const AuthFriendlyException('Pendaftaran gagal diproses server.');
    }
    final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
    await _storage.saveMember(member);
    final tok = '${payload['sessionToken'] ?? ''}'.trim();
    if (tok.isNotEmpty) {
      await _storage.saveSessionToken(tok);
    }
    return member;
  }

  Future<Map<String, dynamic>> fetchWaVerifyConfig() =>
      _authService.fetchWaVerifyConfig();

  Future<Map<String, dynamic>> startWaRegisterVerification({
    required String phone,
    required String name,
    required String pin,
    String address = '',
    String addressNote = '',
    String email = '',
  }) =>
      _authService.startWaRegisterVerification(
        phone: phone,
        name: name,
        pin: pin,
        address: address,
        addressNote: addressNote,
        email: email,
      );

  Future<Map<String, dynamic>> startWaResetPinVerification({
    required String phone,
    required String newPin,
  }) =>
      _authService.startWaResetPinVerification(phone: phone, newPin: newPin);

  Future<Map<String, dynamic>> startWaChangePhoneVerification({
    required String currentPhone,
    required String newPhone,
    required String sessionToken,
  }) =>
      _authService.startWaChangePhoneVerification(
        currentPhone: currentPhone,
        newPhone: newPhone,
        sessionToken: sessionToken,
      );

  Future<Map<String, dynamic>> checkWaVerificationStatus({
    required String verificationId,
    required String pollSecret,
  }) =>
      _authService.checkWaVerificationStatus(
        verificationId: verificationId,
        pollSecret: pollSecret,
      );

  Future<MemberAccount> applyVerifiedMemberPayload(
    Map<String, dynamic> payload,
  ) async {
    final rawMember = payload['member'] ??
        (payload['portal'] is Map ? (payload['portal'] as Map)['member'] : null);
    if (rawMember is! Map) {
      throw const AuthFriendlyException('Data akun terverifikasi tidak lengkap.');
    }
    final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
    await _storage.saveMember(member);
    final tok = '${payload['sessionToken'] ?? ''}'.trim();
    if (tok.isNotEmpty) {
      await _storage.saveSessionToken(tok);
    }
    return member;
  }

  Future<void> sendEmailVerificationOtp(String email) =>
      _authService.sendEmailVerificationOtp(email);

  Future<MemberAccount> verifyEmailOtpAndLinkMember({
    required String phone,
    required String email,
    required String otpCode,
    required String sessionToken,
  }) async {
    final portal = await _authService.verifyEmailOtpAndLinkMember(
      phone: phone,
      email: email,
      otpCode: otpCode,
      sessionToken: sessionToken,
    );
    final rawMember = portal['member'];
    if (rawMember is! Map) {
      throw const AuthFriendlyException('Data akun tidak lengkap setelah verifikasi email.');
    }
    final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
    await _storage.saveMember(member);
    return member;
  }

  Future<GoogleAuthResult> signInWithGoogle() async {
    if (kIsWeb) {
      try {
        await _authService.signInWithGoogleBrowserFallback();
        return const GoogleAuthResult(cancelled: true);
      } catch (_) {
        return const GoogleAuthResult(
          fallbackNotice:
              'Gagal membuka login Google. Silakan coba lagi atau masuk dengan Nomor WA & PIN.',
        );
      }
    }
    try {
      final res = await _authService.signInWithGoogleNative();
      if (res == null) return const GoogleAuthResult(cancelled: true);
      final rawMember = res['member'];
      if (rawMember is Map) {
        final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
        await _storage.saveMember(member);
        final tok = '${res['sessionToken'] ?? ''}'.trim();
        if (tok.isNotEmpty) {
          await _storage.saveSessionToken(tok);
        }
        return GoogleAuthResult(member: member);
      }
      return const GoogleAuthResult(
        needsPhoneLink: true,
        fallbackNotice:
            'Akun Google terhubung, silakan lengkapi nomor WhatsApp Anda terlebih dahulu.',
      );
    } on AuthFriendlyException catch (e) {
      return GoogleAuthResult(fallbackNotice: e.message);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('sign_in_canceled') || msg.contains('canceled')) {
        return const GoogleAuthResult(cancelled: true);
      }
      return const GoogleAuthResult(
        fallbackNotice:
            'Login Google belum tersedia di perangkat ini. Silakan masuk dengan nomor WhatsApp & PIN 6 digit.',
      );
    }
  }

  Future<MemberAccount> linkGoogleMemberPhone({
    required String phone,
    String name = '',
    String address = '',
    String addressNote = '',
  }) async {
    final res = await _authService.syncGoogleMember(
      phone: phone.replaceAll(RegExp(r'\D'), ''),
      name: name.trim(),
      address: address.trim(),
      addressNote: addressNote.trim(),
    );
    final rawMember = res['member'];
    if (rawMember is! Map) {
      throw const AuthFriendlyException('Gagal menghubungkan nomor WhatsApp.');
    }
    final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
    await _storage.saveMember(member);
    final tok = '${res['sessionToken'] ?? ''}'.trim();
    if (tok.isNotEmpty) {
      await _storage.saveSessionToken(tok);
    }
    return member;
  }

  Future<Map<String, dynamic>> sendServerResetOtp(String identifier) =>
      _authService.sendServerResetOtp(identifier);

  Future<void> verifyServerResetOtpAndSetPin({
    required String challengeId,
    required String otpCode,
    required String newPin,
  }) =>
      _authService.verifyServerResetOtpAndSetPin(
        challengeId: challengeId,
        otpCode: otpCode,
        newPin: newPin,
      );

  Future<Map<String, dynamic>> lookupRecoveryEmail(String identifier) {
    return _authService.lookupRecoveryEmail(identifier);
  }

  Future<void> sendResetPinOtpEmail(String email) {
    return _authService.sendResetPinOtpEmail(email);
  }

  Future<void> verifyOtpAndResetPin({
    required String email,
    required String otpCode,
    required String newPin,
  }) {
    return _authService.verifyOtpAndResetPin(
      email: email,
      otpCode: otpCode,
      newPin: newPin,
    );
  }

  Future<List<CatalogProduct>> fetchCatalogPreview({int limit = 24}) async {
    final rows = await _authService.fetchPublicProducts(limit: limit);
    return rows.map(CatalogProduct.fromMap).toList(growable: false);
  }

  Future<void> saveThemeMode(String mode) => _storage.saveThemeMode(mode);

  Future<String?> readThemeMode() => _storage.readThemeMode();
}
