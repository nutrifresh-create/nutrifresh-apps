import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Halaman Login Staff & Kurir (Google Sign-In Native + Gerbang `nf_get_my_staff_profile`).
class StaffAuthView extends StatelessWidget {
  const StaffAuthView({
    super.key,
    required this.vm,
    required this.onAuthenticated,
    required this.onToggleTheme,
  });

  final StaffViewModel vm;
  final VoidCallback onAuthenticated;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: AnimatedBuilder(
          animation: vm,
          builder: (context, _) {
            return Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [
                          Color(0xFF071615),
                          Color(0xFF0E2C29),
                          Color(0xFF0A1410),
                        ]
                      : const [
                          Color(0xFF093834),
                          Color(0xFF0F766E),
                          Color(0xFF0D7A4B),
                        ],
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            onPressed: onToggleTheme,
                            icon: Icon(
                              isDark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                              color: Colors.white,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Container(
                        width: 88,
                        height: 88,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 26,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/images/logo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Portal Staff NutriFresh',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 25,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Absensi GPS + Selfie, Peta Antar Kurir, Jadwal Shift, Pengajuan HR & Slip Gaji Resmi',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isDark ? NfColors.cardDark : Colors.white,
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 30,
                              offset: Offset(0, 14),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Masuk Akun Karyawan',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: isDark ? Colors.white : NfColors.inkLight,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Gunakan email Google yang terdaftar aktif di NutriFresh Office.',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight,
                              ),
                            ),
                            if (vm.authError != null &&
                                vm.authError!.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: NfColors.danger.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: NfColors.danger.withValues(alpha: 0.35),
                                  ),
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
                            const SizedBox(height: 18),
                            if (vm.loadingAuth)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: NfFruitMorphLoader(
                                    size: 36,
                                    color: Color(0xFF0F766E),
                                    label: 'Memverifikasi akun staff...',
                                  ),
                                ),
                              )
                            else
                              FilledButton.icon(
                                onPressed: () async {
                                  NfMotion.tap();
                                  final ok = await vm.loginWithGoogle();
                                  if (ok) onAuthenticated();
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0F766E),
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size.fromHeight(52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                icon: const Icon(Icons.login_rounded, size: 20),
                                label: const Text(
                                  'Masuk dengan Google Staff',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 14,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Terlindungi verifikasi peran karyawan & Owner',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'NutriFresh Staff • v2.0.0 Native',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 11.5,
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
    );
  }
}
