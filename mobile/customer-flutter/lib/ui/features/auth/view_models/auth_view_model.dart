import 'package:flutter/foundation.dart';

import '../../../../data/repositories/member_repository.dart';
import '../../../../data/services/supabase_auth_service.dart';
import '../../../../domain/models/member_account.dart';

enum AuthMode { login, register }

/// ViewModel untuk Splash restore sesi, Login/Daftar WA+PIN, Google Sign-In native, dan Lupa PIN.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({required MemberRepository repository})
      : _repository = repository;

  final MemberRepository _repository;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  AuthMode _mode = AuthMode.login;
  AuthMode get mode => _mode;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isGoogleLoading = false;
  bool get isGoogleLoading => _isGoogleLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  MemberAccount? _member;
  MemberAccount? get member => _member;

  String _sessionToken = '';
  String get sessionToken => _sessionToken;

  bool _isGuest = false;
  bool get isGuest => _isGuest;

  bool _waVerifyEnabled = false;
  bool get waVerifyEnabled => _waVerifyEnabled;

  String _waVerifyBotPhone = '';
  String get waVerifyBotPhone => _waVerifyBotPhone;

  bool get isAuthenticatedOrGuest => _member != null || _isGuest;

  Future<void> refreshWaVerifyConfig() async {
    try {
      final cfg = await _repository.fetchWaVerifyConfig();
      final enabled = cfg['enabled'] == true;
      final bot = '${cfg['bot_phone'] ?? ''}'.trim();
      if (_waVerifyEnabled != enabled || _waVerifyBotPhone != bot) {
        _waVerifyEnabled = enabled;
        _waVerifyBotPhone = bot;
        notifyListeners();
      }
    } catch (_) {}
  }

  void setMode(AuthMode next) {
    if (_mode == next) return;
    _mode = next;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> restoreSession() async {
    _member = await _repository.restoreSession();
    _sessionToken = _member != null ? await _repository.readSessionToken() : '';
    _isGuest = _member == null && await _repository.isGuestMode();
    notifyListeners();
  }

  Future<void> updateMemberFromPortal(MemberAccount synced) async {
    _member = synced;
    await _repository.saveMemberCache(synced);
    notifyListeners();
  }

  Future<void> updateSessionToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) return;
    _sessionToken = clean;
    await _repository.saveSessionToken(clean);
    notifyListeners();
  }

  /// Setelah member mengubah PIN (yang menghanguskan sesi lama di server), login ulang diam-diam
  /// agar token sesi baru langsung aktif tanpa memaksa user keluar!
  Future<String> refreshSessionAfterPinChange({
    required String phone,
    required String newPin,
  }) async {
    try {
      final refreshed = await _repository.loginWithPin(
        phone: phone.replaceAll(RegExp(r'\D'), ''),
        pin: newPin.trim(),
      );
      _member = refreshed;
      _sessionToken = await _repository.readSessionToken();
      notifyListeners();
      return _sessionToken;
    } catch (_) {
      return '';
    }
  }

  Future<bool> login({required String phone, required String pin}) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final cleanPin = pin.trim();
    if (cleanPhone.length < 10) {
      _setError('Masukkan nomor WhatsApp aktif minimal 10 digit.');
      return false;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanPin)) {
      _setError('PIN harus tepat 6 digit angka.');
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _member = await _repository.loginWithPin(phone: cleanPhone, pin: cleanPin);
      _sessionToken = await _repository.readSessionToken();
      _isGuest = false;
      return true;
    } on AuthFriendlyException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = _formatUnexpected(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> register({
    required String name,
    required String phone,
    required String pin,
    required String confirmPin,
    String email = '',
    String address = '',
    String addressNote = '',
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final cleanPin = pin.trim();
    final cleanEmail = email.trim().toLowerCase();

    if (cleanName.length < 2) {
      _setError('Masukkan nama lengkap atau panggilan Anda.');
      return false;
    }
    if (!SupabaseAuthService.isValidIndoPhone(cleanPhone)) {
      _setError(
        'Nomor WhatsApp tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).',
      );
      return false;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanPin)) {
      _setError('PIN baru harus tepat 6 digit angka.');
      return false;
    }
    if (cleanPin != confirmPin.trim()) {
      _setError('Konfirmasi PIN belum cocok.');
      return false;
    }
    if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
      _setError('Format email pemulihan tidak valid.');
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _member = await _repository.registerWithPin(
        phone: cleanPhone,
        name: cleanName,
        pin: cleanPin,
        address: address.trim(),
        addressNote: addressNote.trim(),
        email: cleanEmail,
      );
      _sessionToken = await _repository.readSessionToken();
      _isGuest = false;
      return true;
    } on AuthFriendlyException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = _formatUnexpected(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> continueAsGuest() async {
    await _repository.enterGuestMode();
    _member = null;
    _isGuest = true;
    _errorMessage = null;
    notifyListeners();
  }

  Future<GoogleAuthResult> startGoogleSignIn() async {
    _isGoogleLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final result = await _repository.signInWithGoogle();
      if (result.member != null) {
        _member = result.member;
        _sessionToken = await _repository.readSessionToken();
        _isGuest = false;
      }
      return result;
    } finally {
      _isGoogleLoading = false;
      notifyListeners();
    }
  }

  Future<bool> linkGooglePhone({
    required String phone,
    String name = '',
    String address = '',
    String addressNote = '',
  }) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (!SupabaseAuthService.isValidIndoPhone(cleanPhone)) {
      _setError(
        'Nomor WhatsApp tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).',
      );
      return false;
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _member = await _repository.linkGoogleMemberPhone(
        phone: cleanPhone,
        name: name,
        address: address,
        addressNote: addressNote,
      );
      _sessionToken = await _repository.readSessionToken();
      _isGuest = false;
      return true;
    } catch (e) {
      _errorMessage = _formatUnexpected(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> startWaRegister({
    required String name,
    required String phone,
    required String pin,
    required String confirmPin,
    String email = '',
    String address = '',
    String addressNote = '',
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final cleanPin = pin.trim();
    final cleanEmail = email.trim().toLowerCase();

    if (cleanName.length < 2) {
      _setError('Masukkan nama lengkap atau panggilan Anda.');
      return null;
    }
    if (!SupabaseAuthService.isValidIndoPhone(cleanPhone)) {
      _setError(
        'Nomor WhatsApp tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).',
      );
      return null;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(cleanPin)) {
      _setError('PIN baru harus tepat 6 digit angka.');
      return null;
    }
    if (cleanPin != confirmPin.trim()) {
      _setError('Konfirmasi PIN belum cocok.');
      return null;
    }
    if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
      _setError('Format email pemulihan tidak valid.');
      return null;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _repository.startWaRegisterVerification(
        phone: cleanPhone,
        name: cleanName,
        pin: cleanPin,
        address: address,
        addressNote: addressNote,
        email: cleanEmail,
      );
    } on AuthFriendlyException catch (e) {
      _errorMessage = e.message;
      return null;
    } catch (e) {
      _errorMessage = _formatUnexpected(e);
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> startWaResetPin({
    required String phone,
    required String newPin,
  }) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (!SupabaseAuthService.isValidIndoPhone(cleanPhone)) {
      throw const AuthFriendlyException(
        'Nomor WhatsApp tidak valid. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).',
      );
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(newPin.trim())) {
      throw const AuthFriendlyException('PIN baru harus tepat 6 digit angka.');
    }
    return _repository.startWaResetPinVerification(
      phone: cleanPhone,
      newPin: newPin.trim(),
    );
  }

  Future<Map<String, dynamic>> startWaChangePhone({
    required String currentPhone,
    required String newPhone,
    String? sessionToken,
  }) async {
    final cleanNew = newPhone.replaceAll(RegExp(r'\D'), '');
    if (!SupabaseAuthService.isValidIndoPhone(cleanNew)) {
      throw const AuthFriendlyException(
        'Nomor WhatsApp baru tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).',
      );
    }
    final tok = (sessionToken ?? _sessionToken).trim();
    if (tok.isEmpty) {
      throw const AuthFriendlyException(
        'Sesi login belum aktif. Silakan masuk ulang terlebih dahulu.',
      );
    }
    return _repository.startWaChangePhoneVerification(
      currentPhone: currentPhone,
      newPhone: cleanNew,
      sessionToken: tok,
    );
  }

  Future<Map<String, dynamic>> checkWaVerificationStatus({
    required String verificationId,
    required String pollSecret,
  }) =>
      _repository.checkWaVerificationStatus(
        verificationId: verificationId,
        pollSecret: pollSecret,
      );

  Future<bool> completeWaVerifiedSession(Map<String, dynamic> payload) async {
    try {
      _member = await _repository.applyVerifiedMemberPayload(payload);
      _sessionToken = await _repository.readSessionToken();
      _isGuest = false;
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = _formatUnexpected(e);
      notifyListeners();
      return false;
    }
  }

  Future<void> sendEmailVerificationOtp(String email) =>
      _repository.sendEmailVerificationOtp(email);

  Future<MemberAccount> verifyEmailOtpAndLinkMember({
    required String phone,
    required String email,
    required String otpCode,
    String? sessionToken,
  }) async {
    final tok = (sessionToken ?? _sessionToken).trim();
    final updated = await _repository.verifyEmailOtpAndLinkMember(
      phone: phone,
      email: email,
      otpCode: otpCode,
      sessionToken: tok,
    );
    _member = updated;
    _isGuest = false;
    _errorMessage = null;
    notifyListeners();
    return updated;
  }

  Future<Map<String, dynamic>> sendServerResetOtp(String identifier) {
    return _repository.sendServerResetOtp(identifier);
  }

  Future<void> verifyServerResetOtpAndSetPin({
    required String challengeId,
    required String otpCode,
    required String newPin,
  }) {
    return _repository.verifyServerResetOtpAndSetPin(
      challengeId: challengeId,
      otpCode: otpCode,
      newPin: newPin,
    );
  }

  Future<void> logout() async {
    await _repository.logout();
    _member = null;
    _sessionToken = '';
    _isGuest = false;
    _mode = AuthMode.login;
    _errorMessage = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> lookupRecoveryEmail(String identifier) {
    return _repository.lookupRecoveryEmail(identifier);
  }

  Future<void> sendResetOtp(String email) {
    return _repository.sendResetPinOtpEmail(email);
  }

  Future<void> confirmResetOtp({
    required String email,
    required String otpCode,
    required String newPin,
  }) {
    return _repository.verifyOtpAndResetPin(
      email: email,
      otpCode: otpCode,
      newPin: newPin,
    );
  }

  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  String _formatUnexpected(Object e) {
    final s = e.toString();
    if (s.contains('SocketException') || s.contains('Failed host lookup')) {
      return 'Tidak ada koneksi internet. Cek jaringan Anda lalu coba lagi.';
    }
    return s.replaceFirst(RegExp(r'^Exception:\s*'), '');
  }
}
