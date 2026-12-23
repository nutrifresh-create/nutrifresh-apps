import 'package:flutter/material.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/office_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../shell/view_models/office_view_model.dart';
import '../../shell/views/office_update_dialog.dart';

/// Ringkasan sementara Pilar 3 (HR) & Pilar 4 (Payroll) di Batch 1 sebelum diperluas penuh di Gelombang 3 & 4,
/// serta Pengaturan Cepat Aktif (Tema, Kurangi Gerakan, Backup JSON Owner & Cek Update OTA).
class OfficePengaturanBasicView extends StatefulWidget {
  const OfficePengaturanBasicView({
    super.key,
    required this.vm,
    required this.darkMode,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final OfficeViewModel vm;
  final bool darkMode;
  final VoidCallback onToggleTheme;
  final Future<void> Function() onLogout;

  @override
  State<OfficePengaturanBasicView> createState() => _OfficePengaturanBasicViewState();
}

class _OfficePengaturanBasicViewState extends State<OfficePengaturanBasicView> {
  bool _checkingUpd = false;
  bool _backingUp = false;

  Future<void> _checkUpdate() async {
    setState(() => _checkingUpd = true);
    final info = await OfficeUpdateService.instance.checkForUpdate(respectSnooze: false);
    if (!mounted) return;
    setState(() => _checkingUpd = false);
    if (info != null && info.hasUpdate) {
      await OfficeUpdateDialog.show(context, info: info);
    } else {
      await OfficeUpdateDialog.showUpToDate(
        context,
        localVersionName: info?.localVersionName ?? OfficeConfig.appVersion,
        localVersionCode: info?.localVersionCode ?? OfficeConfig.buildNumber,
      );
    }
  }

  Future<void> _backupNow() async {
    setState(() => _backingUp = true);
    try {
      final res = await widget.vm.downloadFullBackupJson();
      if (mounted) {
        NfMotion.success();
        await showOfficeDownloadSuccessSheet(
          context,
          file: res.file,
          bytes: res.bytes,
          shareText: 'Backup Penuh Database NutriFresh',
          title: 'Backup JSON Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final p = vm.profile;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        OfficeCard(
          child: Row(
            children: [
              const OfficeSquircleIcon(
                icon: Icons.verified_user_rounded,
                color: Color(0xFF0F766E),
                size: 46,
                iconSize: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p?.name ?? 'Tim Office', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
                    Text(p?.email ?? '', style: TextStyle(fontSize: 11.8, color: muted)),
                    const SizedBox(height: 4),
                    OfficeStatusBadge(label: (p?.roleLabel ?? 'Office').toUpperCase(), color: const Color(0xFF0F766E), compact: true),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OfficeCard(
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: widget.darkMode,
                onChanged: (_) => widget.onToggleTheme(),
                title: const Text('Mode Gelap (Dark Mode)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.4)),
                subtitle: Text('Default: Tema Natural terang hangat', style: TextStyle(fontSize: 11.4, color: muted)),
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: NfMotion.reducedMotion,
                onChanged: (v) => setState(() => NfMotion.reducedMotion = v),
                title: const Text('Kurangi Gerakan Animasi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.4)),
                subtitle: Text('Mempercepat transisi untuk perangkat hemat daya', style: TextStyle(fontSize: 11.4, color: muted)),
              ),
            ],
          ),
        ),
        if (vm.isStrictOwner) ...[
          const SizedBox(height: 12),
          OfficeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const OfficeSectionHeader(
                  title: 'Backup Database Penuh (Owner)',
                  subtitle: 'Simpan cadangan JSON langsung ke Download/NutriFresh/',
                  color: Color(0xFFD97706),
                ),
                const SizedBox(height: 12),
                OfficeGradientButton(
                  label: 'Unduh Backup Penuh (.json)',
                  icon: Icons.backup_rounded,
                  colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                  height: 46,
                  loading: _backingUp,
                  onTap: _backupNow,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        OfficeCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OfficeSectionHeader(
                title: 'Pembaruan Aplikasi & Portal',
                subtitle: 'NutriFresh Office v${OfficeConfig.appVersion} (Build ${OfficeConfig.buildNumber})',
                color: const Color(0xFF0F172A),
              ),
              const SizedBox(height: 12),
              OfficeGradientButton(
                label: 'Periksa Update Aplikasi',
                icon: Icons.system_update_rounded,
                colors: const [Color(0xFF0F172A), Color(0xFF0F766E)],
                height: 46,
                loading: _checkingUpd,
                onTap: _checkUpdate,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => nfOpenExternalUrl(context, OfficeConfig.posWebUrl),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                label: const Text('Buka NutriFresh POS', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: widget.onLogout,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: NfColors.danger,
                  side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Keluar Akun Office', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Ringkasan sementara Pilar HR & Payroll di Batch 1 (diisi penuh di Batch 2 / Gelombang 3 & 4).
class OfficeWave2PreviewPane extends StatelessWidget {
  const OfficeWave2PreviewPane({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.stats,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final List<({String label, String value})> stats;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        OfficeCard(
          padding: const EdgeInsets.all(20),
          tintColor: color.withValues(alpha: isDark ? 0.16 : 0.06),
          borderColor: color.withValues(alpha: 0.25),
          child: Column(
            children: [
              OfficeSquircleIcon(icon: icon, color: color, size: 58, iconSize: 30, radius: 18),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(subtitle, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.2, color: muted, height: 1.4)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final s in stats)
                    OfficeStatusBadge(label: '${s.label}: ${s.value}', color: color),
                ],
              ),
              const SizedBox(height: 14),
              const OfficeStatusBadge(
                label: 'Hadir Penuh di Gelombang 3 & 4 (Batch Berikutnya)',
                color: Color(0xFF0F766E),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
