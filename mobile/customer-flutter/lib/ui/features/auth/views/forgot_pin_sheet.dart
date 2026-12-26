import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../data/services/supabase_auth_service.dart';
import '../view_models/auth_view_model.dart';
import 'wa_verify_sheet.dart';

/// Bottom sheet kaca nyata untuk reset PIN 6 digit:
/// - **Utama: Via WhatsApp (Reverse WA Verification — gratis & otomatis 24 jam)**
/// - **Cadangan: Via Email OTP Supabase** (bila pelanggan ganti nomor WA / email sudah terdaftar)
class ForgotPinSheet extends StatefulWidget {
  const ForgotPinSheet({
    super.key,
    required this.viewModel,
    this.initialPhone = '',
  });

  final AuthViewModel viewModel;
  final String initialPhone;

  /// Mengembalikan `true` bila reset PIN via WA berhasil sekaligus langsung auto-login.
  static Future<bool?> show(
    BuildContext context, {
    required AuthViewModel viewModel,
    String initialPhone = '',
  }) {
    return NfMotion.showSmoothSheet<bool>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (_) => ForgotPinSheet(
        viewModel: viewModel,
        initialPhone: initialPhone,
      ),
    );
  }

  @override
  State<ForgotPinSheet> createState() => _ForgotPinSheetState();
}

class _ForgotPinSheetState extends State<ForgotPinSheet> {
  final _identifierCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _otpBoxCtrl = NfPinBoxController();
  final _newPinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();

  late String _method = widget.viewModel.waVerifyEnabled ? 'wa' : 'email';
  int _step = 0; // Khusus metode email: 0 = cari email/WA, 1 = verifikasi OTP & PIN baru
  NfVerifyState _verifyState = NfVerifyState.idle;
  String _recoveryEmail = '';
  String _challengeId = '';
  String _maskedEmail = '';
  String? _statusMsg;
  bool _isError = false;
  bool _busy = false;
  bool _hidePin = true;

  @override
  void initState() {
    super.initState();
    _identifierCtrl.text = widget.initialPhone;
    _syncWaConfig();
  }

  Future<void> _syncWaConfig() async {
    await widget.viewModel.refreshWaVerifyConfig();
    if (!mounted) return;
    if (widget.viewModel.waVerifyEnabled && _step == 0 && _statusMsg == null) {
      setState(() => _method = 'wa');
    }
  }

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _otpCtrl.dispose();
    _otpBoxCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _startWaReset() async {
    final phone = _identifierCtrl.text.trim();
    final pin1 = _newPinCtrl.text.trim();
    final pin2 = _confirmPinCtrl.text.trim();

    if (!SupabaseAuthService.isValidIndoPhone(phone)) {
      setState(() {
        _isError = true;
        _statusMsg =
            'Masukkan nomor WhatsApp terdaftar yang valid (contoh: 0812xxxxxxxx).';
      });
      return;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin1)) {
      setState(() {
        _isError = true;
        _statusMsg = 'PIN baru harus tepat 6 digit angka.';
      });
      return;
    }
    if (pin1 != pin2) {
      setState(() {
        _isError = true;
        _statusMsg = 'Konfirmasi PIN baru belum cocok.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _statusMsg = null;
      _isError = false;
    });

    try {
      final waStart = await widget.viewModel.startWaResetPin(
        phone: phone,
        newPin: pin1,
      );
      if (!mounted) return;

      if (waStart['fallback_direct'] == true) {
        setState(() {
          _isError = false;
          _method = 'email';
          _statusMsg =
              'Reset otomatis via WA belum diaktifkan toko. Gunakan tab Email OTP atau hubungi Admin WA di bawah.';
        });
        return;
      }

      final verified = await WaVerifySheet.show(
        context,
        viewModel: widget.viewModel,
        verificationId: '${waStart['verification_id'] ?? ''}',
        pollSecret: '${waStart['poll_secret'] ?? ''}',
        code: '${waStart['code'] ?? ''}',
        waUrl: '${waStart['wa_url'] ?? ''}',
        phoneDisplay: phone,
        isResetPin: true,
        expiresInSec: (waStart['expires_in_sec'] is num)
            ? (waStart['expires_in_sec'] as num).round()
            : 600,
      );
      if (!mounted || verified == null) return;

      final loggedIn = await widget.viewModel.completeWaVerifiedSession(verified);
      if (!mounted) return;
      Navigator.of(context).pop(loggedIn);
      if (!loggedIn) {
        NfToast.show(
          context,
          'PIN baru berhasil disimpan. Silakan masuk sekarang.',
          isSuccess: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _lookupAndSendEmail() async {
    final id = _identifierCtrl.text.trim();
    if (id.isEmpty) {
      setState(() {
        _isError = true;
        _statusMsg = 'Masukkan nomor WhatsApp atau email terdaftar.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _statusMsg = null;
      _isError = false;
    });

    try {
      try {
        final srv = await widget.viewModel.sendServerResetOtp(id);
        final cid = '${srv['challengeId'] ?? srv['challenge_id'] ?? ''}'.trim();
        final mEmail =
            '${srv['maskedEmail'] ?? srv['masked_email'] ?? id}'.trim();
        if (cid.isNotEmpty) {
          if (!mounted) return;
          NfMotion.success();
          setState(() {
            _challengeId = cid;
            _recoveryEmail = '';
            _maskedEmail = mEmail;
            _step = 1;
            _isError = false;
            _statusMsg = 'Kode OTP sudah dikirim ke $_maskedEmail.';
          });
          return;
        }
      } on AuthFriendlyException catch (e) {
        final low = e.message.toLowerCase();
        if (low.contains('tunggu') ||
            low.contains('terlalu sering') ||
            low.contains('belum') ||
            low.contains('tidak ditemukan') ||
            low.contains('rate')) {
          rethrow;
        }
      } catch (_) {}

      final lookup = await widget.viewModel.lookupRecoveryEmail(id);
      final found = lookup['found'] == true;
      final emailToUse = '${lookup['email'] ?? ''}'.trim().toLowerCase();
      final masked =
          '${lookup['masked_email'] ?? lookup['maskedEmail'] ?? emailToUse}'
              .trim();
      if (!found || !emailToUse.contains('@')) {
        if (!mounted) return;
        setState(() {
          _isError = true;
          _statusMsg =
              'Email pemulihan belum terhubung ke akun ini. Gunakan tab WhatsApp atau hubungi admin toko NutriFresh.';
        });
        return;
      }

      await widget.viewModel.sendResetOtp(emailToUse);
      if (!mounted) return;
      NfMotion.success();
      setState(() {
        _challengeId = '';
        _recoveryEmail = emailToUse;
        _maskedEmail = masked;
        _step = 1;
        _isError = false;
        _statusMsg = 'Kode OTP sudah dikirim ke $_maskedEmail.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyAndSaveEmail() async {
    final otp = _otpCtrl.text.trim();
    final pin1 = _newPinCtrl.text.trim();
    final pin2 = _confirmPinCtrl.text.trim();
    if (otp.length < 6) {
      _otpBoxCtrl.triggerErrorShake(clearAfter: false);
      setState(() {
        _isError = true;
        _statusMsg = 'Masukkan 6 digit kode OTP dari email Anda.';
      });
      return;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin1)) {
      setState(() {
        _isError = true;
        _statusMsg = 'PIN baru harus tepat 6 digit angka.';
      });
      return;
    }
    if (pin1 != pin2) {
      setState(() {
        _isError = true;
        _statusMsg = 'Konfirmasi PIN baru belum cocok.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _verifyState = NfVerifyState.checking;
      _statusMsg = null;
      _isError = false;
    });
    try {
      if (_challengeId.isNotEmpty) {
        await widget.viewModel.verifyServerResetOtpAndSetPin(
          challengeId: _challengeId,
          otpCode: otp,
          newPin: pin1,
        );
      } else {
        await widget.viewModel.confirmResetOtp(
          email: _recoveryEmail,
          otpCode: otp,
          newPin: pin1,
        );
      }
      if (!mounted) return;
      NfMotion.success();
      setState(() => _verifyState = NfVerifyState.verified);
      await Future<void>.delayed(
        NfMotion.d(const Duration(milliseconds: 820)),
      );
      if (!mounted) return;
      Navigator.of(context).pop(false);
      NfToast.show(
        context,
        'PIN baru berhasil disimpan. Silakan masuk sekarang.',
        isSuccess: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifyState = NfVerifyState.idle;
        _isError = true;
        _statusMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _otpBoxCtrl.triggerErrorShake(clearAfter: true);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _contactAdminWa() async {
    final id = _identifierCtrl.text.trim();
    final msg = Uri.encodeComponent(
      'Halo Admin NutriFresh, saya lupa PIN akun member saya'
      '${id.isNotEmpty ? ' ($id)' : ''}. Mohon bantuannya untuk reset PIN.',
    );
    await nfOpenExternalUrl(context, 'https://wa.me/6289508011241?text=$msg');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isWa = _method == 'wa';

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottomInset),
      child: NfGlassSurface(
        blur: 28,
        borderRadius: BorderRadius.circular(30),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
        tintColor: isDark
            ? NfColors.surfaceDark.withValues(alpha: 0.90)
            : Colors.white.withValues(alpha: 0.90),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isWa
                    ? 'Reset PIN via WhatsApp'
                    : (_step == 0
                        ? 'Lupa PIN 6 Digit?'
                        : 'Verifikasi OTP & PIN Baru'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                isWa
                    ? 'Buat PIN baru lalu kirim kode konfirmasi dari nomor WhatsApp Anda — langsung aktif dalam 1 detik.'
                    : (_step == 0
                        ? 'Kami akan mengirim kode OTP ke email pemulihan member Anda.'
                        : 'Masukkan kode OTP dari $_maskedEmail dan buat PIN baru.'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      fontSize: 13.2,
                    ),
              ),
              const SizedBox(height: 14),
              NfSlidingSegment(
                options: const ['wa', 'email'],
                labels: const ['WhatsApp (Cepat)', 'Email OTP'],
                selected: _method,
                height: 38,
                fontSize: 12,
                onSelect: (val) {
                  if (_busy) return;
                  NfMotion.tap();
                  setState(() {
                    _method = val;
                    _step = 0;
                    _statusMsg = null;
                    _isError = false;
                  });
                },
              ),
              const SizedBox(height: 16),
              if (isWa) ...[
                NfUnderlineField(
                  controller: _identifierCtrl,
                  label: 'Nomor WhatsApp Terdaftar',
                  icon: Icons.phone_android_rounded,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                NfUnderlineField(
                  controller: _newPinCtrl,
                  label: 'PIN Baru (6 Digit Angka)',
                  icon: Icons.lock_reset_rounded,
                  keyboardType: TextInputType.number,
                  obscureText: _hidePin,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.next,
                  suffix: IconButton(
                    onPressed: () => setState(() => _hidePin = !_hidePin),
                    icon: Icon(
                      _hidePin
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                NfUnderlineField(
                  controller: _confirmPinCtrl,
                  label: 'Ulangi PIN Baru',
                  icon: Icons.verified_user_outlined,
                  keyboardType: TextInputType.number,
                  obscureText: _hidePin,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _startWaReset(),
                ),
              ] else if (_step == 0) ...[
                NfUnderlineField(
                  controller: _identifierCtrl,
                  label: 'Nomor WhatsApp atau Email',
                  icon: Icons.mail_outline_rounded,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _lookupAndSendEmail(),
                ),
              ] else ...[
                NfVerificationMorph(
                  state: _verifyState,
                  checkingLabel: 'Memeriksa kode OTP...',
                  verifiedLabel: 'Terverifikasi! PIN disimpan',
                  accentColor: isDark ? NfColors.mint : NfColors.emerald,
                  idleChild: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kode OTP 6 Digit dari Email',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color:
                              isDark ? NfColors.mutedDark : NfColors.mutedLight,
                        ),
                      ),
                      const SizedBox(height: 8),
                      NfPinOtpBoxes(
                        controller: _otpCtrl,
                        boxController: _otpBoxCtrl,
                        length: 6,
                        obscureText: false,
                        accentColor: isDark ? NfColors.mint : NfColors.emerald,
                      ),
                      const SizedBox(height: 16),
                      NfUnderlineField(
                        controller: _newPinCtrl,
                        label: 'PIN Baru (6 Digit Angka)',
                        icon: Icons.lock_reset_rounded,
                        keyboardType: TextInputType.number,
                        obscureText: _hidePin,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textInputAction: TextInputAction.next,
                        suffix: IconButton(
                          onPressed: () =>
                              setState(() => _hidePin = !_hidePin),
                          icon: Icon(
                            _hidePin
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      NfUnderlineField(
                        controller: _confirmPinCtrl,
                        label: 'Ulangi PIN Baru',
                        icon: Icons.verified_user_outlined,
                        keyboardType: TextInputType.number,
                        obscureText: _hidePin,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _verifyAndSaveEmail(),
                      ),
                    ],
                  ),
                ),
              ],
              if (_statusMsg != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: (_isError ? NfColors.danger : NfColors.leaf)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _statusMsg!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _isError
                          ? (isDark ? const Color(0xFFFF9B9B) : NfColors.danger)
                          : (isDark ? NfColors.mint : NfColors.forest),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              NfPrimaryButton(
                label: isWa
                    ? 'Verifikasi Reset via WhatsApp'
                    : (_step == 0 ? 'Kirim Kode OTP' : 'Simpan PIN Baru'),
                isLoading: _busy,
                onPressed: isWa
                    ? _startWaReset
                    : (_step == 0
                        ? _lookupAndSendEmail
                        : _verifyAndSaveEmail),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!isWa && _step == 1)
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _step = 0),
                      child: const Text('Kirim Ulang OTP'),
                    ),
                  TextButton.icon(
                    onPressed: _contactAdminWa,
                    icon: const Icon(Icons.support_agent_rounded, size: 16),
                    label: const Text('Bantuan Admin (WA)'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
