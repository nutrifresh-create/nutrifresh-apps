import '../../domain/models/member_account.dart';
import '../services/session_storage_service.dart';
import '../services/supabase_auth_service.dart';

/// Hasil percobaan Login Google native agar UI tahu kapan user batal vs fallback ke browser.
class GoogleAuthResult {
  const GoogleAuthResult({
    this.member,
    this.cancelled = false,
    this.fallbackNotice,
  });

  final MemberAccount? member;
  final bool cancelled;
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

  Future<MemberAccount?> restoreSession() => _storage.readMember();

  Future<String> readSessionToken() => _storage.readSessionToken();

  Future<void> saveMemberCache(MemberAccount member) =>
      _storage.saveMember(member);

  Future<bool> isGuestMode() => _storage.isGuestMode();

  Future<void> enterGuestMode() => _storage.setGuestMode(true);

  Future<void> logout() => _storage.clearSession();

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
    String email = '',
  }) async {
    final payload = await _authService.registerMemberPin(
      phone: phone,
      name: name,
      pin: pin,
      address: address,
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

  /// Prioritas: Native Google Sign-In popup (tanpa Chrome).
  /// Jika SHA-1 untuk package ID sementara belum terdaftar di Google Cloud Console,
  /// otomatis mengembalikan pesan ramah (dan siap langsung aktif saat pindah ke ID resmi).
  Future<GoogleAuthResult> signInWithGoogle() async {
    try {
      final res = await _authService.signInWithGoogleNative();
      if (res == null) return const GoogleAuthResult(cancelled: true);
      final rawMember = res['member'];
      if (rawMember is Map) {
        final member = MemberAccount.fromMap(Map<String, dynamic>.from(rawMember));
        await _storage.saveMember(member);
        return GoogleAuthResult(member: member);
      }
      return const GoogleAuthResult(
        fallbackNotice:
            'Akun Google terhubung, silakan lengkapi nomor WhatsApp Anda di halaman Daftar.',
      );
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('sign_in_canceled')) {
        return const GoogleAuthResult(cancelled: true);
      }
      // Kemungkinan SHA-1 untuk package ID sementara id.my.nutrifresh.customer belum didaftarkan.
      return const GoogleAuthResult(
        fallbackNotice:
            'Popup Google native sudah siap, namun SHA-1 untuk ID uji id.my.nutrifresh.customer belum terdaftar di Google Cloud Console. Saat pindah ke ID resmi id.my.nutrifresh.app akan langsung aktif tanpa Chrome.',
      );
    }
  }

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
