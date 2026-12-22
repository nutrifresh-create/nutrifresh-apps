import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

// ============================================================================
// HELPER BERSAMA (GRADASI TEMA BANNER & PREVIEW BANNER IDENTIK CUSTOMER APP)
// ============================================================================
List<Color> _bannerGradient(String theme) {
  switch (theme.toLowerCase()) {
    case 'amber':
      return const [Color(0xFF78350F), Color(0xFFB45309), Color(0xFFD97706)];
    case 'rose':
      return const [Color(0xFF881337), Color(0xFFBE123C), Color(0xFFE11D48)];
    case 'indigo':
      return const [Color(0xFF1E1B4B), Color(0xFF3730A3), Color(0xFF4F46E5)];
    case 'teal':
      return const [Color(0xFF042F2E), Color(0xFF0F766E), Color(0xFF0D9488)];
    default:
      return const [Color(0xFF0B3F3B), Color(0xFF0F766E), Color(0xFF15803D)];
  }
}

Color _bannerSwatch(String theme) => _bannerGradient(theme)[2];

String _visualModeLabel(String mode) {
  switch (mode) {
    case 'poster':
      return 'Full Flyer 16:9';
    case 'bg_overlay':
      return 'Latar Penuh + Teks';
    default:
      return 'Foto Kanan + Teks';
  }
}

/// Preview visual nyata Banner Promo (identik gaya Katalog Customer).
class _LiveBannerPreviewCard extends StatelessWidget {
  const _LiveBannerPreviewCard({
    required this.title,
    required this.desc,
    required this.badge,
    required this.theme,
    required this.visualMode,
    required this.imgUrl,
    this.height = 148,
    this.dimmed = false,
  });

  final String title;
  final String desc;
  final String badge;
  final String theme;
  final String visualMode;
  final String imgUrl;
  final double height;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final colors = _bannerGradient(theme);
    final hasImg = imgUrl.trim().isNotEmpty;
    final isPoster = hasImg && visualMode == 'poster';
    final isBgOverlay = hasImg && visualMode == 'bg_overlay';

    return Opacity(
      opacity: dimmed ? 0.52 : 1.0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Mode Full Flyer / Poster
              if (isPoster)
                Image.network(
                  imgUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 34),
                  ),
                ),

              // Mode Latar Penuh + Overlay Gelap Kiri agar teks terbaca
              if (isBgOverlay) ...[
                Image.network(
                  imgUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.black.withValues(alpha: 0.35),
                        Colors.black.withValues(alpha: 0.12),
                      ],
                    ),
                  ),
                ),
              ],

              // Mode Foto Buah Kanan + Teks Kiri
              if (!isPoster && !isBgOverlay && hasImg)
                Positioned(
                  right: -6,
                  top: 8,
                  bottom: 8,
                  width: 126,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.network(
                      imgUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),

              // Dekorasi lingkaran lembut di pojok
              if (!isPoster)
                Positioned(
                  right: -28,
                  top: -28,
                  child: IgnorePointer(
                    child: Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                ),

              // Teks Promo (disembunyikan pada Full Flyer)
              if (!isPoster)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    14,
                    (!isBgOverlay && hasImg) ? 124 : 16,
                    14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (badge.trim().isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            badge.trim().toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.8,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.7,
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
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          height: 1.18,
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
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Badge kecil kanan atas bila Full Flyer
              if (isPoster)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'FULL FLYER',
                      style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
            ],
          ),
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
  late final TextEditingController _subCtrl;
  late final TextEditingController _footerCtrl;
  late final TextEditingController _bankInfoCtrl;
  late final TextEditingController _rpPerPtCtrl;
  late final TextEditingController _redeemUnitCtrl;
  late final TextEditingController _redeemRpCtrl;
  late final TextEditingController _freeShipCtrl;
  late String _qrisBank;
  late String _scaleMode;
  late bool _pointsEnabled;
  late bool _pointsExcludeObral;
  int _tab = 0; // 0 = Toko & Struk, 1 = QRIS & Bank, 2 = Poin & Ongkir
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.vm.settings;
    _nameCtrl = TextEditingController(text: s.storeName);
    _addrCtrl = TextEditingController(text: s.storeAddress);
    _waCtrl = TextEditingController(text: s.waNumber);
    _subCtrl = TextEditingController(text: s.receiptHeaderSub);
    _footerCtrl = TextEditingController(text: s.receiptFooterText);
    _bankInfoCtrl = TextEditingController(text: s.bankTransferInfo);
    _rpPerPtCtrl = TextEditingController(text: '${s.pointsRpPerPoint}');
    _redeemUnitCtrl = TextEditingController(text: '${s.pointsRedeemUnit}');
    _redeemRpCtrl = TextEditingController(text: '${s.pointsRedeemRp}');
    _freeShipCtrl = TextEditingController(text: '${s.freeShippingMinOrder}');
    _qrisBank = s.qrisActiveBank;
    _scaleMode = s.scaleBarcodeMode;
    _pointsEnabled = s.pointsEnabled;
    _pointsExcludeObral = s.pointsExcludeObral;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _waCtrl.dispose();
    _subCtrl.dispose();
    _footerCtrl.dispose();
    _bankInfoCtrl.dispose();
    _rpPerPtCtrl.dispose();
    _redeemUnitCtrl.dispose();
    _redeemRpCtrl.dispose();
    _freeShipCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.vm.patchStoreSettingsSafe({
        'storeName': _nameCtrl.text.trim(),
        'storeAddress': _addrCtrl.text.trim(),
        'waNumber': _waCtrl.text.trim(),
        'receiptHeaderSub': _subCtrl.text.trim(),
        'receiptFooterText': _footerCtrl.text.trim(),
        'qrisActiveBank': _qrisBank,
        'scaleBarcodeMode': _scaleMode,
        'bankTransferInfo': _bankInfoCtrl.text.trim(),
        'pointsEnabled': _pointsEnabled,
        'pointsExcludeObral': _pointsExcludeObral,
        'pointsRpPerPoint': asInt(_rpPerPtCtrl.text, 1000).clamp(100, 1000000),
        'pointsRedeemUnit': asInt(_redeemUnitCtrl.text, 50).clamp(1, 100000),
        'pointsRedeemRp': asInt(_redeemRpCtrl.text, 1000).clamp(100, 1000000),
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
                        // Mini Preview Kertas Struk Thermal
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
                        const Text('QRIS Aktif (Kasir & Checkout Customer)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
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
                        const Text('Info Rekening Transfer Bank', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bankInfoCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Nomor Rekening & Atas Nama',
                            hintText: 'BCA 1234567890 a.n. NutriFresh / Mandiri ...',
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
                                  'Simulasi: Belanja Rp 100.000 = dapat $samplePts Poin • $redeemUnit Poin dapat ditukar potongan ${formatRupiah(redeemRp)}.',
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
// 2. BANNER STUDIO KATALOG PELANGGAN (LIVE PREVIEW NYATA + EDITOR MODERN)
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
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _slides = widget.vm.settings.promoSlides
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _bannerSize = widget.vm.settings.bannerSize;
    _autoplaySec = widget.vm.settings.bannerAutoplaySec;
  }

  Future<void> _saveAll({bool silent = false}) async {
    setState(() => _saving = true);
    try {
      await widget.vm.patchStoreSettingsSafe({
        'promoSlides': _slides,
        'bannerSize': _bannerSize,
        'bannerAutoplaySec': _autoplaySec,
      });
      if (mounted && !silent) {
        PosToast.show(context, 'Banner Katalog Pelanggan diperbarui!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final badgeCtrl = TextEditingController(text: asStr(cur['badge'], 'PROMO SPESIAL'));
    final actionTargetCtrl = TextEditingController(text: asStr(cur['actionTarget']));
    var theme = asStr(cur['theme'], 'green');
    if (!const ['green', 'amber', 'rose', 'indigo', 'teal'].contains(theme)) theme = 'green';
    var visualMode = asStr(cur['visualMode'], 'cutout');
    if (!const ['cutout', 'poster', 'bg_overlay'].contains(visualMode)) visualMode = 'cutout';
    var actionType = asStr(cur['actionType']);
    var imgUrl = asStr(cur['imgData'], asStr(cur['imgUrl'], asStr(cur['img'])));
    var uploading = false;

    final saved = await NfMotion.showSmoothSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.92,
            maxChildSize: 0.96,
            minChildSize: 0.60,
            builder: (_, sc) => ListView(
              controller: sc,
              padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + bottomPad + 26),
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
                          Text('Pratinjau langsung persis seperti tampilan di HP pelanggan', style: TextStyle(fontSize: 11.2, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 14),

                // LIVE PREVIEW BANNER REAL-TIME
                _LiveBannerPreviewCard(
                  title: titleCtrl.text,
                  desc: descCtrl.text,
                  badge: badgeCtrl.text,
                  theme: theme,
                  visualMode: visualMode,
                  imgUrl: imgUrl,
                  height: 156,
                ),
                const SizedBox(height: 14),

                // PILIH MODE TAMPILAN FOTO (3 KARTU VISUAL)
                Text('1. Mode Tampilan Banner', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final m in const [
                      (id: 'cutout', l: 'Foto Kanan', sub: 'Teks + Buah', ic: Icons.view_sidebar_rounded),
                      (id: 'poster', l: 'Full Flyer', sub: '1200×640 px', ic: Icons.crop_16_9_rounded),
                      (id: 'bg_overlay', l: 'Latar Penuh', sub: 'Foto + Teks', ic: Icons.wallpaper_rounded),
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
                                      fontSize: 11.4,
                                      fontWeight: FontWeight.w900,
                                      color: visualMode == m.id ? const Color(0xFFEA580C) : null,
                                    ),
                                  ),
                                  Text(m.sub, style: TextStyle(fontSize: 9.8, color: muted)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 14),
                // FOTO / FLYER DARI GALERI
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
                    if (imgUrl.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => setS(() => imgUrl = ''),
                        icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                        tooltip: 'Hapus Foto',
                      ),
                    ],
                  ],
                ),

                if (visualMode != 'poster') ...[
                  const SizedBox(height: 14),
                  Text('2. Warna Tema Banner', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final c in const [
                        (id: 'green', l: 'Segar'),
                        (id: 'teal', l: 'Botani'),
                        (id: 'amber', l: 'Durian'),
                        (id: 'rose', l: 'Promo'),
                        (id: 'indigo', l: 'Mewah'),
                      ])
                        NfPressScale(
                          onTap: () => setS(() => theme = c.id),
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: NfMotion.d(NfMotion.fast),
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: _bannerGradient(c.id)),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: theme == c.id ? Colors.white : Colors.transparent,
                                    width: 3,
                                  ),
                                  boxShadow: theme == c.id
                                      ? [BoxShadow(color: _bannerSwatch(c.id).withValues(alpha: 0.45), blurRadius: 10)]
                                      : null,
                                ),
                                child: theme == c.id
                                    ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                c.l,
                                style: TextStyle(
                                  fontSize: 10.6,
                                  fontWeight: theme == c.id ? FontWeight.w900 : FontWeight.w600,
                                  color: theme == c.id ? _bannerSwatch(c.id) : muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: 14),
                Text('3. Teks & Informasi Promo', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                TextField(
                  controller: titleCtrl,
                  onChanged: (_) => setS(() {}),
                  decoration: InputDecoration(
                    labelText: visualMode == 'poster' ? 'Nama Flyer (Catatan Admin) *' : 'Judul Promo *',
                    hintText: 'Contoh: 3 Pak Anggur Muscat Cuma 100rb!',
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
                      hintText: 'Langsung petik segar tiap pagi, stok terbatas',
                      prefixIcon: Icon(Icons.short_text_rounded, size: 19),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: badgeCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Label Badge Atas',
                      hintText: 'PROMO SPESIAL',
                      prefixIcon: Icon(Icons.label_outline_rounded, size: 19),
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                Text('4. Aksi Saat Pelanggan Mengetuk Banner', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: muted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in const [
                      (id: '', l: 'Tanpa Aksi'),
                      (id: 'obral', l: 'Buka Obral'),
                      (id: 'parcel', l: 'Pesan Parsel'),
                      (id: 'search', l: 'Cari Buah'),
                    ])
                      PosPillChip(
                        label: a.l,
                        selected: actionType == a.id,
                        color: const Color(0xFF0F766E),
                        compact: true,
                        onTap: () => setS(() => actionType = a.id),
                      ),
                  ],
                ),
                if (actionType == 'search') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: actionTargetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Kata Kunci Buah yang Dicari',
                      hintText: 'Mis. Anggur / Durian / Alpukat',
                      prefixIcon: Icon(Icons.search_rounded, size: 19),
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                PosGradientButton(
                  label: idx == null ? 'Tambahkan Slide ke Katalog' : 'Simpan Perubahan Slide',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFFEA580C), Color(0xFFD97706)],
                  onTap: () {
                    if (titleCtrl.text.trim().isEmpty && imgUrl.trim().isEmpty) {
                      PosToast.show(ctx, 'Isi judul promo atau pilih foto flyer terlebih dahulu.', isError: true);
                      return;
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
      final item = <String, dynamic>{
        ...cur,
        'title': titleCtrl.text.trim().isEmpty ? 'Promo Spesial' : titleCtrl.text.trim(),
        'desc': descCtrl.text.trim(),
        'badge': badgeCtrl.text.trim(),
        'theme': theme,
        'visualMode': visualMode,
        'hideTextOverlay': visualMode == 'poster',
        'actionType': actionType,
        'actionTarget': actionType == 'search' ? actionTargetCtrl.text.trim() : '',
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
                    Text('Atur slide promo langsung untuk aplikasi Pelanggan', style: TextStyle(fontSize: 11.4, color: muted)),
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

          // KARTU PENGATURAN TAMPILAN GLOBAL BANNER
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                          'Tips Full Flyer: pakai rasio 16:9 (1200×640 px) agar pas tanpa terpotong.',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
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
                    // PREVIEW NYATA BANNER
                    GestureDetector(
                      onTap: () => _editSlide(i),
                      child: _LiveBannerPreviewCard(
                        title: asStr(_slides[i]['title'], 'Promo'),
                        desc: asStr(_slides[i]['desc'], asStr(_slides[i]['subtitle'])),
                        badge: asStr(_slides[i]['badge']),
                        theme: asStr(_slides[i]['theme'], 'green'),
                        visualMode: asStr(_slides[i]['visualMode'], 'cutout'),
                        imgUrl: asStr(_slides[i]['imgUrl'], asStr(_slides[i]['imgData'])),
                        height: 138,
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
                            _visualModeLabel(asStr(_slides[i]['visualMode'], 'cutout')),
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
  final _pinCtrl = TextEditingController();
  bool _showPin = false;
  Map<String, dynamic> _stats = const {};
  bool _loadingStats = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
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
    _pinCtrl.dispose();
    super.dispose();
  }

  String _prettyStatLabel(String rawKey) {
    final k = rawKey.toLowerCase();
    if (k.contains('proof') || k.contains('bayar')) return 'Foto Bukti Bayar';
    if (k.contains('chat')) return 'Media Chat';
    if (k.contains('order') || k.contains('media')) return 'Foto Pesanan';
    if (k.contains('total') && k.contains('mb')) return 'Total Storage (MB)';
    if (k.contains('total')) return 'Total File';
    return rawKey.replaceAll('_', ' ');
  }

  Future<void> _updatePin() async {
    if (_pinCtrl.text.trim().length < 4) {
      PosToast.show(context, 'PIN Owner minimal 4 digit angka.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.vm.changeOwnerPin(newPin: _pinCtrl.text.trim());
      if (mounted) {
        _pinCtrl.clear();
        PosToast.show(context, 'PIN Owner berhasil diperbarui!');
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
      await nfShareDocumentBytes(
        bytes,
        fileName: 'Backup_NutriFresh_${todayStrWib()}.json',
        mimeType: 'application/json',
        text: 'Backup penuh database NutriFresh (${todayStrWib()})',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal unduh backup: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cleanup({required bool proofs}) async {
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
                proofs ? 'Bersihkan Bukti Bayar > 3 Bulan?' : 'Bersihkan Foto Order > 30 Hari?',
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                'Data transaksi & nominal keuangan tetap aman tersimpan. Hanya file foto lama yang dihapus untuk menghemat ruang cloud.',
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
      await widget.vm.runStorageCleanup(proofs: proofs, periodValue: proofs ? 3 : 30);
      await _loadStats();
      if (mounted) {
        PosToast.show(
          context,
          proofs
              ? 'Bukti bayar lama (> 3 bulan) dibersihkan!'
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

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.95,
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
          // 2. KARTU PEMELIHARAAN STORAGE CLOUD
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
                else if (_stats.isEmpty)
                  Text('Statistik storage siap digunakan.', style: TextStyle(fontSize: 12, color: muted))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in _stats.entries.take(6))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F7F6),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_prettyStatLabel(e.key), style: TextStyle(fontSize: 10.4, color: muted, fontWeight: FontWeight.w700)),
                              Text('${e.value}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                            ],
                          ),
                        ),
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
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.cleaning_services_rounded, size: 17),
                        label: const Text('Foto >30 Hari', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _cleanup(proofs: true),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NfColors.danger,
                          side: BorderSide(color: NfColors.danger.withValues(alpha: 0.45)),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.auto_delete_rounded, size: 17),
                        label: const Text('Bukti >3 Bln', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          // 3. KARTU FULL BACKUP DATABASE
          PosCard(
            padding: const EdgeInsets.all(15),
            radius: 20,
            tintColor: const Color(0xFF0F766E),
            borderColor: const Color(0xFF0F766E).withValues(alpha: 0.25),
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
        ],
      ),
    );
  }
}
