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

  bool get isAuthenticatedOrGuest => _member != null || _isGuest;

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

  Future<bool> login({required String phone, required String pin}) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final cleanPin = pin.trim();
    if (cleanPhone.length < 9) {
      _setError('Masukkan nomor WhatsApp aktif yang valid.');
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
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final cleanPin = pin.trim();
    final cleanEmail = email.trim().toLowerCase();

    if (cleanName.length < 2) {
      _setError('Masukkan nama lengkap atau panggilan Anda.');
      return false;
    }
    if (cleanPhone.length < 9) {
      _setError('Masukkan nomor WhatsApp aktif yang valid.');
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

  Future<bool> linkGooglePhone({required String phone, String name = ''}) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.length < 9) {
      _setError('Masukkan nomor WhatsApp aktif yang valid.');
      return false;
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _member = await _repository.linkGoogleMemberPhone(
        phone: cleanPhone,
        name: name,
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
