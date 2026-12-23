import 'package:flutter/material.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../shell/view_models/office_view_model.dart';

/// Gerbang Login Google OAuth Eksklusif Tim Inti Office (Owner, Bendahara, HR).
class OfficeAuthView extends StatefulWidget {
  const OfficeAuthView({super.key, required this.vm});
  final OfficeViewModel vm;

  @override
  State<OfficeAuthView> createState() => _OfficeAuthViewState();
}

class _OfficeAuthViewState extends State<OfficeAuthView> {
  bool _signingIn = false;

  Future<void> _handleGoogleLogin() async {
    if (_signingIn) return;
    setState(() => _signingIn = true);
    try {
      await widget.vm.signInWithGoogle();
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final err = widget.vm.authError;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF0B1120), Color(0xFF0F2928), Color(0xFF0B1F16)]
                : const [Color(0xFF0F172A), Color(0xFF0F766E), Color(0xFF15803D)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: OfficeCard(
                  radius: 28,
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 78,
                          height: 78,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Image.asset(
                            'assets/images/logo.png',
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.business_center_rounded,
                              size: 40,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'NutriFresh Office',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Portal Keuangan, Buku Kas, Aset, HRD & Payroll',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.2, color: muted, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: const [
                          OfficeStatusBadge(label: 'Owner', color: Color(0xFF0F766E), icon: Icons.verified_user_rounded),
                          OfficeStatusBadge(label: 'Bendahara', color: Color(0xFF1D4ED8), icon: Icons.account_balance_wallet_rounded),
                          OfficeStatusBadge(label: 'HR / SDM', color: Color(0xFFD97706), icon: Icons.groups_rounded),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (err != null && err.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: NfColors.danger.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NfColors.danger.withValues(alpha: 0.30)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.lock_person_rounded, size: 18, color: NfColors.danger),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  err,
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    color: NfColors.danger,
                                    fontWeight: FontWeight.w700,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      OfficeGradientButton(
                        label: 'Masuk dengan Akun Google',
                        icon: Icons.login_rounded,
                        colors: const [Color(0xFF0F172A), Color(0xFF0F766E)],
                        height: 52,
                        loading: _signingIn,
                        onTap: _handleGoogleLogin,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Akses dilindungi verifikasi peran server.\nData kas & gaji tidak disimpan di memori lokal perangkat.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: muted, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => nfOpenExternalUrl(context, OfficeConfig.posWebUrl),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.point_of_sale_rounded, size: 16),
                              label: const Text('Buka POS', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => nfOpenExternalUrl(context, '${OfficeConfig.webOrigin}/staff'),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.badge_rounded, size: 16),
                              label: const Text('Portal Staff', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'NutriFresh Office v${OfficeConfig.appVersion} (${OfficeConfig.buildNumber})',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 10.4, color: muted.withValues(alpha: 0.7)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
