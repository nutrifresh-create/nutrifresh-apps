import 'package:flutter/material.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/office_update_service.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/office_ui_kit.dart';

/// Pop-up Pembaruan In-App OTA untuk NutriFresh Office (seragam Customer / Staff / POS).
class OfficeUpdateDialog extends StatefulWidget {
  const OfficeUpdateDialog({super.key, required this.info});
  final OfficeUpdateInfo info;

  static Future<void> show(BuildContext context, {required OfficeUpdateInfo info}) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      isDismissible: !info.force,
      enableDrag: !info.force,
      builder: (_) => OfficeUpdateDialog(info: info),
    );
  }

  static Future<void> showUpToDate(
    BuildContext context, {
    required String localVersionName,
    required int localVersionCode,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: OfficeSquircleIcon(
                  icon: Icons.verified_rounded,
                  color: Color(0xFF15803D),
                  size: 54,
                  iconSize: 28,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'NutriFresh Office Sudah Terbaru!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'Versi terpasang: v$localVersionName (Build $localVersionCode)',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.2, color: muted, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 18),
              OfficeGradientButton(
                label: 'Tutup',
                icon: Icons.check_rounded,
                onTap: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  State<OfficeUpdateDialog> createState() => _OfficeUpdateDialogState();
}

class _OfficeUpdateDialogState extends State<OfficeUpdateDialog> {
  bool _downloading = false;
  bool _cancelled = false;
  double _progress = 0;
  String _statusText = '';
  String? _downloadedPath;
  String? _error;

  Future<void> _startDownloadAndInstall() async {
    setState(() {
      _downloading = true;
      _cancelled = false;
      _progress = 0;
      _error = null;
      _statusText = 'Mengunduh pembaruan...';
    });
    try {
      final path = await OfficeUpdateService.instance.downloadApk(
        apkUrl: widget.info.apkUrl,
        versionName: widget.info.remoteVersionName,
        isCancelled: () => _cancelled,
        onProgress: (rec, tot) {
          if (!mounted) return;
          setState(() {
            _progress = tot > 0 ? (rec / tot).clamp(0.0, 1.0) : 0;
            final mbRec = (rec / (1024 * 1024)).toStringAsFixed(1);
            final mbTot = tot > 0 ? '/${(tot / (1024 * 1024)).toStringAsFixed(1)} MB' : ' MB';
            _statusText = 'Mengunduh $mbRec$mbTot...';
          });
        },
      );
      if (!mounted) return;
      _downloadedPath = path;
      final canInst = await OfficeUpdateService.instance.canRequestPackageInstalls();
      if (!canInst) {
        setState(() {
          _downloading = false;
          _statusText = 'Unduhan selesai! Aktifkan izin pemasangan sekali saja.';
        });
        await OfficeUpdateService.instance.openUnknownSourcesSettings();
        return;
      }
      setState(() => _statusText = OfficeUpdateService.isDesktopPlatform ? 'Menjalankan installer desktop...' : 'Membuka pemasang pembaruan...');
      await OfficeUpdateService.instance.installApk(path);
      if (mounted) setState(() => _downloading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final info = widget.info;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Center(
            child: OfficeSquircleIcon(
              icon: Icons.system_update_rounded,
              color: Color(0xFF0F766E),
              size: 56,
              iconSize: 28,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Pembaruan NutriFresh Office Tersedia!',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17.2, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OfficeStatusBadge(label: info.displayLocalVersion, color: muted),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_forward_rounded, size: 16),
              ),
              OfficeStatusBadge(label: info.displayRemoteVersion, color: const Color(0xFF15803D)),
            ],
          ),
          if (info.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            OfficeCard(
              padding: const EdgeInsets.all(12),
              radius: 14,
              child: Text(info.notes, style: TextStyle(fontSize: 12, color: muted, height: 1.4)),
            ),
          ],
          if (_downloading || _statusText.isNotEmpty) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: _downloading && _progress > 0 ? _progress : null,
                minHeight: 7,
                color: const Color(0xFF15803D),
              ),
            ),
            const SizedBox(height: 6),
            Text(_statusText, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.8, color: NfColors.danger, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 16),
          if (_downloadedPath != null && !_downloading)
            OfficeGradientButton(
              label: 'Pasang Sekarang',
              icon: Icons.install_mobile_rounded,
              onTap: () => OfficeUpdateService.instance.installApk(_downloadedPath!),
            )
          else if (_downloading)
            OutlinedButton(
              onPressed: () => _cancelled = true,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Batalkan Unduhan', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          else ...[
            OfficeGradientButton(
              label: 'Unduh & Perbarui Langsung',
              icon: Icons.download_rounded,
              onTap: OfficeUpdateService.supportsInAppUpdate
                  ? _startDownloadAndInstall
                  : () => nfOpenExternalUrl(context, OfficeConfig.downloadPageUrl),
            ),
            if (!info.force) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  await OfficeUpdateService.instance.markDismissed(info.remoteVersionCode);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Nanti Saja (12 Jam)', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
