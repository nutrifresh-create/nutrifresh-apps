import '../../domain/models/member_account.dart';
import '../services/session_storage_service.dart';
import '../services/supabase_auth_service.dart';

/// Repository tunggal untuk sesi Member & data katalog awal.
class MemberRepository {
  MemberRepository({
    required SupabaseAuthService authService,
    required SessionStorageService storage,
  })  : _authService = authService,
        _storage = storage;

  final SupabaseAuthService _authService;
  final SessionStorageService _storage;

  Future<MemberAccount?> restoreSession() => _storage.readMember();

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
    return member;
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

  Future<bool> signInWithGoogle() => _authService.signInWithGoogleOAuth();

  Future<List<CatalogProduct>> fetchCatalogPreview({int limit = 24}) async {
    final rows = await _authService.fetchPublicProducts(limit: limit);
    return rows.map(CatalogProduct.fromMap).toList(growable: false);
  }

  Future<void> saveThemeMode(String mode) => _storage.saveThemeMode(mode);

  Future<String?> readThemeMode() => _storage.readThemeMode();
}
