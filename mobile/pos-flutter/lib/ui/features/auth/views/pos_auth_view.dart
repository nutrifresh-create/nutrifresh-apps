import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Layar Login Dual-Mode NutriFresh POS:
/// 1. Login Google (Owner / Staff Pribadi)
/// 2. PIN Terminal Kasir (Perangkat Toko / Multi-Kasir cepat dengan keypad taktil)
class PosAuthView extends StatefulWidget {
  const PosAuthView({
    super.key,
    required this.vm,
    required this.onAuthenticated,
  });

  final PosViewModel vm;
  final VoidCallback onAuthenticated;

  @override
  State<PosAuthView> createState() => _PosAuthViewState();
}

class _PosAuthViewState extends State<PosAuthView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  String _mode = 'google'; // 'google' | 'pin'
  PosEmployee? _selectedEmp;
  String _pin = '';
  String? _pinError;
  bool _showSuccessVortex = false;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    if (!NfMotion.reducedMotion) {
      _waveCtrl.repeat();
    }
    if (widget.vm.storeTerminalMode && widget.vm.employees.isNotEmpty) {
      _mode = 'pin';
      final realEmps = widget.vm.employees
          .where((e) => !e.isDummyTerminalAccount)
          .toList();
      _selectedEmp = realEmps.isNotEmpty ? realEmps.first : widget.vm.employees.first;
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  Future<void> _doGoogleLogin() async {
    final ok = await widget.vm.loginWithGoogle();
    if (!mounted) return;
    if (ok) {
      setState(() => _showSuccessVortex = true);
    } else if (widget.vm.storeTerminalMode && widget.vm.employees.isNotEmpty) {
      // Akun Perangkat Kasir berhasil login -> langsung tampilkan layar PIN Karyawan
      final real = widget.vm.employees
          .where((e) => !e.isDummyTerminalAccount)
          .toList();
      setState(() {
        _mode = 'pin';
        _selectedEmp = real.isNotEmpty ? real.first : widget.vm.employees.first;
        _pin = '';
        _pinError = null;
      });
    }
  }

  Future<void> _doPinLogin() async {
    if (_selectedEmp == null) {
      setState(() => _pinError = 'Pilih nama kasir terlebih dahulu.');
      return;
    }
    if (_pin.length < 4) {
      setState(() => _pinError = 'Masukkan minimal 4 digit PIN.');
      return;
    }
    setState(() => _pinError = null);
    final err = await widget.vm.loginWithTerminalPin(
      employee: _selectedEmp!,
      pin: _pin,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _pinError = err;
        _pin = '';
      });
    } else {
      setState(() => _showSuccessVortex = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final vm = widget.vm;

    final selectableEmps = vm.employees.where((e) => !e.isDummyTerminalAccount).toList();
    final emps = selectableEmps.isNotEmpty ? selectableEmps : vm.employees;
    if (_selectedEmp != null && !emps.any((e) => e.id == _selectedEmp!.id)) {
      _selectedEmp = emps.isNotEmpty ? emps.first : null;
    } else if (_selectedEmp == null && emps.isNotEmpty) {
      _selectedEmp = emps.first;
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _waveCtrl,
            builder: (_, __) => CustomPaint(
              painter: NfOrganicWavePainter(
                phase: _waveCtrl.value,
                modeProgress: _mode == 'pin' ? 0.85 : 0.25,
                isDark: isDark,
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _waveCtrl,
            builder: (_, __) => CustomPaint(
              painter: NfBotanicalLineArtPainter(
                phase: _waveCtrl.value,
                opacity: 0.14,
              ),
            ),
          ),
          SafeArea(
            child: AnimatedBuilder(
              animation: vm,
              builder: (_, __) {
                return Center(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          NfStaggeredEntrance(
                            index: 0,
                            child: Container(
                              width: 82,
                              height: 82,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0F766E).withValues(alpha: 0.24),
                                    blurRadius: 24,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                            ),
                          ),
                          const SizedBox(height: 14),
                          NfStaggeredEntrance(
                            index: 1,
                            child: Column(
                              children: [
                                const Text(
                                  'NutriFresh POS',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.20),
                                    ),
                                  ),
                                  child: const Text(
                                    'Portal Kasir, Durian, Stok & Printer Thermal',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.8,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          NfStaggeredEntrance(
                            index: 2,
                            child: PosCard(
                              padding: const EdgeInsets.all(18),
                              radius: 26,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  NfSlidingSegment(
                                    options: const ['google', 'pin'],
                                    labels: const ['Akun Google', 'PIN Terminal Kasir'],
                                    selected: _mode,
                                    accentColor: const Color(0xFF0F766E),
                                    onSelect: (v) {
                                      setState(() {
                                        _mode = v;
                                        _pinError = null;
                                      });
                                      if (v == 'pin' && vm.employees.isEmpty) {
                                        vm.refreshEmployeeDirectory();
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 18),
                                  if (vm.loading)
                                    const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 28),
                                      child: NfFruitMorphLoader(
                                        size: 38,
                                        color: Color(0xFF0F766E),
                                        label: 'Memverifikasi akses kasir...',
                                      ),
                                    )
                                  else if (_mode == 'google')
                                    _buildGooglePane(vm, muted)
                                  else
                                    _buildPinPane(emps, muted, isDark),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'NutriFresh POS Native • v${PosConfig.appVersion}',
                            style: TextStyle(
                              fontSize: 11.2,
                              color: Colors.white.withValues(alpha: 0.84),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_showSuccessVortex)
            Positioned.fill(
              child: NfSuccessVortexOverlay(
                label: 'Selamat Bertugas!',
                onComplete: widget.onAuthenticated,
              ),
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildGooglePane(PosViewModel vm, Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const PosSquircleIcon(
                icon: Icons.verified_user_rounded,
                color: Color(0xFF0F766E),
                size: 38,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Akses Terverifikasi RBAC',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Masuk dengan Gmail Owner, Kepala Toko, Kasir, atau akun Perangkat Kasir.',
                      style: TextStyle(fontSize: 11.5, color: muted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (vm.authError != null && vm.authError!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: NfColors.danger.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              vm.authError!,
              style: const TextStyle(
                color: NfColors.danger,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        PosGradientButton(
          label: 'Masuk dengan Google',
          icon: Icons.login_rounded,
          colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
          height: 52,
          onTap: _doGoogleLogin,
        ),
      ],
    );
  }

  Widget _buildPinPane(List<PosEmployee> emps, Color muted, bool isDark) {
    if (emps.isEmpty) {
      return Column(
        children: [
          const PosEmptyCard(
            icon: Icons.badge_outlined,
            title: 'Daftar karyawan belum termuat',
            subtitle:
                'Login Google akun Perangkat Kasir sekali di perangkat ini untuk mengunduh daftar karyawan toko.',
            color: Color(0xFF0F766E),
          ),
          const SizedBox(height: 12),
          PosGradientButton(
            label: 'Masuk Akun Perangkat Kasir',
            icon: Icons.devices_rounded,
            colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
            onTap: _doGoogleLogin,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Pilih Nama Kasir / Staff',
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: muted),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0xFFF3F7F4),
            borderRadius: BorderRadius.circular(14),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _selectedEmp?.id,
              isExpanded: true,
              items: [
                for (final e in emps)
                  DropdownMenuItem(
                    value: e.id,
                    child: Text(
                      '${e.name} • ${e.role}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
              onChanged: (id) {
                setState(() {
                  _selectedEmp = firstOrNullOf(emps.where((e) => e.id == id));
                  _pin = '';
                  _pinError = null;
                });
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Indikator titik PIN 4 digit (sesuai PIN staf toko)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(4, (idx) {
            final filled = idx < _pin.length;
            return AnimatedContainer(
              duration: NfMotion.d(NfMotion.fast),
              margin: const EdgeInsets.symmetric(horizontal: 7),
              width: filled ? 16 : 13,
              height: filled ? 16 : 13,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filled
                    ? const Color(0xFF0F766E)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.12)),
              ),
            );
          }),
        ),
        if (_pinError != null) ...[
          const SizedBox(height: 10),
          Text(
            _pinError!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: NfColors.danger,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
        const SizedBox(height: 14),
        PosNumericKeypad(
          onDigit: (d) {
            if (_pin.length >= 4) return;
            setState(() {
              _pin += d;
              _pinError = null;
            });
            if (_pin.length == 4 && !widget.vm.loading) {
              Future.microtask(_doPinLogin);
            }
          },
          onBackspace: () {
            if (_pin.isEmpty) return;
            setState(() => _pin = _pin.substring(0, _pin.length - 1));
          },
          onClear: () => setState(() {
            _pin = '';
            _pinError = null;
          }),
        ),
        const SizedBox(height: 6),
        PosGradientButton(
          label: 'Masuk Shift Kasir',
          icon: Icons.lock_open_rounded,
          colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
          disabled: _pin.length < 4,
          onTap: _doPinLogin,
        ),
      ],
    );
  }
}
