import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../view_models/auth_view_model.dart';
import 'forgot_pin_sheet.dart';
import 'wa_verify_sheet.dart';

/// Layar Masuk & Daftar Member NutriFresh v2.6.17:
/// - **Animasi gelombang latar terisolasi penuh di `RepaintBoundary`** — TIDAK PERNAH
///   me-rebuild form atau `TextField` tiap frame sehingga keyboard Android/HyperOS selalu
///   naik instan tanpa lag atau macet!
/// - **Segmented Tab `Masuk | Daftar Member`** jelas di atas kartu (1 ketuk pindah).
/// - **Form Daftar ringkas 3 data inti** (Nama, Nomor WA Aktif, Buat PIN 6 Digit + Ulangi PIN)
///   dengan label jelas di atas setiap kotak input (SlavaUX Ep. 15 & 19).
/// - **Dukung `canPopBack` & `onFallbackWa`** saat dipanggil dari Checkout/Parsel agar
///   tombol Back kembali mulus ke Katalog (tidak menutup aplikasi) & keranjang tetap utuh!
class AuthShellView extends StatefulWidget {
  const AuthShellView({
    super.key,
    required this.viewModel,
    required this.onAuthenticated,
    required this.onToggleTheme,
    this.initialMode,
    this.canPopBack = false,
    this.contextTitle,
    this.contextBanner,
    this.fallbackWaLabel,
    this.onFallbackWa,
  });

  final AuthViewModel viewModel;
  final VoidCallback onAuthenticated;
  final VoidCallback onToggleTheme;
  final AuthMode? initialMode;
  final bool canPopBack;
  final String? contextTitle;
  final String? contextBanner;
  final String? fallbackWaLabel;
  final VoidCallback? onFallbackWa;

  @override
  State<AuthShellView> createState() => _AuthShellViewState();
}

class _AuthShellViewState extends State<AuthShellView>
    with TickerProviderStateMixin {
  static final List<TextInputFormatter> _digitsOnly = <TextInputFormatter>[
    FilteringTextInputFormatter.digitsOnly,
  ];
  static final List<TextInputFormatter> _pinFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(6),
  ];

  late final AnimationController _ambientWave;

  final _loginPhoneCtrl = TextEditingController();
  final _loginPinCtrl = TextEditingController();
  final _loginPinBoxCtrl = NfPinBoxController();

  final _regNameCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  final _regPinCtrl = TextEditingController();
  final _regPinConfirmCtrl = TextEditingController();

  final _loginPhoneFocus = FocusNode();
  final _regNameFocus = FocusNode();
  final _regPhoneFocus = FocusNode();
  final _regPinFocus = FocusNode();
  final _regPinConfirmFocus = FocusNode();

  bool _hideLoginPin = true;
  bool _hideRegPin = true;
  bool _showSuccessVortex = false;
  String _successLabel = 'Selamat Datang!';

  @override
  void initState() {
    super.initState();
    if (widget.initialMode != null) {
      widget.viewModel.setMode(widget.initialMode!);
    }
    _ambientWave = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    if (!NfMotion.reducedMotion) {
      _ambientWave.repeat();
    }
    _regPinCtrl.addListener(_onPinTextChanged);
    _regPinConfirmCtrl.addListener(_onPinTextChanged);
    widget.viewModel.refreshWaVerifyConfig();
  }

  void _onPinTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _regPinCtrl.removeListener(_onPinTextChanged);
    _regPinConfirmCtrl.removeListener(_onPinTextChanged);
    _ambientWave.dispose();
    _loginPhoneCtrl.dispose();
    _loginPinCtrl.dispose();
    _loginPinBoxCtrl.dispose();
    _regNameCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regPinCtrl.dispose();
    _regPinConfirmCtrl.dispose();
    _loginPhoneFocus.dispose();
    _regNameFocus.dispose();
    _regPhoneFocus.dispose();
    _regPinFocus.dispose();
    _regPinConfirmFocus.dispose();
    super.dispose();
  }

  void _switchMode(AuthMode target) {
    if (widget.viewModel.mode == target) return;
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    widget.viewModel.setMode(target);
  }

  void _playSuccessAndEnter(String label) {
    NfMotion.success();
    if (NfMotion.reducedMotion || widget.canPopBack) {
      widget.onAuthenticated();
      return;
    }
    setState(() {
      _successLabel = label;
      _showSuccessVortex = true;
    });
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    final ok = await widget.viewModel.login(
      phone: _loginPhoneCtrl.text,
      pin: _loginPinCtrl.text,
    );
    if (!mounted) return;
    if (ok) {
      final firstName = (widget.viewModel.member?.name ?? '').trim();
      _playSuccessAndEnter(
        firstName.isNotEmpty ? 'Halo, $firstName!' : 'Selamat Datang!',
      );
    } else {
      _loginPinBoxCtrl.triggerErrorShake(clearAfter: true);
      final err = (widget.viewModel.errorMessage ?? '').toLowerCase();
      if (err.contains('belum punya pin') || err.contains('no_pin_set')) {
        _regPhoneCtrl.text = _loginPhoneCtrl.text.trim();
        _switchMode(AuthMode.register);
        NfToast.show(
          context,
          'Nomor terdaftar tanpa PIN. Buat PIN baru di sini agar poin lama terbawa!',
        );
      }
    }
  }

  Future<void> _submitRegister() async {
    FocusScope.of(context).unfocus();
    final waStart = await widget.viewModel.startWaRegister(
      name: _regNameCtrl.text,
      phone: _regPhoneCtrl.text,
      pin: _regPinCtrl.text,
      confirmPin: _regPinConfirmCtrl.text,
      email: '',
      address: '',
      addressNote: '',
    );
    if (!mounted) return;

    if (waStart != null && waStart['ok'] == true) {
      final verified = await WaVerifySheet.show(
        context,
        viewModel: widget.viewModel,
        verificationId: '${waStart['verification_id'] ?? ''}',
        pollSecret: '${waStart['poll_secret'] ?? ''}',
        code: '${waStart['code'] ?? ''}',
        waUrl: '${waStart['wa_url'] ?? ''}',
        phoneDisplay: _regPhoneCtrl.text.trim(),
        isResetPin: false,
        isExistingClaim: waStart['is_existing_claim'] == true,
        expiresInSec: (waStart['expires_in_sec'] is num)
            ? (waStart['expires_in_sec'] as num).round()
            : 600,
      );
      if (!mounted || verified == null) return;
      final done = await widget.viewModel.completeWaVerifiedSession(verified);
      if (!mounted) return;
      if (done) {
        _playSuccessAndEnter('Akun Member Siap!');
      } else {
        NfMotion.light();
      }
      return;
    }

    if (waStart != null && waStart['fallback_direct'] == true) {
      final ok = await widget.viewModel.register(
        name: _regNameCtrl.text,
        phone: _regPhoneCtrl.text,
        pin: _regPinCtrl.text,
        confirmPin: _regPinConfirmCtrl.text,
        email: '',
        address: '',
        addressNote: '',
      );
      if (!mounted) return;
      if (ok) {
        _playSuccessAndEnter('Akun Member Siap!');
      } else {
        NfMotion.light();
      }
      return;
    }

    NfMotion.light();
  }

  Future<void> _handleGoogle() async {
    FocusScope.of(context).unfocus();
    final result = await widget.viewModel.startGoogleSignIn();
    if (!mounted || result.cancelled) return;
    if (result.member != null) {
      final firstName = result.member!.name.trim();
      _playSuccessAndEnter(
        firstName.isNotEmpty ? 'Halo, $firstName!' : 'Selamat Datang!',
      );
      return;
    }
    if (result.needsPhoneLink) {
      await _showLinkGooglePhoneSheet();
      return;
    }
    if (result.fallbackNotice != null && result.fallbackNotice!.isNotEmpty) {
      NfMotion.light();
      NfToast.show(context, result.fallbackNotice!, isError: true);
    }
  }

  /// Sheet ringkas (tanpa AlertDialog) saat akun Google baru belum tertaut ke nomor WhatsApp.
  Future<void> _showLinkGooglePhoneSheet() async {
    final phoneCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final linked = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? NfColors.surfaceDark : Colors.white,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: muted.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Hubungkan Nomor WhatsApp',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Akun Google sudah terhubung. Masukkan nomor WhatsApp aktif agar poin, alamat, & pesanan tersinkron otomatis.',
                      style: TextStyle(fontSize: 12.6, height: 1.4, color: muted),
                    ),
                    const SizedBox(height: 16),
                    _AuthBoxField(
                      label: 'Nomor WhatsApp Aktif *',
                      hint: 'Contoh: 0812xxxxxxxx',
                      icon: Icons.phone_android_rounded,
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      inputFormatters: _digitsOnly,
                    ),
                    const SizedBox(height: 12),
                    _AuthBoxField(
                      label: 'Nama Panggilan (Opsional)',
                      hint: 'Contoh: Ibu Sari',
                      icon: Icons.person_outline_rounded,
                      controller: nameCtrl,
                      textInputAction: TextInputAction.done,
                    ),
                    const SizedBox(height: 18),
                    NfPrimaryButton(
                      label: 'Simpan & Masuk',
                      height: 48,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text(
                          'Batal',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    final phone = phoneCtrl.text.trim();
    final name = nameCtrl.text.trim();
    phoneCtrl.dispose();
    nameCtrl.dispose();
    if (linked != true || !mounted) return;
    final ok = await widget.viewModel.linkGooglePhone(
      phone: phone,
      name: name,
    );
    if (!mounted) return;
    if (ok) {
      _playSuccessAndEnter('Akun Terhubung!');
    } else if (widget.viewModel.errorMessage != null) {
      NfMotion.light();
      NfToast.show(context, widget.viewModel.errorMessage!, isError: true);
    }
  }

  Future<void> _handleGuestOrBack() async {
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    if (widget.canPopBack && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
      return;
    }
    await widget.viewModel.continueAsGuest();
    if (!mounted) return;
    widget.onAuthenticated();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? NfColors.surfaceDark : NfColors.surfaceLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: isDark ? NfColors.obsidian : NfColors.forest,
        resizeToAvoidBottomInset: true,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Latar gelombang HANYA di area atas & TERISOLASI di RepaintBoundary
            //    (form & TextField di bawah TIDAK ikut ter-rebuild tiap frame!)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 240,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _ambientWave,
                  builder: (_, __) => Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: NfOrganicWavePainter(
                          phase: _ambientWave.value,
                          modeProgress:
                              widget.viewModel.mode == AuthMode.register
                                  ? 1.0
                                  : 0.0,
                          isDark: isDark,
                        ),
                      ),
                      IgnorePointer(
                        child: CustomPaint(
                          painter: NfBotanicalLineArtPainter(
                            phase: _ambientWave.value,
                            opacity: isDark ? 0.12 : 0.16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 2. Layout utama: Header Ringkas + Kartu Form Stabil (zero frame-rebuilds!)
            ListenableBuilder(
              listenable: widget.viewModel,
              builder: (context, _) {
                final isRegister = widget.viewModel.mode == AuthMode.register;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header botani ringkas agar form & tombol utama selalu terlihat jelas
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (widget.canPopBack)
                                  NfPressScale(
                                    onTap: _handleGuestOrBack,
                                    child: NfGlassSurface(
                                      blur: 14,
                                      borderRadius: BorderRadius.circular(99),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                        vertical: 7,
                                      ),
                                      tintColor:
                                          Colors.white.withValues(alpha: 0.18),
                                      borderColor:
                                          Colors.white.withValues(alpha: 0.30),
                                      shadowOpacity: 0,
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.arrow_back_rounded,
                                            color: Colors.white,
                                            size: 16,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Kembali',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  Row(
                                    children: [
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        padding: const EdgeInsets.all(4),
                                        child: Image.asset(
                                          'assets/images/logo.png',
                                          fit: BoxFit.contain,
                                          filterQuality: FilterQuality.medium,
                                          isAntiAlias: true,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      const Text(
                                        'NutriFresh',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                const Spacer(),
                                NfPressScale(
                                  onTap: () {
                                    NfMotion.tap();
                                    widget.onToggleTheme();
                                  },
                                  child: NfGlassSurface(
                                    blur: 14,
                                    borderRadius: BorderRadius.circular(99),
                                    padding: const EdgeInsets.all(8),
                                    tintColor:
                                        Colors.white.withValues(alpha: 0.16),
                                    borderColor:
                                        Colors.white.withValues(alpha: 0.28),
                                    shadowOpacity: 0,
                                    child: Icon(
                                      isDark
                                          ? Icons.light_mode_rounded
                                          : Icons.dark_mode_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              widget.contextTitle ??
                                  (isRegister
                                      ? 'Daftar Member Gratis'
                                      : 'Masuk Akun Member'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                                height: 1.12,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isRegister
                                  ? 'Cukup 3 langkah cepat — kumpulkan poin & lacak pesanan live.'
                                  : 'Masuk dengan nomor WhatsApp & PIN 6 digit Anda.',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 12.6,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Kartu Form Utama (Expanded + SingleChildScrollView stabil untuk IME!)
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                        ),
                        child: SafeArea(
                          top: false,
                          child: SingleChildScrollView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Switcher Segmented Tab jelas: Masuk | Daftar Member
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? NfColors.elevatedDark
                                        : const Color(0xFFEEF3EF),
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _AuthTabPill(
                                          label: 'Masuk',
                                          selected: !isRegister,
                                          isDark: isDark,
                                          onTap: () =>
                                              _switchMode(AuthMode.login),
                                        ),
                                      ),
                                      Expanded(
                                        child: _AuthTabPill(
                                          label: 'Daftar Member',
                                          selected: isRegister,
                                          isDark: isDark,
                                          onTap: () =>
                                              _switchMode(AuthMode.register),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Banner kontekstual (mis. estimasi +XX Poin dari keranjang!)
                                if (widget.contextBanner != null &&
                                    widget.contextBanner!.trim().isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? NfColors.emerald
                                              .withValues(alpha: 0.16)
                                          : const Color(0xFFECFDF5),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: NfColors.emerald
                                            .withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Icon(
                                          Icons.stars_rounded,
                                          size: 19,
                                          color: NfColors.emerald,
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            widget.contextBanner!,
                                            style: TextStyle(
                                              fontSize: 12.2,
                                              fontWeight: FontWeight.w700,
                                              height: 1.38,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF065F46),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],

                                const SizedBox(height: 18),

                                // Form Masuk / Daftar (tanpa AnimatedSwitcher yang menghancurkan fokus!)
                                if (isRegister)
                                  _buildRegisterForm(isDark)
                                else
                                  _buildLoginForm(isDark),

                                if (widget.viewModel.errorMessage != null) ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          NfColors.danger.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: NfColors.danger
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Icon(
                                          Icons.error_outline_rounded,
                                          size: 17,
                                          color: NfColors.danger,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            widget.viewModel.errorMessage!,
                                            style: TextStyle(
                                              color: isDark
                                                  ? const Color(0xFFFF9E9E)
                                                  : NfColors.danger,
                                              fontSize: 12.4,
                                              fontWeight: FontWeight.w600,
                                              height: 1.35,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],

                                const SizedBox(height: 20),

                                // Tombol Utama Filled (1 tombol utama tegas — SlavaUX Ep. 19)
                                NfPrimaryButton(
                                  label: isRegister
                                      ? (widget.viewModel.waVerifyEnabled
                                          ? 'Daftar & Verifikasi WA'
                                          : 'Buat Akun Member')
                                      : 'Masuk',
                                  height: 50,
                                  isLoading: widget.viewModel.isLoading,
                                  onPressed: isRegister
                                      ? _submitRegister
                                      : _submitLogin,
                                ),

                                const SizedBox(height: 18),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Divider(
                                        color: isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      child: Text(
                                        'atau cara cepat 1 ketuk',
                                        style: TextStyle(
                                          fontSize: 11.8,
                                          color: muted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Divider(
                                        color: isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),

                                // Tombol Sekunder Outlined seukuran: Google 1-Tap
                                SizedBox(
                                  height: 48,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isDark
                                          ? Colors.white
                                          : NfColors.inkLight,
                                      side: BorderSide(
                                        color: isDark
                                            ? NfColors.hairlineDark
                                            : const Color(0xFFCBD5E1),
                                        width: 1.2,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                    onPressed: widget.viewModel.isGoogleLoading
                                        ? null
                                        : _handleGoogle,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (widget.viewModel.isGoogleLoading)
                                          const NfFruitMorphLoader(
                                            size: 18,
                                            strokeWidth: 1.9,
                                            color: Color(0xFFEA4335),
                                          )
                                        else
                                          const Icon(
                                            Icons.g_mobiledata_rounded,
                                            size: 26,
                                            color: Color(0xFFEA4335),
                                          ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            widget.viewModel.isGoogleLoading
                                                ? 'Menghubungkan Google...'
                                                : 'Lanjutkan dengan Google',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Opsi cadangan pesan lewat WA Toko (khusus saat dari Checkout/Parsel)
                                if (widget.onFallbackWa != null) ...[
                                  const SizedBox(height: 12),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: isDark
                                          ? NfColors.mint
                                          : NfColors.pine,
                                      minimumSize: const Size.fromHeight(42),
                                    ),
                                    onPressed: widget.onFallbackWa,
                                    icon: const Icon(
                                      Icons.chat_outlined,
                                      size: 17,
                                    ),
                                    label: Text(
                                      widget.fallbackWaLabel ??
                                          'Atau Pesan via WhatsApp Toko',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ] else if (!widget.canPopBack) ...[
                                  const SizedBox(height: 12),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: muted,
                                      minimumSize: const Size.fromHeight(42),
                                    ),
                                    onPressed: _handleGuestOrBack,
                                    icon: const Icon(
                                      Icons.storefront_outlined,
                                      size: 17,
                                    ),
                                    label: const Text(
                                      'Lihat Katalog Tanpa Masuk',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

            if (_showSuccessVortex)
              Positioned.fill(
                child: NfSuccessVortexOverlay(
                  label: _successLabel,
                  onComplete: widget.onAuthenticated,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoginForm(bool isDark) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Column(
      key: const ValueKey('form_login'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AuthBoxField(
          label: 'Nomor WhatsApp',
          hint: 'Contoh: 0812xxxxxxxx',
          icon: Icons.phone_android_rounded,
          controller: _loginPhoneCtrl,
          focusNode: _loginPhoneFocus,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.telephoneNumber],
          inputFormatters: _digitsOnly,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Icon(Icons.lock_outline_rounded, size: 15, color: muted),
            const SizedBox(width: 6),
            Text(
              'PIN 6 Digit',
              style: TextStyle(
                fontSize: 12.4,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white.withValues(alpha: 0.90) : NfColors.inkLight,
              ),
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                NfMotion.tap();
                setState(() => _hideLoginPin = !_hideLoginPin);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _hideLoginPin
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 15,
                      color: isDark ? NfColors.mint : NfColors.emerald,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _hideLoginPin ? 'Lihat' : 'Sembunyikan',
                      style: TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w700,
                        color: isDark ? NfColors.mint : NfColors.emerald,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        NfPinOtpBoxes(
          controller: _loginPinCtrl,
          boxController: _loginPinBoxCtrl,
          length: 6,
          obscureText: _hideLoginPin,
          accentColor: isDark ? NfColors.mint : NfColors.emerald,
          onCompleted: (_) {
            if (_loginPhoneCtrl.text.trim().length >= 9 &&
                !widget.viewModel.isLoading) {
              _submitLogin();
            }
          },
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () async {
              final autoLoggedIn = await ForgotPinSheet.show(
                context,
                viewModel: widget.viewModel,
                initialPhone: _loginPhoneCtrl.text.trim(),
              );
              if (mounted && autoLoggedIn == true) {
                _playSuccessAndEnter('PIN Baru Aktif!');
              }
            },
            style: TextButton.styleFrom(
              foregroundColor: isDark ? NfColors.mint : NfColors.pine,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Lupa PIN?',
              style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  /// Form Daftar ringkas 3 data inti: Nama, Nomor WA Aktif, dan PIN 6 Digit.
  /// (Alamat diambil otomatis lewat Peta saat belanja; Email bisa dilengkapi nanti di profil).
  Widget _buildRegisterForm(bool isDark) {
    final pin1 = _regPinCtrl.text;
    final pin2 = _regPinConfirmCtrl.text;
    final pinReady = pin1.length == 6 && pin2.isNotEmpty;
    final pinMatch = pin1 == pin2;

    return Column(
      key: const ValueKey('form_register'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AuthBoxField(
          label: '1. Nama Panggilan / Lengkap',
          hint: 'Contoh: Ibu Sari',
          icon: Icons.person_outline_rounded,
          controller: _regNameCtrl,
          focusNode: _regNameFocus,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          onSubmitted: (_) => _regPhoneFocus.requestFocus(),
        ),
        const SizedBox(height: 14),
        _AuthBoxField(
          label: '2. Nomor WhatsApp Aktif',
          hint: 'Contoh: 0812xxxxxxxx',
          helper: 'Dipakai untuk verifikasi WA & kumpulkan poin tiap belanja',
          icon: Icons.phone_android_rounded,
          controller: _regPhoneCtrl,
          focusNode: _regPhoneFocus,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.telephoneNumber],
          inputFormatters: _digitsOnly,
          onSubmitted: (_) => _regPinFocus.requestFocus(),
        ),
        const SizedBox(height: 14),
        _AuthBoxField(
          label: '3. Buat PIN 6 Digit',
          hint: '6 angka rahasia untuk masuk akun',
          icon: Icons.lock_outline_rounded,
          controller: _regPinCtrl,
          focusNode: _regPinFocus,
          keyboardType: TextInputType.number,
          obscureText: _hideRegPin,
          maxLength: 6,
          textInputAction: TextInputAction.next,
          inputFormatters: _pinFormatters,
          onSubmitted: (_) => _regPinConfirmFocus.requestFocus(),
          trailingAction: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              NfMotion.tap();
              setState(() => _hideRegPin = !_hideRegPin);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _hideRegPin
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 15,
                    color: isDark ? NfColors.mint : NfColors.emerald,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _hideRegPin ? 'Lihat' : 'Sembunyikan',
                    style: TextStyle(
                      fontSize: 11.4,
                      fontWeight: FontWeight.w700,
                      color: isDark ? NfColors.mint : NfColors.emerald,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _AuthBoxField(
          label: 'Ulangi PIN 6 Digit',
          hint: 'Ketik ulang 6 angka PIN yang sama',
          helper: pinReady
              ? (pinMatch ? '✓ PIN cocok' : 'PIN belum sama — periksa kembali')
              : null,
          helperColor: pinReady
              ? (pinMatch ? NfColors.emerald : NfColors.danger)
              : null,
          icon: Icons.verified_user_outlined,
          controller: _regPinConfirmCtrl,
          focusNode: _regPinConfirmFocus,
          keyboardType: TextInputType.number,
          obscureText: _hideRegPin,
          maxLength: 6,
          textInputAction: TextInputAction.done,
          inputFormatters: _pinFormatters,
          onSubmitted: (_) => _submitRegister(),
        ),
      ],
    );
  }
}

class _AuthTabPill extends StatelessWidget {
  const _AuthTabPill({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.fast,
        curve: NfMotion.glide,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? NfColors.surfaceDark : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.4,
            fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
            color: selected
                ? (isDark ? NfColors.mint : NfColors.forest)
                : (isDark ? NfColors.mutedDark : NfColors.mutedLight),
          ),
        ),
      ),
    );
  }
}

/// Kotak input jelas ber-label di luar atas (SlavaUX Ep. 15) — 100% stabil untuk keyboard Android/iOS.
class _AuthBoxField extends StatelessWidget {
  const _AuthBoxField({
    required this.label,
    required this.hint,
    required this.icon,
    required this.controller,
    this.focusNode,
    this.helper,
    this.helperColor,
    this.trailingAction,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.maxLength,
    this.inputFormatters,
    this.autofillHints,
    this.onSubmitted,
  });

  final String label;
  final String hint;
  final IconData icon;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? helper;
  final Color? helperColor;
  final Widget? trailingAction;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final activeColor = isDark ? NfColors.mint : NfColors.forest;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.4,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.90)
                      : NfColors.inkLight,
                ),
              ),
            ),
            if (trailingAction != null) trailingAction!,
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          obscureText: obscureText,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          autofillHints: autofillHints,
          onSubmitted: onSubmitted,
          cursorColor: activeColor,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: hint,
            hintStyle: TextStyle(
              color: muted.withValues(alpha: 0.78),
              fontSize: 13.8,
              fontWeight: FontWeight.w500,
            ),
            prefixIcon: Icon(icon, size: 19, color: muted),
            filled: true,
            fillColor: isDark ? NfColors.elevatedDark : const Color(0xFFF6F8F5),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                width: 1.1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: activeColor,
                width: 1.8,
              ),
            ),
          ),
        ),
        if (helper != null && helper!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              helper!,
              style: TextStyle(
                fontSize: 11.2,
                fontWeight: FontWeight.w600,
                color: helperColor ?? muted,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
