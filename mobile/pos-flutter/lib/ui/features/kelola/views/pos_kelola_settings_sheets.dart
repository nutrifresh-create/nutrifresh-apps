import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import 'pos_kelola_advanced_sheets.dart';

// ============================================================================
// HELPER BERSAMA: WARNA TEMA & PREVIEW BANNER 1:1 IDENTIK APLIKASI CUSTOMER
// ============================================================================
/// Menampilkan gambar banner baik URL HTTP maupun Data URI Base64 buatan Web POS.
Widget _buildBannerSmartImage(
  String src, {
  required BoxFit fit,
  Alignment alignment = Alignment.center,
  Widget? errorWidget,
}) {
  final s = resolvePosMediaUrl(src);
  if (s.startsWith('data:image/')) {
    final comma = s.indexOf(',');
    if (comma > 0 && comma < s.length - 1) {
      try {
        final bytes = base64Decode(s.substring(comma + 1));
        return Image.memory(
          bytes,
          fit: fit,
          alignment: alignment,
          errorBuilder: (_, __, ___) => errorWidget ?? const SizedBox.shrink(),
        );
      } catch (_) {}
    }
  }
  return Image.network(
    s,
    fit: fit,
    alignment: alignment,
    errorBuilder: (_, __, ___) => errorWidget ?? const SizedBox.shrink(),
  );
}

String _normalizeBannerTheme(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'rose':
    case 'red':
      return 'red';
    case 'indigo':
    case 'berry':
      return 'berry';
    case 'amber':
      return 'amber';
    case 'brown':
      return 'brown';
    case 'blue':
      return 'blue';
    case 'teal':
      return 'teal';
    case 'green':
    default:
      return 'green';
  }
}

Color _bannerThemeStart(String theme) {
  switch (_normalizeBannerTheme(theme)) {
    case 'red':
      return const Color(0xFFB4322B);
    case 'amber':
      return const Color(0xFFB45309);
    case 'brown':
      return const Color(0xFF7C3F23);
    case 'blue':
      return const Color(0xFF1D4ED8);
    case 'berry':
      return const Color(0xFF6D28D9);
    case 'teal':
      return const Color(0xFF0F766E);
    case 'green':
    default:
      return const Color(0xFF15803D);
  }
}

String _visualModeLabel(String mode) {
  switch (mode) {
    case 'poster':
      return 'Full Flyer Utuh (16:9)';
    case 'cutout':
      return 'PNG Transparan Kanan';
    case 'bg_overlay':
    default:
      return 'Foto Menyatu Kanan';
  }
}

String _resolveSlideMode(Map<String, dynamic> raw) {
  final m = asStr(raw['visualMode']).toLowerCase();
  if (m == 'poster' || m == 'cutout' || m == 'bg_overlay') return m;
  final img = asStr(raw['imgData'], asStr(raw['imgUrl'], asStr(raw['img'])));
  if (img.isNotEmpty && raw['hideTextOverlay'] == true) return 'poster';
  if (img.isNotEmpty) return 'bg_overlay';
  return 'bg_overlay';
}

double _asDoubleVal(dynamic v, double fallback) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? fallback;
}

/// Preview visual nyata Banner Promo — menggunakan rumus ShaderMask, blur Full Flyer,
/// gradasi warna tema, tombol CTA putih & chip kuning 1:1 dengan `_buildFullBleedBanner` Customer.
class _LiveBannerPreviewCard extends StatelessWidget {
  const _LiveBannerPreviewCard({
    required this.title,
    required this.desc,
    required this.badge,
    required this.ctaText,
    required this.promoChip,
    required this.theme,
    required this.visualMode,
    required this.imgUrl,
    this.bgPosX = 50.0,
    this.bgPosY = 50.0,
    this.bgZoom = 100.0,
    this.cutoutScale = 108.0,
    this.cutoutOffsetY = 0.0,
    this.height = 178,
    this.dimmed = false,
  });

  final String title;
  final String desc;
  final String badge;
  final String ctaText;
  final String promoChip;
  final String theme;
  final String visualMode;
  final String imgUrl;
  final double bgPosX;
  final double bgPosY;
  final double bgZoom;
  final double cutoutScale;
  final double cutoutOffsetY;
  final double height;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final gradStart = _bannerThemeStart(theme);
    final gradEnd = Color.lerp(gradStart, NfColors.obsidian, 0.32)!;
    final hasImg = imgUrl.trim().isNotEmpty;
    final isPoster = hasImg && visualMode == 'poster';
    final isCutout = hasImg && visualMode == 'cutout';
    final alignX = ((bgPosX / 50.0) - 1.0).clamp(-1.0, 1.0);
    final alignY = ((bgPosY / 50.0) - 1.0).clamp(-1.0, 1.0);

    return Opacity(
      opacity: dimmed ? 0.50 : 1.0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
            return Container(
              height: height,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [gradStart, gradEnd],
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isPoster) ...[
                    // Latar flyer diburamkan penuh lalu flyer utama utuh BoxFit.contain (persis Customer!)
                    Positioned.fill(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Transform.scale(
                          scale: 1.12,
                          child: _buildBannerSmartImage(
                            imgUrl,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              gradStart.withValues(alpha: 0.48),
                              Colors.black.withValues(alpha: 0.22),
                              gradEnd.withValues(alpha: 0.42),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      bottom: 22,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: _buildBannerSmartImage(
                          imgUrl,
                          fit: BoxFit.contain,
                          errorWidget: const Center(
                            child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 32),
                          ),
                        ),
                      ),
                    ),
                  ] else if (isCutout) ...[
                    // Mode PNG Transparan Kanan (cutoutScale & cutoutOffsetY persis Customer)
                    Positioned(
                      top: 8 + cutoutOffsetY,
                      bottom: 8 - cutoutOffsetY,
                      right: 8,
                      width: boxW * 0.42,
                      child: Transform.scale(
                        scale: (cutoutScale / 100.0).clamp(0.55, 1.65),
                        child: _buildBannerSmartImage(
                          imgUrl,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ] else if (hasImg) ...[
                    // Mode Foto Menyatu Kanan (bg_overlay) — 2 lapis ShaderMask persis Customer!
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: boxW * 0.56,
                      child: ClipRect(
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (rect) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.22, 0.74, 1.0],
                            colors: [
                              Colors.transparent,
                              Colors.black,
                              Colors.black,
                              Colors.transparent,
                            ],
                          ).createShader(rect),
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              stops: [0.0, 0.30, 0.65, 1.0],
                              colors: [
                                Colors.transparent,
                                Color(0x99000000),
                                Color(0xF5000000),
                                Colors.black,
                              ],
                            ).createShader(rect),
                            child: Transform.scale(
                              scale: ((bgZoom / 100.0) * 1.06).clamp(1.06, 1.85),
                              alignment: Alignment(alignX, alignY),
                              child: _buildBannerSmartImage(
                                imgUrl,
                                fit: BoxFit.cover,
                                alignment: Alignment(alignX, alignY),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Scrim atas & bawah menyatu dengan gradasi banner
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.42, 0.80, 1.0],
                            colors: [
                              gradStart.withValues(alpha: 0.72),
                              gradStart.withValues(alpha: 0.04),
                              gradEnd.withValues(alpha: 0.16),
                              gradEnd.withValues(alpha: 0.68),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    // Tanpa foto: efek cahaya lembut + ilustrasi garis botani persis Customer
                    Positioned(
                      right: -30,
                      top: -10,
                      width: 160,
                      height: 160,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.22),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const CustomPaint(
                      painter: NfBotanicalLineArtPainter(opacity: 0.16),
                    ),
                  ],

                  // Konten teks sisi kiri (Badge, Judul, Subjudul, Tombol Putih CTA)
                  if (!isPoster)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        14,
                        hasImg ? boxW * 0.40 : 18,
                        22,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (badge.trim().isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                badge.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          const SizedBox(height: 7),
                          Text(
                            title.trim().isEmpty ? 'Judul Promo Anda' : title.trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18.5,
                              height: 1.12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          if (desc.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              desc.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: 11.4,
                                height: 1.3,
                              ),
                            ),
                          ],
                          if (ctaText.trim().isNotEmpty) ...[
                            const SizedBox(height: 9),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '${ctaText.trim()} →',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.4,
                                  fontWeight: FontWeight.w800,
                                  color: gradStart,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                  // Chip promo kuning kanan atas (jika diisi)
                  if (promoChip.trim().isNotEmpty)
                    Positioned(
                      top: 10,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFACC15),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          promoChip.trim(),
                          style: const TextStyle(
                            color: Color(0xFF1F2937),
                            fontSize: 9.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),

                  // Simulasi dot indikator bawah persis Customer
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 8,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 18,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SettingsHandle extends StatelessWidget {
  const _SettingsHandle({required this.muted});
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 4.5,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: muted.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

// ============================================================================
// 1. PENGATURAN TOKO LENGKAP (3 TAB RAPI + PREVIEW STRUK + SIMULASI POIN)
// ============================================================================
class PosStoreSettingsSheet extends StatefulWidget {
  const PosStoreSettingsSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosStoreSettingsSheet(vm: vm),
      );

  @override
  State<PosStoreSettingsSheet> createState() => _PosStoreSettingsSheetState();
}

class _PosStoreSettingsSheetState extends State<PosStoreSettingsSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _waCtrl;
  late final TextEditingController _hoursCtrl;
  late final TextEditingController _mapsUrlCtrl;
  late final TextEditingController _subCtrl;
  late final TextEditingController _footerCtrl;
  late final TextEditingController _bankInfoCtrl;
  late final TextEditingController _qrisMandiriCtrl;
  late final TextEditingController _qrisBriCtrl;
  late final TextEditingController _rpPerPtCtrl;
  late final TextEditingController _redeemUnitCtrl;
  late final TextEditingController _redeemRpCtrl;
  late final TextEditingController _maxRedeemPctCtrl;
  late final TextEditingController _freeShipCtrl;
  late final TextEditingController _memberDiscValCtrl;
  late String _qrisBank;
  late String _transferBank;
  late String _qrisStaticImg;
  late String _scaleMode;
  late String _deliveryChannel;
  late String _labelProtocol;
  late String _labelSize;
  late String _memberDiscType;
  late bool _pointsEnabled;
  late bool _pointsExcludeObral;
  late bool _showPointRewardsCatalog;
  bool _uploadingQrisImg = false;
  int _tab = 0; // 0 = Toko & Struk, 1 = QRIS & Bank, 2 = Poin & Ongkir
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.vm.settings;
    _nameCtrl = TextEditingController(text: s.storeName);
    _addrCtrl = TextEditingController(text: s.storeAddress);
    _waCtrl = TextEditingController(text: s.waNumber);
    _hoursCtrl = TextEditingController(text: s.openHours);
    _mapsUrlCtrl = TextEditingController(text: s.storeMapsUrl);
    _subCtrl = TextEditingController(text: s.receiptHeaderSub);
    _footerCtrl = TextEditingController(text: s.receiptFooterText);
    _bankInfoCtrl = TextEditingController(
      text: s.bankTransferInfo.trim().isNotEmpty
          ? s.bankTransferInfo
          : PosBankAccount.defaultTransferInfoText(),
    );
    _qrisMandiriCtrl = TextEditingController(text: s.qrisMandiriPayload);
    _qrisBriCtrl = TextEditingController(text: s.qrisBriPayload);
    _rpPerPtCtrl = TextEditingController(text: '${s.pointsRpPerPoint}');
    _redeemUnitCtrl = TextEditingController(text: '${s.pointsRedeemUnit}');
    _redeemRpCtrl = TextEditingController(text: '${s.pointsRedeemRp}');
    _maxRedeemPctCtrl = TextEditingController(text: '${s.pointsMaxRedeemPercent}');
    _freeShipCtrl = TextEditingController(text: '${s.freeShippingMinOrder}');
    _memberDiscValCtrl = TextEditingController(
      text: s.memberDiscountValue > 0
          ? (s.memberDiscountValue == s.memberDiscountValue.roundToDouble()
              ? '${s.memberDiscountValue.round()}'
              : '${s.memberDiscountValue}')
          : '0',
    );
    _qrisBank = s.qrisActiveBank;
    _transferBank = s.transferActiveBank;
    _qrisStaticImg = s.qrisStaticImg;
    _scaleMode = s.scaleBarcodeMode;
    _deliveryChannel = s.defaultDeliveryChannel;
    _labelProtocol = s.labelPrinterProtocol;
    _labelSize = s.labelSizePreset;
    _memberDiscType = s.memberDiscountType;
    _pointsEnabled = s.pointsEnabled;
    _pointsExcludeObral = s.pointsExcludeObral;
    _showPointRewardsCatalog = s.showPointRewardsCatalog;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _waCtrl.dispose();
    _hoursCtrl.dispose();
    _mapsUrlCtrl.dispose();
    _subCtrl.dispose();
    _footerCtrl.dispose();
    _bankInfoCtrl.dispose();
    _qrisMandiriCtrl.dispose();
    _qrisBriCtrl.dispose();
    _rpPerPtCtrl.dispose();
    _redeemUnitCtrl.dispose();
    _redeemRpCtrl.dispose();
    _maxRedeemPctCtrl.dispose();
    _freeShipCtrl.dispose();
    _memberDiscValCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadQrisStaticImg() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1000,
        imageQuality: 85,
      );
      if (x == null) return;
      setState(() => _uploadingQrisImg = true);
      final url = await widget.vm.uploadQrisStaticImage(await x.readAsBytes());
      if (mounted) {
        setState(() {
          _qrisStaticImg = url;
          _uploadingQrisImg = false;
        });
        PosToast.show(context, 'Gambar QRIS Statis berhasil diunggah!');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingQrisImg = false);
        PosToast.show(context, 'Gagal unggah QRIS: $e', isError: true);
      }
    }
  }

  void _openTestQris1000() {
    final rawPayload = _qrisBank == 'bri'
        ? (_qrisBriCtrl.text.trim().isNotEmpty ? _qrisBriCtrl.text.trim() : QrisEngine.defaultBriPayload)
        : (_qrisMandiriCtrl.text.trim().isNotEmpty ? _qrisMandiriCtrl.text.trim() : QrisEngine.defaultMandiriPayload);
    final payload1000 = QrisEngine.buildDynamicPayload(rawPayload, 1000);
    NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Tes Scan QRIS ${_qrisBank.toUpperCase()} — Rp 1.000',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'Arahkan kamera m-banking/e-wallet untuk memastikan nominal otomatis muncul Rp 1.000.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF0F766E), fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: NfColors.hairlineLight),
              ),
              child: QrImageView(data: payload1000, size: 220, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 14),
            PosGradientButton(
              label: 'Tutup Tes QRIS',
              icon: Icons.check_rounded,
              colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
              onTap: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.vm.patchStoreSettingsSafe({
        'storeName': _nameCtrl.text.trim(),
        'storeAddress': _addrCtrl.text.trim(),
        'waNumber': _waCtrl.text.trim(),
        'openHours': _hoursCtrl.text.trim(),
        'shopHours': _hoursCtrl.text.trim(),
        'storeMapsUrl': _mapsUrlCtrl.text.trim(),
        'defaultDeliveryChannel': _deliveryChannel,
        'receiptHeaderSub': _subCtrl.text.trim(),
        'receiptFooterText': _footerCtrl.text.trim(),
        'qrisActiveBank': _qrisBank,
        'qrisMandiriPayload': _qrisMandiriCtrl.text.trim().isNotEmpty
            ? _qrisMandiriCtrl.text.trim()
            : QrisEngine.defaultMandiriPayload,
        'qrisBriPayload': _qrisBriCtrl.text.trim().isNotEmpty
            ? _qrisBriCtrl.text.trim()
            : QrisEngine.defaultBriPayload,
        'qrisImg': _qrisStaticImg,
        'qrisStaticImg': _qrisStaticImg,
        'scaleBarcodeMode': _scaleMode,
        'labelPrinterProtocol': _labelProtocol,
        'labelSizePreset': _labelSize,
        'transferActiveBank': _transferBank,
        'bankTransferInfo': _bankInfoCtrl.text.trim(),
        'pointsEnabled': _pointsEnabled,
        'pointsExcludeObral': _pointsExcludeObral,
        'showPointRewardsCatalog': _showPointRewardsCatalog,
        'pointsRpPerPoint': asInt(_rpPerPtCtrl.text, 1000).clamp(100, 1000000),
        'pointsRedeemUnit': asInt(_redeemUnitCtrl.text, 50).clamp(1, 100000),
        'pointsRedeemRp': asInt(_redeemRpCtrl.text, 1000).clamp(100, 1000000),
        'pointsMaxRedeemPercent': asInt(_maxRedeemPctCtrl.text, 50).clamp(5, 100),
        'memberDiscountType': _memberDiscType,
        'memberDiscountValue': asDouble(_memberDiscValCtrl.text.replaceAll(',', '.')).clamp(0, 10000000),
        'freeShippingMinOrder': asInt(_freeShipCtrl.text).clamp(0, 10000000),
      });
      if (mounted) {
        PosToast.show(context, 'Pengaturan toko berhasil disimpan & disinkronkan!');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    final rpPerPt = asInt(_rpPerPtCtrl.text, 1000).clamp(100, 1000000);
    final redeemUnit = asInt(_redeemUnitCtrl.text, 50).clamp(1, 100000);
    final redeemRp = asInt(_redeemRpCtrl.text, 1000).clamp(100, 1000000);
    final maxRedeemPct = asInt(_maxRedeemPctCtrl.text, 50).clamp(5, 100);
    final samplePts = (100000 / rpPerPt).floor();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.58,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: Column(
              children: [
                _SettingsHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.store_rounded, color: accent, size: 44, iconSize: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Pengaturan Toko & Struk', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                          Text('Sinkron ke semua POS, Katalog Customer & Struk', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F3),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      for (final t in const [
                        (i: 0, l: 'Toko & Struk', ic: Icons.receipt_long_rounded, c: Color(0xFF0F766E)),
                        (i: 1, l: 'QRIS & Bank', ic: Icons.qr_code_2_rounded, c: Color(0xFF0284C7)),
                        (i: 2, l: 'Poin & Ongkir', ic: Icons.stars_rounded, c: Color(0xFFD97706)),
                      ])
                        Expanded(
                          child: NfPressScale(
                            onTap: () => setState(() => _tab = t.i),
                            child: AnimatedContainer(
                              duration: NfMotion.d(NfMotion.fast),
                              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                              decoration: BoxDecoration(
                                color: _tab == t.i
                                    ? (isDark ? t.c.withValues(alpha: 0.28) : Colors.white)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: _tab == t.i && !isDark
                                    ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))]
                                    : null,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(t.ic, size: 14, color: _tab == t.i ? t.c : muted),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      t.l,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.4,
                                        fontWeight: FontWeight.w900,
                                        color: _tab == t.i ? t.c : muted,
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
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(18, 6, 18, bottomInset + 20),
              children: [
                if (_tab == 0) ...[
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Identitas Toko', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _nameCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Nama Toko',
                            prefixIcon: Icon(Icons.storefront_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _addrCtrl,
                          maxLines: 2,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Alamat Utama',
                            prefixIcon: Icon(Icons.location_on_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _waCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Nomor WhatsApp Toko (628...)',
                            prefixIcon: Icon(Icons.phone_outlined, size: 19),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Tampilan Struk Thermal', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _subCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Sub-Judul Header Struk',
                            prefixIcon: Icon(Icons.title_rounded, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _footerCtrl,
                          maxLines: 2,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Ucapan Footer Struk',
                            prefixIcon: Icon(Icons.favorite_outline_rounded, size: 19),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1A2220) : const Color(0xFFFAFBF9),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: muted.withValues(alpha: 0.25)),
                          ),
                          child: Column(
                            children: [
                              Text(
                                'CONTOH STRUK',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: muted),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _nameCtrl.text.trim().isEmpty ? 'NutriFresh Buah & Parsel' : _nameCtrl.text.trim(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                              ),
                              if (_subCtrl.text.trim().isNotEmpty)
                                Text(
                                  _subCtrl.text.trim(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              if (_addrCtrl.text.trim().isNotEmpty)
                                Text(
                                  _addrCtrl.text.trim(),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 10.2, color: muted),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Text('- - - - - - - - - - - - - - - - - - - - -', style: TextStyle(color: muted.withValues(alpha: 0.6), fontSize: 11)),
                              ),
                              Text(
                                _footerCtrl.text.trim().isEmpty ? 'Terima kasih sudah berbelanja!' : _footerCtrl.text.trim(),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _hoursCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Jam Operasional Toko',
                            hintText: '07.00 - 21.00 WIB',
                            prefixIcon: Icon(Icons.schedule_rounded, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _mapsUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Link Google Maps Toko (Opsional)',
                            hintText: 'https://maps.app.goo.gl/...',
                            prefixIcon: Icon(Icons.map_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Mode Pengiriman Utama Toko:',
                          style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: muted),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: PosPillChip(
                                label: 'Maxim / Ojol',
                                icon: Icons.two_wheeler_rounded,
                                selected: _deliveryChannel == 'ojol',
                                color: const Color(0xFFD97706),
                                compact: true,
                                onTap: () => setState(() => _deliveryChannel = 'ojol'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: PosPillChip(
                                label: 'Kurir Staff Internal',
                                icon: Icons.delivery_dining_rounded,
                                selected: _deliveryChannel == 'staff',
                                color: accent,
                                compact: true,
                                onTap: () => setState(() => _deliveryChannel = 'staff'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else if (_tab == 1) ...[
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('QRIS Aktif (Kasir & Customer)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                            ),
                            TextButton.icon(
                              onPressed: _openTestQris1000,
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                              label: const Text('Tes Rp 1.000', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Pelanggan & kasir otomatis menampilkan 1 QRIS yang aktif di bawah ini.',
                          style: TextStyle(fontSize: 11.6, color: muted),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _BankSelectTile(
                                title: 'QRIS Mandiri',
                                subtitle: 'Dinamis + Nominal',
                                color: const Color(0xFF003D79),
                                selected: _qrisBank == 'mandiri',
                                onTap: () => setState(() => _qrisBank = 'mandiri'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _BankSelectTile(
                                title: 'QRIS BRI',
                                subtitle: 'Dinamis + Nominal',
                                color: const Color(0xFF00529C),
                                selected: _qrisBank == 'bri',
                                onTap: () => setState(() => _qrisBank = 'bri'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _qrisMandiriCtrl,
                          maxLines: 2,
                          style: const TextStyle(fontSize: 11.2),
                          decoration: const InputDecoration(
                            labelText: 'Payload Mentah QRIS Mandiri (EMVCo)',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _qrisBriCtrl,
                          maxLines: 2,
                          style: const TextStyle(fontSize: 11.2),
                          decoration: const InputDecoration(
                            labelText: 'Payload Mentah QRIS BRI (EMVCo)',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            if (_qrisStaticImg.isNotEmpty) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  _qrisStaticImg,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.qr_code_2_rounded, size: 32),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _uploadingQrisImg ? null : _uploadQrisStaticImg,
                                icon: _uploadingQrisImg
                                    ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8)
                                    : const Icon(Icons.upload_rounded, size: 17),
                                label: Text(
                                  _qrisStaticImg.isEmpty ? 'Unggah Gambar QRIS Statis' : 'Ganti Gambar QRIS Statis',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            if (_qrisStaticImg.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                onPressed: () => setState(() => _qrisStaticImg = ''),
                                icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Rekening Transfer Aktif (Kasir & Customer)', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                            ),
                            TextButton(
                              onPressed: () {
                                _bankInfoCtrl.text = PosBankAccount.defaultTransferInfoText();
                                setState(() {});
                              },
                              child: const Text('Reset Default', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Pelanggan & kasir otomatis menampilkan 1 rekening yang aktif di bawah ini (sama seperti QRIS).',
                          style: TextStyle(fontSize: 11.6, color: muted),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _BankSelectTile(
                                title: 'Bank BRI',
                                subtitle: '6670...7536 • Etik',
                                color: const Color(0xFF00529C),
                                selected: _transferBank == 'bri',
                                onTap: () => setState(() => _transferBank = 'bri'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _BankSelectTile(
                                title: 'Bank Mandiri',
                                subtitle: '1350...3721 1 • Bilhuda',
                                color: const Color(0xFF003D79),
                                selected: _transferBank == 'mandiri',
                                onTap: () => setState(() => _transferBank = 'mandiri'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _bankInfoCtrl,
                          maxLines: 3,
                          style: const TextStyle(fontSize: 11.8),
                          decoration: const InputDecoration(
                            labelText: 'Data Nomor Rekening & Atas Nama (1 baris per bank)',
                            hintText: 'Bank BRI 6670 0101 5597 536 a.n. ETIK PURWANINGSIH',
                            prefixIcon: Icon(Icons.account_balance_rounded, size: 19),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Protokol & Ukuran Stiker Barcode / Harga Rak', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: PosPillChip(
                                label: 'ESC/POS Thermal',
                                selected: _labelProtocol == 'escpos',
                                color: accent,
                                compact: true,
                                onTap: () => setState(() => _labelProtocol = 'escpos'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: PosPillChip(
                                label: 'TSPL Label Gap',
                                selected: _labelProtocol == 'tspl',
                                color: const Color(0xFF0284C7),
                                compact: true,
                                onTap: () => setState(() => _labelProtocol = 'tspl'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final sz in const ['30x20', '40x30', '50x35', '58x40'])
                              PosPillChip(
                                label: '$sz mm',
                                selected: _labelSize == sz,
                                color: const Color(0xFF4F46E5),
                                compact: true,
                                onTap: () => setState(() => _labelSize = sz),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Format Barcode Timbangan Digital (EAN-13)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 10),
                        for (final m in const [
                          (id: 'weight', title: 'Berat dalam Gram (Standar)', desc: 'Label timbangan berisi kode buah + berat gram'),
                          (id: 'price10', title: 'Harga Total (×10)', desc: 'Label timbangan berisi harga kelipatan Rp 10'),
                          (id: 'price100', title: 'Harga Total (×100)', desc: 'Label timbangan berisi harga kelipatan Rp 100'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: NfPressScale(
                              onTap: () => setState(() => _scaleMode = m.id),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: _scaleMode == m.id
                                      ? const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.08)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _scaleMode == m.id
                                        ? const Color(0xFF0284C7)
                                        : muted.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _scaleMode == m.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                      color: _scaleMode == m.id ? const Color(0xFF0284C7) : muted,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(m.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                                          Text(m.desc, style: TextStyle(fontSize: 11, color: muted)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ] else ...[
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Program Poin Loyalitas Member', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 6),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Aktifkan Poin Member', style: TextStyle(fontSize: 13.4, fontWeight: FontWeight.w800)),
                          subtitle: Text('Member mendapat poin otomatis tiap transaksi lunas', style: TextStyle(fontSize: 11.2, color: muted)),
                          value: _pointsEnabled,
                          onChanged: (v) => setState(() => _pointsEnabled = v),
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Kecualikan Barang Obral', style: TextStyle(fontSize: 13.4, fontWeight: FontWeight.w800)),
                          subtitle: Text('Item promo obral tidak dihitung poin', style: TextStyle(fontSize: 11.2, color: muted)),
                          value: _pointsExcludeObral,
                          onChanged: (v) => setState(() => _pointsExcludeObral = v),
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Tampilkan Katalog Tukar Poin di Customer', style: TextStyle(fontSize: 13.4, fontWeight: FontWeight.w800)),
                          subtitle: Text('Pelanggan dapat menukar poin ke voucher/buah gratis di aplikasi', style: TextStyle(fontSize: 11.2, color: muted)),
                          value: _showPointRewardsCatalog,
                          onChanged: (v) => setState(() => _showPointRewardsCatalog = v),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _rpPerPtCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'Rp / 1 Poin'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _redeemUnitCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'Unit Tukar'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _redeemRpCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'Nilai (Rp)'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _maxRedeemPctCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Maks. Potong Poin per Transaksi (%)',
                            hintText: '50',
                            suffixText: '%',
                            prefixIcon: Icon(Icons.percent_rounded, size: 19),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.09),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.auto_awesome_rounded, size: 18, color: Color(0xFFD97706)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Simulasi: Belanja Rp 100.000 = dapat $samplePts Poin • $redeemUnit Poin = potongan ${formatRupiah(redeemRp)} (maks. $maxRedeemPct% dari total nota).',
                                  style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700, color: muted, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Diskon Otomatis Member (Kasir & Struk)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text('Potongan otomatis saat kasir memilih pembeli Member.', style: TextStyle(fontSize: 11.4, color: muted)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final d in const [
                              (id: 'none', l: 'Tidak Aktif'),
                              (id: 'percent', l: 'Persen (%)'),
                              (id: 'nominal', l: 'Nominal (Rp)'),
                            ])
                              PosPillChip(
                                label: d.l,
                                selected: _memberDiscType == d.id,
                                color: const Color(0xFFDB2777),
                                compact: true,
                                onTap: () => setState(() => _memberDiscType = d.id),
                              ),
                          ],
                        ),
                        if (_memberDiscType != 'none') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _memberDiscValCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: _memberDiscType == 'percent'
                                  ? 'Besaran Diskon Member (%)'
                                  : 'Potongan Tetap Member (Rp)',
                              prefixText: _memberDiscType == 'nominal' ? 'Rp ' : null,
                              suffixText: _memberDiscType == 'percent' ? '%' : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.all(15),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Gratis Ongkir Katalog Online', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text('Isi 0 jika tidak ingin mengaktifkan promo gratis ongkir otomatis.', style: TextStyle(fontSize: 11.4, color: muted)),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _freeShipCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Minimal Belanja Gratis Ongkir',
                            prefixText: 'Rp ',
                            prefixIcon: Icon(Icons.local_shipping_outlined, size: 19),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(18, 10, 18, bottomPad + 14),
            decoration: BoxDecoration(
              color: isDark ? NfColors.surfaceDark : Colors.white,
              border: Border(top: BorderSide(color: muted.withValues(alpha: 0.16))),
            ),
            child: PosGradientButton(
              label: 'Simpan Pengaturan Toko',
              icon: Icons.check_circle_rounded,
              colors: const [accent, Color(0xFF15803D)],
              loading: _saving,
              onTap: _save,
            ),
          ),
        ],
      ),
    );
  }
}

class _BankSelectTile extends StatelessWidget {
  const _BankSelectTile({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: isDark ? 0.28 : 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? color : muted.withValues(alpha: 0.25),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PosSquircleIcon(icon: Icons.qr_code_2_rounded, color: color, size: 34, iconSize: 18, radius: 10),
                const Spacer(),
                if (selected) Icon(Icons.check_circle_rounded, color: color, size: 20),
              ],
            ),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
            Text(subtitle, style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 2. BANNER STUDIO KATALOG PELANGGAN (1:1 WYSIWYG DENGAN APLIKASI CUSTOMER)
// ============================================================================
class PosBannerStudioSheet extends StatefulWidget {
  const PosBannerStudioSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosBannerStudioSheet(vm: vm),
      );

  @override
  State<PosBannerStudioSheet> createState() => _PosBannerStudioSheetState();
}

class _PosBannerStudioSheetState extends State<PosBannerStudioSheet> {
  late List<Map<String, dynamic>> _slides;
  late String _bannerSize;
  late int _autoplaySec;
  late bool _promoActive;
  late final TextEditingController _tickerCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _slides = widget.vm.settings.promoSlides
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _bannerSize = widget.vm.settings.bannerSize;
    _autoplaySec = widget.vm.settings.bannerAutoplaySec;
    _promoActive = widget.vm.settings.promoActive;
    _tickerCtrl = TextEditingController(text: widget.vm.settings.catalogTicker);
  }

  @override
  void dispose() {
    _tickerCtrl.dispose();
    super.dispose();
  }

  double get _previewHeight {
    switch (_bannerSize) {
      case 'compact':
        return 146;
      case 'large':
        return 206;
      default:
        return 178;
    }
  }

  Future<void> _saveAll({bool silent = false}) async {
    setState(() => _saving = true);
    try {
      await widget.vm.patchStoreSettingsSafe({
        'promoSlides': _slides,
        'bannerSize': _bannerSize,
        'bannerAutoplaySec': _autoplaySec,
        'promoActive': _promoActive,
        'catalogTicker': _tickerCtrl.text.trim(),
      });
      if (mounted && !silent) {
        PosToast.show(context, 'Banner & Pengumuman Katalog diperbarui!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _duplicateSlide(int index) {
    final copy = Map<String, dynamic>.from(_slides[index]);
    copy['title'] = '${asStr(copy['title'], 'Promo')} (Salinan)';
    setState(() => _slides.insert(index + 1, copy));
    _saveAll();
  }

  void _moveSlide(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _slides.length) return;
    setState(() {
      final item = _slides.removeAt(index);
      _slides.insert(target, item);
    });
    _saveAll(silent: true);
  }

  Future<void> _editSlide([int? idx]) async {
    final cur = idx != null ? _slides[idx] : <String, dynamic>{};
    final titleCtrl = TextEditingController(text: asStr(cur['title']));
    final descCtrl = TextEditingController(text: asStr(cur['desc'], asStr(cur['subtitle'])));
    final badgeCtrl = TextEditingController(text: asStr(cur['badge'], 'Promo Spesial'));
    final ctaCtrl = TextEditingController(
      text: cur.containsKey('ctaText') ? asStr(cur['ctaText']) : 'Ambil Promo ini!',
    );
    final chipCtrl = TextEditingController(text: asStr(cur['promoChip']));
    final actionTargetCtrl = TextEditingController(text: asStr(cur['actionTarget']));

    var theme = _normalizeBannerTheme(asStr(cur['theme'], 'green'));
    var visualMode = _resolveSlideMode(cur);
    var actionType = asStr(cur['actionType'], 'catalog').toLowerCase();
    var imgUrl = asStr(cur['imgData'], asStr(cur['imgUrl'], asStr(cur['img'])));
    var bgPosX = _asDoubleVal(cur['bgPosX'], 50.0).clamp(0.0, 100.0);
    var bgPosY = _asDoubleVal(cur['bgPosY'], 50.0).clamp(0.0, 100.0);
    var bgZoom = _asDoubleVal(cur['bgZoom'], 100.0).clamp(100.0, 180.0);
    var cutoutScale = _asDoubleVal(cur['cutoutScale'], 108.0).clamp(55.0, 165.0);
    var cutoutOffsetY = _asDoubleVal(cur['cutoutOffsetY'], 0.0).clamp(-30.0, 30.0);
    var autoOnlyObral = cur['autoOnlyWhenObral'] == true;
    var startDateStr = asStr(cur['startDate']);
    var endDateStr = asStr(cur['endDate']);
    var uploading = false;

    final activeProducts = widget.vm.products
        .where((p) => p.active && !p.isHiddenInternal)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final saved = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          final hasImg = imgUrl.trim().isNotEmpty;

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.94,
            maxChildSize: 0.97,
            minChildSize: 0.60,
            builder: (_, sc) => ListView(
              controller: sc,
              padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + bottomPad + 28),
              children: [
                _SettingsHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.auto_awesome_rounded, color: Color(0xFFEA580C)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            idx == null ? 'Buat Slide Banner Baru' : 'Edit Slide Banner #${idx + 1}',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text('Pratinjau 1:1 sama persis dengan layar HP Pelanggan', style: TextStyle(fontSize: 11.2, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 14),

                // LIVE PREVIEW BANNER 1:1 CUSTOMER
                _LiveBannerPreviewCard(
                  title: titleCtrl.text,
                  desc: descCtrl.text,
                  badge: badgeCtrl.text,
                  ctaText: ctaCtrl.text,
                  promoChip: chipCtrl.text,
                  theme: theme,
                  visualMode: visualMode,
                  imgUrl: imgUrl,
                  bgPosX: bgPosX,
                  bgPosY: bgPosY,
                  bgZoom: bgZoom,
                  cutoutScale: cutoutScale,
                  cutoutOffsetY: cutoutOffsetY,
                  height: _previewHeight,
                ),
                const SizedBox(height: 14),

                // 1. MODE TAMPILAN BANNER
                Text('1. Mode Tampilan Foto', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final m in const [
                      (id: 'bg_overlay', l: 'Menyatu Kanan', sub: 'Foto biasa (Rekomendasi)', ic: Icons.gradient_rounded),
                      (id: 'poster', l: 'Full Flyer', sub: 'Desain utuh 16:9', ic: Icons.crop_16_9_rounded),
                      (id: 'cutout', l: 'PNG Kanan', sub: 'PNG tanpa latar', ic: Icons.view_sidebar_rounded),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: NfPressScale(
                            onTap: () => setS(() => visualMode = m.id),
                            child: AnimatedContainer(
                              duration: NfMotion.d(NfMotion.fast),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                              decoration: BoxDecoration(
                                color: visualMode == m.id
                                    ? const Color(0xFFEA580C).withValues(alpha: isDark ? 0.25 : 0.10)
                                    : (isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF6F7F6)),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: visualMode == m.id
                                      ? const Color(0xFFEA580C)
                                      : muted.withValues(alpha: 0.20),
                                  width: visualMode == m.id ? 1.6 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(m.ic, size: 20, color: visualMode == m.id ? const Color(0xFFEA580C) : muted),
                                  const SizedBox(height: 4),
                                  Text(
                                    m.l,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w900,
                                      color: visualMode == m.id ? const Color(0xFFEA580C) : null,
                                    ),
                                  ),
                                  Text(
                                    m.sub,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 9.2, color: muted),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 12),
                // PILIH / GANTI FOTO DARI GALERI
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: uploading
                            ? null
                            : () async {
                                final x = await ImagePicker().pickImage(
                                  source: ImageSource.gallery,
                                  maxWidth: 1280,
                                  imageQuality: 84,
                                );
                                if (x == null) return;
                                setS(() => uploading = true);
                                try {
                                  final b = await x.readAsBytes();
                                  final url = await widget.vm.uploadBannerImage(b);
                                  setS(() => imgUrl = url);
                                } catch (e) {
                                  if (ctx.mounted) {
                                    PosToast.show(ctx, 'Gagal unggah foto: $e', isError: true);
                                  }
                                } finally {
                                  setS(() => uploading = false);
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: uploading
                            ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8)
                            : const Icon(Icons.photo_library_rounded, size: 19),
                        label: Text(
                          uploading
                              ? 'Mengunggah foto...'
                              : (imgUrl.isEmpty ? 'Pilih Foto / Flyer dari Galeri' : 'Ganti Foto / Flyer'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (hasImg) ...[
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => setS(() => imgUrl = ''),
                        icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                        tooltip: 'Hapus Foto',
                      ),
                    ],
                  ],
                ),

                // AMBIL CEPAT FOTO DARI PRODUK KATALOG
                if (activeProducts.any((p) => p.imgUrl.isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  Text('Atau pakai cepat foto buah dari katalog:', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 62,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final prod in activeProducts.where((p) => p.imgUrl.isNotEmpty).take(25))
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () => setS(() => imgUrl = prod.imgUrl),
                              child: Container(
                                width: 62,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: imgUrl == prod.imgUrl
                                        ? const Color(0xFFEA580C)
                                        : muted.withValues(alpha: 0.25),
                                    width: imgUrl == prod.imgUrl ? 2 : 1,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Image.network(
                                  prod.imgUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported_outlined, size: 18),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // SLIDER PENYESUAIAN POSISI & ZOOM FOTO (IDENTIK CUSTOMER & WEB POS)
                if (hasImg && visualMode == 'bg_overlay') ...[
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    radius: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.tune_rounded, size: 16, color: Color(0xFF0F766E)),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text('Atur Zoom & Posisi Foto Menyatu', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
                            ),
                            TextButton(
                              onPressed: () => setS(() {
                                bgZoom = 100;
                                bgPosX = 50;
                                bgPosY = 50;
                              }),
                              child: const Text('Reset', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                        _SliderRow(
                          label: 'Zoom Foto',
                          valueText: '${bgZoom.round()}%',
                          value: bgZoom,
                          min: 100,
                          max: 180,
                          onChanged: (v) => setS(() => bgZoom = v),
                        ),
                        _SliderRow(
                          label: 'Geser Kiri–Kanan',
                          valueText: '${bgPosX.round()}%',
                          value: bgPosX,
                          min: 0,
                          max: 100,
                          onChanged: (v) => setS(() => bgPosX = v),
                        ),
                        _SliderRow(
                          label: 'Geser Atas–Bawah',
                          valueText: '${bgPosY.round()}%',
                          value: bgPosY,
                          min: 0,
                          max: 100,
                          onChanged: (v) => setS(() => bgPosY = v),
                        ),
                      ],
                    ),
                  ),
                ],
                if (hasImg && visualMode == 'cutout') ...[
                  const SizedBox(height: 12),
                  PosCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    radius: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.tune_rounded, size: 16, color: Color(0xFF0F766E)),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text('Atur Ukuran & Tinggi PNG Kanan', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900)),
                            ),
                            TextButton(
                              onPressed: () => setS(() {
                                cutoutScale = 108;
                                cutoutOffsetY = 0;
                              }),
                              child: const Text('Reset', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                        _SliderRow(
                          label: 'Skala PNG',
                          valueText: '${cutoutScale.round()}%',
                          value: cutoutScale,
                          min: 55,
                          max: 165,
                          onChanged: (v) => setS(() => cutoutScale = v),
                        ),
                        _SliderRow(
                          label: 'Posisi Vertikal',
                          valueText: '${cutoutOffsetY.round()}px',
                          value: cutoutOffsetY,
                          min: -30,
                          max: 30,
                          onChanged: (v) => setS(() => cutoutOffsetY = v),
                        ),
                      ],
                    ),
                  ),
                ],

                // 2. 7 WARNA TEMA PERSIS CUSTOMER
                const SizedBox(height: 14),
                Text('2. Warna Tema Banner (1:1 Customer)', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final c in const [
                        (id: 'green', l: 'Segar'),
                        (id: 'teal', l: 'Botani'),
                        (id: 'amber', l: 'Durian'),
                        (id: 'red', l: 'Merah'),
                        (id: 'berry', l: 'Berry'),
                        (id: 'blue', l: 'Biru'),
                        (id: 'brown', l: 'Cokelat'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: NfPressScale(
                            onTap: () => setS(() => theme = c.id),
                            child: Column(
                              children: [
                                AnimatedContainer(
                                  duration: NfMotion.d(NfMotion.fast),
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        _bannerThemeStart(c.id),
                                        Color.lerp(_bannerThemeStart(c.id), NfColors.obsidian, 0.32)!,
                                      ],
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: theme == c.id ? Colors.white : Colors.transparent,
                                      width: 3,
                                    ),
                                    boxShadow: theme == c.id
                                        ? [BoxShadow(color: _bannerThemeStart(c.id).withValues(alpha: 0.45), blurRadius: 10)]
                                        : null,
                                  ),
                                  child: theme == c.id
                                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 19)
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  c.l,
                                  style: TextStyle(
                                    fontSize: 10.4,
                                    fontWeight: theme == c.id ? FontWeight.w900 : FontWeight.w600,
                                    color: theme == c.id ? _bannerThemeStart(c.id) : muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // 3. TEKS & TOMBOL PROMO
                const SizedBox(height: 14),
                Text('3. Teks, Tombol CTA & Label Promo', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                TextField(
                  controller: titleCtrl,
                  onChanged: (_) => setS(() {}),
                  decoration: InputDecoration(
                    labelText: visualMode == 'poster' ? 'Nama Flyer (Catatan Admin) *' : 'Judul Promo *',
                    hintText: 'Contoh: 3 Pak Anggur Muscat hanya 100k!',
                    prefixIcon: const Icon(Icons.campaign_outlined, size: 19),
                  ),
                ),
                if (visualMode != 'poster') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Subjudul / Keterangan',
                      hintText: 'Klik banner ini sebelum kehabisan.',
                      prefixIcon: Icon(Icons.short_text_rounded, size: 19),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: badgeCtrl,
                          onChanged: (_) => setS(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Badge Atas',
                            hintText: 'Promo Spesial',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: ctaCtrl,
                          onChanged: (_) => setS(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Tombol Putih CTA',
                            hintText: 'Ambil Promo ini!',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: chipCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Chip Kuning Pojok Kanan Atas (Opsional)',
                      hintText: 'Contoh: HEMAT 20% (kosongkan jika tidak perlu)',
                      prefixIcon: Icon(Icons.bolt_rounded, size: 19, color: Color(0xFFD97706)),
                    ),
                  ),
                ],

                // 4. AKSI SAAT BANNER DIKETUK (IDENTIK _handleBannerTap CUSTOMER)
                const SizedBox(height: 14),
                Text('4. Aksi Saat Pelanggan Mengetuk Banner', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in const [
                      (id: 'catalog', l: 'Katalog'),
                      (id: 'obral', l: 'Obral / Promo'),
                      (id: 'parcel', l: 'Pesan Parsel'),
                      (id: 'category', l: 'Kategori'),
                      (id: 'product', l: 'Produk Tertentu'),
                      (id: 'search', l: 'Cari Buah'),
                      (id: 'whatsapp', l: 'Chat WA'),
                      (id: 'member_rewards', l: 'Tukar Poin'),
                    ])
                      PosPillChip(
                        label: a.l,
                        selected: actionType == a.id,
                        color: const Color(0xFF0F766E),
                        compact: true,
                        onTap: () => setS(() {
                          actionType = a.id;
                          if (a.id == 'category' && actionTargetCtrl.text.trim().isEmpty) {
                            actionTargetCtrl.text = 'Durian';
                          }
                        }),
                      ),
                  ],
                ),
                if (actionType == 'category') ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in const ['Durian', 'Buah Lokal', 'Buah Impor', 'Aneka Jus', 'Buah Potong'])
                        PosPillChip(
                          label: cat,
                          selected: actionTargetCtrl.text.toLowerCase().contains(cat.toLowerCase()),
                          color: const Color(0xFFEA580C),
                          compact: true,
                          onTap: () => setS(() => actionTargetCtrl.text = cat),
                        ),
                    ],
                  ),
                ],
                if (actionType == 'product' && activeProducts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: activeProducts.any((p) => p.id == actionTargetCtrl.text)
                        ? actionTargetCtrl.text
                        : activeProducts.first.id,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pilih Produk Tujuan',
                      prefixIcon: Icon(Icons.shopping_bag_outlined, size: 19),
                    ),
                    items: activeProducts
                        .map((p) => DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setS(() => actionTargetCtrl.text = v);
                    },
                  ),
                ],
                if (actionType == 'search') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: actionTargetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Kata Kunci Buah yang Dicari',
                      hintText: 'Contoh: Anggur Muscat / Durian / Alpukat',
                      prefixIcon: Icon(Icons.search_rounded, size: 19),
                    ),
                  ),
                ],
                if (actionType == 'whatsapp') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: actionTargetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Teks Pesan WhatsApp Otomatis',
                      hintText: 'Halo NutriFresh, saya mau ambil promo ini!',
                      prefixIcon: Icon(Icons.chat_outlined, size: 19),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hanya tampil saat ada stok Obral', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  subtitle: Text('Cocok untuk banner Flash Sale / Cuci Gudang', style: TextStyle(fontSize: 11, color: muted)),
                  value: autoOnlyObral,
                  onChanged: (v) => setS(() => autoOnlyObral = v),
                ),
                const SizedBox(height: 6),
                Text('5. Jadwal Tampil Banner (Opsional)', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: DateTime.tryParse(startDateStr) ?? DateTime.now(),
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null) {
                            setS(() => startDateStr = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                          }
                        },
                        icon: const Icon(Icons.event_available_rounded, size: 16),
                        label: Text(
                          startDateStr.isEmpty ? 'Mulai (Selalu)' : 'Mulai: $startDateStr',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: DateTime.tryParse(endDateStr) ?? DateTime.now().add(const Duration(days: 7)),
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null) {
                            setS(() => endDateStr = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                          }
                        },
                        icon: const Icon(Icons.event_busy_rounded, size: 16),
                        label: Text(
                          endDateStr.isEmpty ? 'Akhir (Selalu)' : 'Akhir: $endDateStr',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (startDateStr.isNotEmpty || endDateStr.isNotEmpty)
                      IconButton(
                        onPressed: () => setS(() {
                          startDateStr = '';
                          endDateStr = '';
                        }),
                        icon: const Icon(Icons.clear_rounded, size: 18, color: NfColors.danger),
                      ),
                  ],
                ),

                const SizedBox(height: 14),
                PosGradientButton(
                  label: idx == null ? 'Tambahkan Slide ke Katalog' : 'Simpan Perubahan Slide',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFFEA580C), Color(0xFFD97706)],
                  onTap: () {
                    if (titleCtrl.text.trim().isEmpty && imgUrl.trim().isEmpty) {
                      PosToast.show(ctx, 'Isi judul promo atau pilih foto flyer terlebih dahulu.', isError: true);
                      return;
                    }
                    if (actionType == 'product' && actionTargetCtrl.text.trim().isEmpty && activeProducts.isNotEmpty) {
                      actionTargetCtrl.text = activeProducts.first.id;
                    }
                    Navigator.pop(ctx, true);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );

    if (saved == true) {
      final needsTarget = const ['category', 'product', 'search', 'whatsapp'].contains(actionType);
      final item = <String, dynamic>{
        ...cur,
        'title': titleCtrl.text.trim().isEmpty ? 'Promo Spesial' : titleCtrl.text.trim(),
        'desc': descCtrl.text.trim(),
        'badge': badgeCtrl.text.trim(),
        'ctaText': ctaCtrl.text.trim(),
        'promoChip': chipCtrl.text.trim(),
        'theme': theme,
        'visualMode': visualMode,
        'hideTextOverlay': visualMode == 'poster',
        'bgPosX': bgPosX.round(),
        'bgPosY': bgPosY.round(),
        'bgZoom': bgZoom.round(),
        'cutoutScale': cutoutScale.round(),
        'cutoutOffsetY': cutoutOffsetY.round(),
        'actionType': actionType,
        'actionTarget': needsTarget ? actionTargetCtrl.text.trim() : '',
        'autoOnlyWhenObral': autoOnlyObral,
        'startDate': startDateStr,
        'endDate': endDateStr,
        'imgUrl': imgUrl,
        'imgData': imgUrl,
        'active': cur['active'] != false,
      };
      setState(() {
        if (idx != null) {
          _slides[idx] = item;
        } else {
          _slides.add(item);
        }
      });
      await _saveAll();
    }
    titleCtrl.dispose();
    descCtrl.dispose();
    badgeCtrl.dispose();
    ctaCtrl.dispose();
    chipCtrl.dispose();
    actionTargetCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFEA580C);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
        children: [
          _SettingsHandle(muted: muted),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.photo_size_select_actual_rounded, color: accent, size: 44, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Banner Studio (${_slides.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                    Text('Pratinjau & pengaturan 1:1 sama dengan Katalog Pelanggan', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              NfPressScale(
                onTap: () => _editSlide(),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [accent, Color(0xFFD97706)]),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 17),
                      SizedBox(width: 4),
                      Text('Slide', style: TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // KARTU PENGATURAN GLOBAL BANNER + PITA TICKER PENGUMUMAN
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tampilkan Banner Promo di Katalog', style: TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900)),
                  subtitle: Text('Matikan sementara untuk menyembunyikan semua banner di HP Customer', style: TextStyle(fontSize: 11, color: muted)),
                  value: _promoActive,
                  onChanged: (v) {
                    setState(() => _promoActive = v);
                    _saveAll();
                  },
                ),
                const Divider(height: 14),
                const Text('Pita Pengumuman Berjalan (Catalog Ticker)', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tickerCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Teks Pengumuman Berjalan',
                          hintText: 'Misal: Durian Montong baru turun hari ini! Pengiriman mulai 08.00 WIB',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : () => _saveAll(),
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Ukuran Banner di Beranda Customer', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final sz in const [
                      (id: 'compact', l: 'Ringkas'),
                      (id: 'normal', l: 'Normal'),
                      (id: 'large', l: 'Besar'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: PosPillChip(
                            label: sz.l,
                            selected: _bannerSize == sz.id,
                            color: accent,
                            compact: true,
                            onTap: () {
                              setState(() => _bannerSize = sz.id);
                              _saveAll();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Kecepatan Ganti Slide Otomatis', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final sec in const [4, 5, 7, 10])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: PosPillChip(
                            label: '$sec dtk',
                            selected: _autoplaySec == sec,
                            color: const Color(0xFF0F766E),
                            compact: true,
                            onTap: () {
                              setState(() => _autoplaySec = sec);
                              _saveAll();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.tips_and_updates_rounded, size: 16, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Foto buah biasa pakai mode "Menyatu Kanan" agar menyatu halus dengan warna tema. Full Flyer gunakan rasio 16:9 (1200×640 px).',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          if (_slides.isEmpty)
            const PosEmptyCard(
              icon: Icons.image_outlined,
              title: 'Belum ada banner promo kustom',
              subtitle: 'Ketuk "+ Slide" di kanan atas untuk membuat banner promo atau upload flyer.',
              color: accent,
            )
          else
            for (var i = 0; i < _slides.length; i++) ...[
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 22,
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: () => _editSlide(i),
                      child: _LiveBannerPreviewCard(
                        title: asStr(_slides[i]['title'], 'Promo'),
                        desc: asStr(_slides[i]['desc'], asStr(_slides[i]['subtitle'])),
                        badge: asStr(_slides[i]['badge']),
                        ctaText: asStr(_slides[i]['ctaText']),
                        promoChip: asStr(_slides[i]['promoChip']),
                        theme: asStr(_slides[i]['theme'], 'green'),
                        visualMode: _resolveSlideMode(_slides[i]),
                        imgUrl: asStr(_slides[i]['imgUrl'], asStr(_slides[i]['imgData'])),
                        bgPosX: _asDoubleVal(_slides[i]['bgPosX'], 50.0),
                        bgPosY: _asDoubleVal(_slides[i]['bgPosY'], 50.0),
                        bgZoom: _asDoubleVal(_slides[i]['bgZoom'], 100.0),
                        cutoutScale: _asDoubleVal(_slides[i]['cutoutScale'], 108.0),
                        cutoutOffsetY: _asDoubleVal(_slides[i]['cutoutOffsetY'], 0.0),
                        height: 164,
                        dimmed: _slides[i]['active'] == false,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        PosStatusBadge(
                          label: 'Slide #${i + 1}',
                          color: _slides[i]['active'] == false ? muted : accent,
                          compact: true,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _visualModeLabel(_resolveSlideMode(_slides[i])),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Switch.adaptive(
                          value: _slides[i]['active'] != false,
                          onChanged: (v) {
                            setState(() => _slides[i]['active'] = v);
                            _saveAll(silent: true);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (_slides.length > 1) ...[
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            onPressed: i == 0 ? null : () => _moveSlide(i, -1),
                            icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                            tooltip: 'Geser ke Atas',
                          ),
                          const SizedBox(width: 4),
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            onPressed: i == _slides.length - 1 ? null : () => _moveSlide(i, 1),
                            icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                            tooltip: 'Geser ke Bawah',
                          ),
                          const Spacer(),
                        ] else
                          const Spacer(),
                        IconButton.filledTonal(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _duplicateSlide(i),
                          icon: const Icon(Icons.copy_all_rounded, size: 17),
                          tooltip: 'Duplikat Slide',
                        ),
                        const SizedBox(width: 6),
                        NfPressScale(
                          onTap: () => _editSlide(i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: isDark ? 0.22 : 0.10),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_rounded, size: 15, color: accent),
                                SizedBox(width: 5),
                                Text('Edit', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: accent)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        NfPressScale(
                          onTap: () async {
                            final ok = await NfMotion.showSmoothSheet<bool>(
                              context: context,
                              builder: (ctx) => Padding(
                                padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.paddingOf(ctx).bottom + 24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text('Hapus Slide #${i + 1}?', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                                    const SizedBox(height: 6),
                                    Text('Banner "${asStr(_slides[i]['title'], 'Promo')}" akan dihapus dari Katalog Customer.', style: TextStyle(fontSize: 12.2, color: muted)),
                                    const SizedBox(height: 16),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () => Navigator.pop(ctx, false),
                                            child: const Text('Batal'),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: PosGradientButton(
                                            label: 'Hapus',
                                            icon: Icons.delete_outline_rounded,
                                            colors: const [Color(0xFFDC2626), Color(0xFFB91C1C)],
                                            height: 44,
                                            onTap: () => Navigator.pop(ctx, true),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (ok == true) {
                              setState(() => _slides.removeAt(i));
                              _saveAll();
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              color: NfColors.danger.withValues(alpha: isDark ? 0.20 : 0.09),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.delete_outline_rounded, size: 15, color: NfColors.danger),
                                SizedBox(width: 4),
                                Text('Hapus', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: NfColors.danger)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          if (_saving)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: NfFruitMorphLoader(size: 26)),
            ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? NfColors.mutedDark
        : NfColors.mutedLight;
    return Column(
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w700, color: muted)),
            const Spacer(),
            Text(valueText, style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: Color(0xFF0F766E))),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: const Color(0xFF0F766E),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 3. KEAMANAN PIN OWNER, STORAGE CLEANUP & BACKUP DATABASE PENUH (STRICT OWNER)
// ============================================================================
class PosOwnerMaintenanceSheet extends StatefulWidget {
  const PosOwnerMaintenanceSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosOwnerMaintenanceSheet(vm: vm),
      );

  @override
  State<PosOwnerMaintenanceSheet> createState() => _PosOwnerMaintenanceSheetState();
}

class _PosOwnerMaintenanceSheetState extends State<PosOwnerMaintenanceSheet> {
  late final TextEditingController _emailCtrl;
  final _pinCtrl = TextEditingController();
  bool _showPin = false;
  Map<String, dynamic> _stats = const {};
  bool _loadingStats = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.vm.profile?.email ?? '');
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() => _loadingStats = true);
    final st = await widget.vm.loadStorageStats();
    if (mounted) {
      setState(() {
        _stats = st;
        _loadingStats = false;
      });
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _updatePin() async {
    if (_pinCtrl.text.trim().length < 4) {
      PosToast.show(context, 'PIN Owner minimal 4 digit angka.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.vm.changeOwnerPin(
        newPin: _pinCtrl.text.trim(),
        newOwnerEmail: _emailCtrl.text.trim(),
      );
      if (mounted) {
        _pinCtrl.clear();
        PosToast.show(context, 'Email & PIN Owner berhasil diperbarui!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final data = await widget.vm.fetchFullBackupPayload();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final fname = 'Backup_NutriFresh_${todayStrWib()}.json';
      final shareText = 'Backup penuh database NutriFresh (${todayStrWib()})';
      final saved = await nfDownloadDocumentBytes(
        bytes,
        fileName: fname,
        mimeType: 'application/json',
      );
      await widget.vm.markBackupCompleted();
      if (mounted) {
        NfMotion.success();
        await showPosDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: shareText,
          title: 'Backup JSON Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal unduh backup: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cleanup({required bool proofs, int months = 6}) async {
    final ok = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) {
        final muted = Theme.of(ctx).brightness == Brightness.dark
            ? NfColors.mutedDark
            : NfColors.mutedLight;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.paddingOf(ctx).bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                proofs ? 'Bersihkan Bukti Bayar > $months Bulan?' : 'Bersihkan Foto Order > 30 Hari?',
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                'Data transaksi & nominal keuangan tetap utuh 100%. Hanya file foto lama yang dihapus untuk menghemat ruang cloud.',
                style: TextStyle(fontSize: 12.2, color: muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PosGradientButton(
                      label: 'Bersihkan',
                      icon: Icons.cleaning_services_rounded,
                      colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                      height: 44,
                      onTap: () => Navigator.pop(ctx, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.vm.runStorageCleanup(proofs: proofs, periodValue: proofs ? months : 30);
      await _loadStats();
      if (mounted) {
        PosToast.show(
          context,
          proofs
              ? 'Bukti bayar lama (> $months bulan) dibersihkan!'
              : 'Foto timbang & chat lama (> 30 hari) dibersihkan!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF4F46E5);

    final txTotal = asInt(_stats['transactions_total']);
    final invTotal = asInt(_stats['inventory_total']);
    final auditTotal = asInt(_stats['audit_logs_total']);
    final errTotal = asInt(_stats['error_logs_total']);
    final proofsTotal = asInt(_stats['proofs_total']);
    final proofs6m = asInt(_stats['proofs_older_6m']);
    final proofs12m = asInt(_stats['proofs_older_12m']);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 30,
        ),
        children: [
          _SettingsHandle(muted: muted),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.admin_panel_settings_rounded, color: accent, size: 44, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Keamanan & Backup Owner', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                    Text('Ubah PIN Owner, rapikan storage & unduh cadangan data', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 16),

          // 1. KARTU UBAH PIN OWNER
          PosCard(
            padding: const EdgeInsets.all(15),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    PosSquircleIcon(icon: Icons.lock_reset_rounded, color: accent, size: 36, iconSize: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Ubah PIN Strict Owner', style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'PIN ini mengunci akses HPP/Modal, Laba Bersih, Prive Owner & Jejak Audit.',
                  style: TextStyle(fontSize: 11.4, color: muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Gmail Owner Utama',
                    prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: !_showPin,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: 'PIN Owner Baru (4–8 digit)',
                    prefixIcon: const Icon(Icons.pin_rounded, size: 19),
                    suffixIcon: IconButton(
                      icon: Icon(_showPin ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setState(() => _showPin = !_showPin),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                PosGradientButton(
                  label: 'Perbarui PIN Owner',
                  icon: Icons.verified_user_rounded,
                  colors: const [accent, Color(0xFF3730A3)],
                  height: 46,
                  loading: _busy,
                  onTap: _updatePin,
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          // 2. KARTU PEMELIHARAAN STORAGE CLOUD (6 METRIK AKURAT PERSIS WEB POS)
          PosCard(
            padding: const EdgeInsets.all(15),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.cloud_done_rounded, color: Color(0xFFD97706), size: 36, iconSize: 18),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('Kebersihan Storage Cloud', style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _loadStats,
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_loadingStats)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Center(child: NfFruitMorphLoader(size: 24)),
                  )
                else
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.35,
                    children: [
                      _StorageStatTile(label: 'Total Transaksi', value: '$txTotal nota', color: const Color(0xFF0F766E)),
                      _StorageStatTile(label: 'Produk & Stok', value: '$invTotal item', color: const Color(0xFF0284C7)),
                      _StorageStatTile(label: 'Log Audit / Error', value: '$auditTotal / $errTotal', color: const Color(0xFF4F46E5)),
                      _StorageStatTile(label: 'Total Foto Bukti', value: '$proofsTotal file', color: const Color(0xFF7C3AED)),
                      _StorageStatTile(label: 'Bukti > 6 Bulan', value: '$proofs6m file', color: const Color(0xFFD97706)),
                      _StorageStatTile(label: 'Bukti > 12 Bulan', value: '$proofs12m file', color: NfColors.danger),
                    ],
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _cleanup(proofs: false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFD97706),
                          side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.45)),
                          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.cleaning_services_rounded, size: 15),
                        label: const Text('Foto >30Hr', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _cleanup(proofs: true, months: 6),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEA580C),
                          side: BorderSide(color: const Color(0xFFEA580C).withValues(alpha: 0.45)),
                          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.auto_delete_rounded, size: 15),
                        label: const Text('Bukti >6Bln', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _cleanup(proofs: true, months: 12),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NfColors.danger,
                          side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.delete_sweep_rounded, size: 15),
                        label: const Text('Bukti >12Bln', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          // 3. KARTU FULL BACKUP DATABASE (PASTEL CERAH & KONTRAS PENUH!)
          PosCard(
            padding: const EdgeInsets.all(15),
            radius: 20,
            tintColor: isDark
                ? Color.lerp(NfColors.cardDark, const Color(0xFF0F766E), 0.16)
                : Color.lerp(Colors.white, const Color(0xFF0F766E), 0.07),
            borderColor: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.34 : 0.24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    PosSquircleIcon(icon: Icons.backup_rounded, color: Color(0xFF0F766E), size: 36, iconSize: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Cadangan Database Penuh (JSON)', style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Ekspor seluruh produk, stok, transaksi, member & pengaturan ke file JSON agar bisa disimpan ke Google Drive / WhatsApp pribadi.',
                  style: TextStyle(fontSize: 11.6, color: muted, height: 1.4),
                ),
                const SizedBox(height: 12),
                PosGradientButton(
                  label: 'Unduh / Bagikan Backup JSON',
                  icon: Icons.download_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 46,
                  loading: _busy,
                  onTap: _exportBackup,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PosCard(
            padding: const EdgeInsets.all(15),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    PosSquircleIcon(icon: Icons.bug_report_rounded, color: NfColors.danger, size: 36, iconSize: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Diagnostik & Log Error Klien', style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Pantau catatan error terbaru dari HP pelanggan, kurir & perangkat kasir ($errTotal log tercatat).',
                  style: TextStyle(fontSize: 11.6, color: muted, height: 1.4),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => PosErrorLogsSheet.show(context, vm: widget.vm),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: NfColors.danger,
                    side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.receipt_long_rounded, size: 17),
                  label: const Text('Buka Log Error Sistem', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StorageStatTile extends StatelessWidget {
  const _StorageStatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: isDark ? 0.28 : 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }
}
