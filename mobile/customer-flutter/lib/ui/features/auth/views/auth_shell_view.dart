import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../view_models/auth_view_model.dart';
import 'forgot_pin_sheet.dart';
import 'wa_verify_sheet.dart';

/// Layar Masuk & Daftar NutriFresh bergaya `Duet`:
/// - Gelombang organik GPU berlapis yang bermorfing mulus antara mode Masuk & Daftar.
/// - Input underline minimalis, tombol aksi tunggal tegas, kaca nyata GPU pada aksi cepat.
/// - Mendukung login WA+PIN produksi, daftar baru, reset PIN OTP, Google OAuth, dan Tamu.
class AuthShellView extends StatefulWidget {
  const AuthShellView({
    super.key,
    required this.viewModel,
    required this.onAuthenticated,
    required this.onToggleTheme,
  });

  final AuthViewModel viewModel;
  final VoidCallback onAuthenticated;
  final VoidCallback onToggleTheme;

  @override
  State<AuthShellView> createState() => _AuthShellViewState();
}

class _AuthShellViewState extends State<AuthShellView>
    with TickerProviderStateMixin {
  late final AnimationController _ambientWave;
  late final AnimationController _modeAnim;
  late final AnimationController _entryAnim;
  late final CurvedAnimation _entryCurve;

  final _loginPhoneCtrl = TextEditingController();
  final _loginPinCtrl = TextEditingController();
  final _loginPinBoxCtrl = NfPinBoxController();

  final _regNameCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  final _regEmailCtrl = TextEditingController();
  final _regAddressCtrl = TextEditingController();
  final _regAddressNoteCtrl = TextEditingController();
  final _regPinCtrl = TextEditingController();
  final _regPinConfirmCtrl = TextEditingController();

  bool _hideLoginPin = true;
  bool _hideRegPin = true;
  bool _showSuccessVortex = false;
  String _successLabel = 'Selamat Datang!';

  @override
  void initState() {
    super.initState();
    _ambientWave = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    if (!NfMotion.reducedMotion) {
      _ambientWave.repeat();
    }

    _modeAnim = AnimationController(
      vsync: this,
      duration: NfMotion.d(NfMotion.waveMorph),
      value: widget.viewModel.mode == AuthMode.register ? 1.0 : 0.0,
    );

    _entryAnim = AnimationController(
      vsync: this,
      duration: NfMotion.d(const Duration(milliseconds: 780)),
    )..forward();
    _entryCurve = CurvedAnimation(parent: _entryAnim, curve: NfMotion.glide);
    widget.viewModel.refreshWaVerifyConfig();
  }

  @override
  void dispose() {
    _entryCurve.dispose();
    _ambientWave.dispose();
    _modeAnim.dispose();
    _entryAnim.dispose();
    _loginPhoneCtrl.dispose();
    _loginPinCtrl.dispose();
    _loginPinBoxCtrl.dispose();
    _regNameCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regEmailCtrl.dispose();
    _regAddressCtrl.dispose();
    _regAddressNoteCtrl.dispose();
    _regPinCtrl.dispose();
    _regPinConfirmCtrl.dispose();
    super.dispose();
  }

  void _switchMode(AuthMode target) {
    NfMotion.tap();
    widget.viewModel.setMode(target);
    if (target == AuthMode.register) {
      _modeAnim.animateTo(1.0, curve: NfMotion.glide);
    } else {
      _modeAnim.animateTo(0.0, curve: NfMotion.glide);
    }
  }

  void _playSuccessAndEnter(String label) {
    NfMotion.success();
    if (NfMotion.reducedMotion) {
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
      // Selaras Web: bila member lama kasir belum punya PIN, otomatis arahkan ke Daftar Baru + pre-fill nomor WA!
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
    // 1. Coba alur Reverse WhatsApp Verification (Meta Cloud API) bila aktif di server.
    final waStart = await widget.viewModel.startWaRegister(
      name: _regNameCtrl.text,
      phone: _regPhoneCtrl.text,
      pin: _regPinCtrl.text,
      confirmPin: _regPinConfirmCtrl.text,
      email: _regEmailCtrl.text,
      address: _regAddressCtrl.text,
      addressNote: _regAddressNoteCtrl.text,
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

    // 2. Jika Verifikasi WA belum dinyalakan di server (`fallback_direct`), lanjut pendaftaran standar.
    if (waStart != null && waStart['fallback_direct'] == true) {
      final ok = await widget.viewModel.register(
        name: _regNameCtrl.text,
        phone: _regPhoneCtrl.text,
        pin: _regPinCtrl.text,
        confirmPin: _regPinConfirmCtrl.text,
        email: _regEmailCtrl.text,
        address: _regAddressCtrl.text,
        addressNote: _regAddressNoteCtrl.text,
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
      await _showLinkGooglePhoneDialog();
      return;
    }
    if (result.fallbackNotice != null && result.fallbackNotice!.isNotEmpty) {
      NfMotion.light();
      NfToast.show(context, result.fallbackNotice!, isError: true);
    }
  }

  Future<void> _showLinkGooglePhoneDialog() async {
    final phoneCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final linked = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Hubungkan Nomor WhatsApp',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Akun Google sudah terhubung. Lengkapi nomor WhatsApp agar poin, alamat, & pesanan tersinkron otomatis.',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Nama Panggilan (opsional)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Nomor WhatsApp Aktif *',
                  hintText: '0812xxxxxxxx',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: addrCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Alamat Rumah (opsional)',
                  hintText: 'Jl. ... RT/RW ...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Patokan Alamat (opsional)',
                  hintText: 'Pagar hijau / dekat masjid',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Simpan & Masuk'),
          ),
        ],
      ),
    );
    final phone = phoneCtrl.text.trim();
    final name = nameCtrl.text.trim();
    final addr = addrCtrl.text.trim();
    final note = noteCtrl.text.trim();
    phoneCtrl.dispose();
    nameCtrl.dispose();
    addrCtrl.dispose();
    noteCtrl.dispose();
    if (linked != true || !mounted) return;
    final ok = await widget.viewModel.linkGooglePhone(
      phone: phone,
      name: name,
      address: addr,
      addressNote: note,
    );
    if (!mounted) return;
    if (ok) {
      _playSuccessAndEnter('Akun Terhubung!');
    } else if (widget.viewModel.errorMessage != null) {
      NfMotion.light();
      NfToast.show(context, widget.viewModel.errorMessage!, isError: true);
    }
  }

  Future<void> _handleGuest() async {
    NfMotion.tap();
    await widget.viewModel.continueAsGuest();
    if (!mounted) return;
    widget.onAuthenticated();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final surface = isDark ? NfColors.surfaceDark : NfColors.surfaceLight;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: isDark ? NfColors.obsidian : NfColors.forest,
        resizeToAvoidBottomInset: true,
        body: ListenableBuilder(
          listenable: Listenable.merge([
            widget.viewModel,
            _ambientWave,
            _modeAnim,
            _entryAnim,
          ]),
          builder: (context, _) {
            final m = _modeAnim.value;
            final entry = _entryCurve.value;
            final isRegister = widget.viewModel.mode == AuthMode.register;

            // Tinggi area hero gelombang menyesuaikan mode (lebih ringkas saat daftar agar form lega)
            final heroHeight = (size.height * (0.43 - 0.11 * m)).clamp(235.0, 390.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Latar gelombang organik berlapis ala `Duet`
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: heroHeight + 68,
                  child: CustomPaint(
                    painter: NfOrganicWavePainter(
                      phase: _ambientWave.value,
                      modeProgress: m,
                      isDark: isDark,
                    ),
                  ),
                ),

                // 1b. Opsi C: siluet garis daun & buah super halus transparan di atas gelombang
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: heroHeight + 48,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (entry * (1.0 - 0.25 * m)).clamp(0.0, 1.0),
                      child: CustomPaint(
                        painter: NfBotanicalLineArtPainter(
                          phase: _ambientWave.value,
                          opacity: isDark ? 0.13 : 0.17,
                        ),
                      ),
                    ),
                  ),
                ),

              // 2. Bar atas kaca (logo NutriFresh + tombol kembali + toggle tema)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    child: Row(
                      children: [
                        AnimatedSwitcher(
                          duration: NfMotion.medium,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(-0.15, 0),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          ),
                          child: isRegister
                              ? NfPressScale(
                                  key: const ValueKey('back_btn'),
                                  onTap: () => _switchMode(AuthMode.login),
                                  child: NfGlassSurface(
                                    blur: 14,
                                    borderRadius: BorderRadius.circular(99),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    tintColor: Colors.white.withValues(alpha: 0.16),
                                    borderColor: Colors.white.withValues(alpha: 0.28),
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
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : Row(
                                  key: const ValueKey('brand_badge'),
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      padding: const EdgeInsets.all(4),
                                      child: Image.asset(
                                        'assets/images/logo.png',
                                        fit: BoxFit.contain,
                                        filterQuality: FilterQuality.medium,
                                        isAntiAlias: true,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    const Text(
                                      'NutriFresh',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                  ],
                                ),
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
                            padding: const EdgeInsets.all(9),
                            tintColor: Colors.white.withValues(alpha: 0.16),
                            borderColor: Colors.white.withValues(alpha: 0.28),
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
                  ),
                ),
              ),

              // 3. Judul hero editorial penuh & lapang (Opsi C)
              Positioned(
                top: (heroHeight * (0.48 - 0.10 * m)).clamp(94.0, 198.0),
                left: 26,
                right: 26,
                child: Opacity(
                  opacity: entry,
                  child: Transform.translate(
                    offset: Offset(0, (1 - entry) * 20),
                    child: AnimatedSwitcher(
                      duration: NfMotion.medium,
                      switchInCurve: NfMotion.glide,
                      switchOutCurve: NfMotion.exit,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.14),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: isRegister
                          ? const Column(
                              key: ValueKey('title_reg'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Mulai\nBelanja Segar',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w700,
                                    height: 1.05,
                                    letterSpacing: -1.0,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              key: const ValueKey('title_login'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Selamat Datang',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w700,
                                    height: 1.08,
                                    letterSpacing: -0.9,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Buah pilihan segar langsung dari gerai NutriFresh',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.80),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),

              // 4. Kartu form putih/gelap bertepi lengkung lembut (naik halus dari bawah)
              Positioned.fill(
                top: heroHeight - 24,
                child: Transform.translate(
                  offset: Offset(0, (1 - entry) * 70),
                  child: ClipPath(
                    clipper: NfSheetWaveClipper(tilt: m),
                    child: Container(
                      color: surface,
                      padding: const EdgeInsets.only(top: 38),
                      child: SafeArea(
                        top: false,
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(26, 14, 26, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AnimatedSwitcher(
                                duration: NfMotion.medium,
                                switchInCurve: NfMotion.glide,
                                switchOutCurve: NfMotion.exit,
                                transitionBuilder: (child, anim) => FadeTransition(
                                  opacity: anim,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.05),
                                      end: Offset.zero,
                                    ).animate(anim),
                                    child: child,
                                  ),
                                ),
                                child: isRegister
                                    ? _buildRegisterForm(isDark)
                                    : _buildLoginForm(isDark),
                              ),

                              if (widget.viewModel.errorMessage != null) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NfColors.danger.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Text(
                                    widget.viewModel.errorMessage!,
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFFFF9E9E)
                                          : NfColors.danger,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],

                              const SizedBox(height: 22),
                              NfPrimaryButton(
                                label: isRegister ? 'Buat Akun Member' : 'Masuk',
                                isLoading: widget.viewModel.isLoading,
                                onPressed:
                                    isRegister ? _submitRegister : _submitLogin,
                              ),

                              const SizedBox(height: 22),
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
                                      'atau lanjut dengan',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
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
                              const SizedBox(height: 16),

                              // Aksi cepat berlapis kaca: Google & Jelajahi sebagai Tamu
                              Row(
                                children: [
                                  Expanded(
                                    child: NfPressScale(
                                      onTap: widget.viewModel.isGoogleLoading
                                          ? null
                                          : _handleGoogle,
                                      child: NfGlassSurface(
                                        blur: 14,
                                        borderRadius: BorderRadius.circular(16),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 13,
                                          horizontal: 10,
                                        ),
                                        tintColor: isDark
                                            ? Colors.white.withValues(alpha: 0.06)
                                            : NfColors.ivory.withValues(alpha: 0.85),
                                        borderColor: isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight,
                                        shadowOpacity: 0.03,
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
                                                size: 24,
                                                color: Color(0xFFEA4335),
                                              ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                widget.viewModel.isGoogleLoading
                                                    ? 'Membuka...'
                                                    : 'Google',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: NfPressScale(
                                      onTap: _handleGuest,
                                      child: NfGlassSurface(
                                        blur: 14,
                                        borderRadius: BorderRadius.circular(16),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                          horizontal: 10,
                                        ),
                                        tintColor: isDark
                                            ? Colors.white.withValues(alpha: 0.06)
                                            : NfColors.limeMist
                                                .withValues(alpha: 0.45),
                                        borderColor: isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.mint
                                                .withValues(alpha: 0.65),
                                        shadowOpacity: 0.03,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.storefront_rounded,
                                              size: 18,
                                              color: isDark
                                                  ? NfColors.mint
                                                  : NfColors.forest,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                'Lihat Katalog',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? NfColors.mint
                                                      : NfColors.forest,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 22),
                              Center(
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      isRegister
                                          ? 'Sudah punya akun? '
                                          : 'Belum jadi member? ',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _switchMode(
                                        isRegister
                                            ? AuthMode.login
                                            : AuthMode.register,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                          horizontal: 2,
                                        ),
                                        child: Text(
                                          isRegister ? 'Masuk' : 'Daftar baru',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: isDark
                                                ? NfColors.mint
                                                : NfColors.pine,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_showSuccessVortex)
                Positioned.fill(
                  child: NfSuccessVortexOverlay(
                    label: _successLabel,
                    onComplete: widget.onAuthenticated,
                  ),
                ),
            ],
          );
        },
      ),
      ),
    );
  }

  Widget _buildLoginForm(bool isDark) {
    return Column(
      key: const ValueKey('form_login'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NfStaggeredEntrance(
          index: 0,
          child: NfUnderlineField(
            controller: _loginPhoneCtrl,
            label: 'Nomor WhatsApp',
            icon: Icons.phone_android_rounded,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.telephoneNumber],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ),
        const SizedBox(height: 18),
        NfStaggeredEntrance(
          index: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'PIN 6 Digit',
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w700,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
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
                              fontSize: 11.2,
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
            ],
          ),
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
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRegisterForm(bool isDark) {
    return Column(
      key: const ValueKey('form_register'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NfStaggeredEntrance(
          index: 0,
          child: NfUnderlineField(
            controller: _regNameCtrl,
            label: 'Nama Lengkap / Panggilan',
            icon: Icons.person_outline_rounded,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 1,
          child: NfUnderlineField(
            controller: _regPhoneCtrl,
            label: 'Nomor WhatsApp Aktif',
            icon: Icons.phone_android_rounded,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 2,
          child: NfUnderlineField(
            controller: _regEmailCtrl,
            label: 'Email Pemulihan (Opsional)',
            icon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 3,
          child: NfUnderlineField(
            controller: _regAddressCtrl,
            label: 'Alamat Rumah (Opsional)',
            icon: Icons.home_outlined,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 4,
          child: NfUnderlineField(
            controller: _regAddressNoteCtrl,
            label: 'Patokan Alamat (Opsional)',
            icon: Icons.signpost_outlined,
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 5,
          child: NfUnderlineField(
            controller: _regPinCtrl,
            label: 'Buat PIN 6 Digit',
            icon: Icons.lock_outline_rounded,
            keyboardType: TextInputType.number,
            obscureText: _hideRegPin,
            maxLength: 6,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            suffix: IconButton(
              onPressed: () => setState(() => _hideRegPin = !_hideRegPin),
              icon: Icon(
                _hideRegPin
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        NfStaggeredEntrance(
          index: 6,
          child: NfUnderlineField(
            controller: _regPinConfirmCtrl,
            label: 'Ulangi PIN 6 Digit',
            icon: Icons.verified_user_outlined,
            keyboardType: TextInputType.number,
            obscureText: _hideRegPin,
            maxLength: 6,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _submitRegister(),
          ),
        ),
      ],
    );
  }
}
