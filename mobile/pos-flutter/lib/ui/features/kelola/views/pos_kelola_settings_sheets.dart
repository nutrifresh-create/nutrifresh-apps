import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

// ============================================================================
// 1. PENGATURAN TOKO LENGKAP (PROFIL, STRUK, QRIS, POIN & GRATIS ONGKIR)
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

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 28,
        ),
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
          const SizedBox(height: 12),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.store_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pengaturan Toko, QRIS & Poin', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Tersinkron ke semua POS, Katalog Customer & Struk', style: TextStyle(fontSize: 11.2, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 12),

          const PosSectionHeader(title: 'Identitas & Struk Thermal', color: accent),
          const SizedBox(height: 8),
          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Toko')),
          const SizedBox(height: 8),
          TextField(controller: _addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat Utama')),
          const SizedBox(height: 8),
          TextField(controller: _waCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor WhatsApp Toko (628...)')),
          const SizedBox(height: 8),
          TextField(controller: _subCtrl, decoration: const InputDecoration(labelText: 'Sub-Judul Header Struk')),
          const SizedBox(height: 8),
          TextField(controller: _footerCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Ucapan Footer Struk')),

          const SizedBox(height: 16),
          const PosSectionHeader(title: 'Pembayaran QRIS, Bank & Barcode Timbangan', color: Color(0xFF0284C7)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PosPillChip(
                  label: 'QRIS Mandiri',
                  selected: _qrisBank == 'mandiri',
                  color: const Color(0xFF0284C7),
                  compact: true,
                  onTap: () => setState(() => _qrisBank = 'mandiri'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PosPillChip(
                  label: 'QRIS BRI',
                  selected: _qrisBank == 'bri',
                  color: const Color(0xFF0284C7),
                  compact: true,
                  onTap: () => setState(() => _qrisBank = 'bri'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _bankInfoCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Info Rekening Transfer (tampil di Checkout Pelanggan)',
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: const ['weight', 'price10', 'price100'].contains(_scaleMode) ? _scaleMode : 'weight',
            decoration: const InputDecoration(labelText: 'Format Barcode Timbangan Digital (EAN-13)'),
            items: const [
              DropdownMenuItem(value: 'weight', child: Text('Berat dalam Gram (Standar)')),
              DropdownMenuItem(value: 'price10', child: Text('Harga (×10)')),
              DropdownMenuItem(value: 'price100', child: Text('Harga (×100)')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _scaleMode = v);
            },
          ),

          const SizedBox(height: 16),
          const PosSectionHeader(title: 'Poin Member & Gratis Ongkir', color: Color(0xFFD97706)),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Program Poin Member Aktif', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            value: _pointsEnabled,
            onChanged: (v) => setState(() => _pointsEnabled = v),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kecualikan Barang Obral dari Poin', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            value: _pointsExcludeObral,
            onChanged: (v) => setState(() => _pointsExcludeObral = v),
          ),
          Row(
            children: [
              Expanded(child: TextField(controller: _rpPerPtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Rp per 1 Poin'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _redeemUnitCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Unit Tukar Poin'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _redeemRpCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai Tukar (Rp)'))),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _freeShipCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Min. Belanja Gratis Ongkir (0 = Nonaktif)',
              prefixText: 'Rp ',
            ),
          ),

          const SizedBox(height: 18),
          PosGradientButton(
            label: 'Simpan Pengaturan Toko',
            icon: Icons.check_circle_rounded,
            colors: const [accent, Color(0xFF15803D)],
            loading: _saving,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. BANNER STUDIO KATALOG PELANGGAN (`store_settings.promoSlides`)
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

  Future<void> _saveAll() async {
    setState(() => _saving = true);
    try {
      await widget.vm.patchStoreSettingsSafe({
        'promoSlides': _slides,
        'bannerSize': _bannerSize,
        'bannerAutoplaySec': _autoplaySec,
      });
      if (mounted) PosToast.show(context, 'Banner Katalog Pelanggan diperbarui!');
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editSlide([int? idx]) async {
    final cur = idx != null ? _slides[idx] : <String, dynamic>{};
    final titleCtrl = TextEditingController(text: asStr(cur['title']));
    final descCtrl = TextEditingController(text: asStr(cur['desc'], asStr(cur['subtitle'])));
    final badgeCtrl = TextEditingController(text: asStr(cur['badge'], 'PROMO SEGAR'));
    var theme = asStr(cur['theme'], 'green');
    var visualMode = asStr(cur['visualMode'], 'cutout');
    var imgUrl = asStr(cur['imgData'], asStr(cur['imgUrl'], asStr(cur['img'])));
    var uploading = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(idx == null ? 'Tambah Slide Banner' : 'Edit Slide Banner', style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Judul Promo *', hintText: '3 Pak Anggur Muscat 100rb')),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Subjudul / Keterangan')),
                const SizedBox(height: 8),
                TextField(controller: badgeCtrl, decoration: const InputDecoration(labelText: 'Label Badge', hintText: 'PROMO SPESIAL')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: const ['cutout', 'poster', 'bg_overlay'].contains(visualMode) ? visualMode : 'cutout',
                  decoration: const InputDecoration(labelText: 'Mode Tampilan Foto'),
                  items: const [
                    DropdownMenuItem(value: 'cutout', child: Text('Foto Buah Kanan + Teks')),
                    DropdownMenuItem(value: 'poster', child: Text('Full Flyer / Poster (16:9 / 1200×640)')),
                    DropdownMenuItem(value: 'bg_overlay', child: Text('Foto Latar Penuh + Teks')),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => visualMode = v);
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: const ['green', 'amber', 'rose', 'indigo', 'teal'].contains(theme) ? theme : 'green',
                  decoration: const InputDecoration(labelText: 'Warna Tema'),
                  items: const [
                    DropdownMenuItem(value: 'green', child: Text('Hijau Segar')),
                    DropdownMenuItem(value: 'amber', child: Text('Emas Durian')),
                    DropdownMenuItem(value: 'rose', child: Text('Merah Promo')),
                    DropdownMenuItem(value: 'indigo', child: Text('Indigo Premium')),
                    DropdownMenuItem(value: 'teal', child: Text('Teal Botani')),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => theme = v);
                  },
                ),
                const SizedBox(height: 10),
                if (imgUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(imgUrl, height: 80, width: double.infinity, fit: BoxFit.cover),
                  ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: uploading
                      ? null
                      : () async {
                          final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 82);
                          if (x == null) return;
                          setD(() => uploading = true);
                          try {
                            final b = await x.readAsBytes();
                            final url = await widget.vm.uploadBannerImage(b);
                            setD(() => imgUrl = url);
                          } catch (_) {} finally {
                            setD(() => uploading = false);
                          }
                        },
                  icon: uploading
                      ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8)
                      : const Icon(Icons.photo_library_rounded, size: 18),
                  label: Text(uploading ? 'Mengunggah...' : 'Pilih Foto / Flyer dari Galeri'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Slide')),
          ],
        ),
      ),
    );
    if (saved == true && titleCtrl.text.trim().isNotEmpty) {
      final item = <String, dynamic>{
        ...cur,
        'title': titleCtrl.text.trim(),
        'desc': descCtrl.text.trim(),
        'badge': badgeCtrl.text.trim(),
        'theme': theme,
        'visualMode': visualMode,
        'hideTextOverlay': visualMode == 'poster',
        'imgUrl': imgUrl,
        'imgData': imgUrl,
        'active': true,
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
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFEA580C);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.94,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
          const SizedBox(height: 12),
          Row(
            children: [
              const PosSquircleIcon(icon: Icons.photo_size_select_actual_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Banner Studio Katalog (${_slides.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    Text('Rekomendasi ukuran Full Flyer: 1200×640 px (16:9)', style: TextStyle(fontSize: 11.2, color: muted)),
                  ],
                ),
              ),
              PosPillChip(
                label: 'Slide',
                icon: Icons.add_rounded,
                selected: true,
                color: accent,
                compact: true,
                onTap: () => _editSlide(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final sz in const [
                (id: 'compact', l: 'Ringkas'),
                (id: 'normal', l: 'Normal'),
                (id: 'large', l: 'Besar'),
              ]) ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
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
            ],
          ),
          const SizedBox(height: 12),
          if (_slides.isEmpty)
            const PosEmptyCard(
              icon: Icons.image_outlined,
              title: 'Belum ada banner promo kustom',
              subtitle: 'Ketuk "+ Slide" untuk menambahkan banner atau flyer promo ke aplikasi Customer.',
              color: accent,
            )
          else
            for (var i = 0; i < _slides.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      if (asStr(_slides[i]['imgUrl'], asStr(_slides[i]['imgData'])).isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            asStr(_slides[i]['imgUrl'], asStr(_slides[i]['imgData'])),
                            width: 52,
                            height: 44,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const PosSquircleIcon(icon: Icons.image_rounded, color: accent),
                          ),
                        )
                      else
                        const PosSquircleIcon(icon: Icons.campaign_rounded, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(asStr(_slides[i]['title'], 'Promo'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                            Text(
                              'Mode: ${asStr(_slides[i]['visualMode'], 'cutout')} • ${asStr(_slides[i]['desc'])}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _editSlide(i),
                        icon: const Icon(Icons.edit_rounded, size: 18, color: accent),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() => _slides.removeAt(i));
                          _saveAll();
                        },
                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
                      ),
                    ],
                  ),
                ),
              ),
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

  Future<void> _updatePin() async {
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
      initialChildSize: 0.80,
      maxChildSize: 0.92,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 28,
        ),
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
          const SizedBox(height: 12),
          const Row(
            children: [
              PosSquircleIcon(icon: Icons.admin_panel_settings_rounded, color: accent),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Keamanan, Backup & Storage (Owner)', style: TextStyle(fontSize: 15.8, fontWeight: FontWeight.w900)),
                    Text('Ganti PIN Owner, bersihkan foto lama & backup JSON', style: TextStyle(fontSize: 11.2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ubah PIN Akses Strict Owner', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                TextField(
                  controller: _pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 8,
                  decoration: const InputDecoration(
                    labelText: 'PIN Owner Baru (4–8 digit)',
                    prefixIcon: Icon(Icons.lock_reset_rounded, size: 19),
                  ),
                ),
                PosGradientButton(
                  label: 'Perbarui PIN Owner',
                  icon: Icons.verified_user_rounded,
                  colors: const [accent, Color(0xFF3730A3)],
                  height: 44,
                  loading: _busy,
                  onTap: _updatePin,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Pemeliharaan Storage & Backup Cloud', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                if (_loadingStats)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Center(child: NfFruitMorphLoader(size: 24)),
                  )
                else
                  Text(
                    _stats.isEmpty
                        ? 'Statistik storage siap dijalankan.'
                        : _stats.entries.take(5).map((e) => '• ${e.key}: ${e.value}').join('\n'),
                    style: TextStyle(fontSize: 11.2, color: muted, height: 1.45),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PosPillChip(
                      label: 'Bersihkan Foto Order >30 Hari',
                      icon: Icons.cleaning_services_rounded,
                      selected: false,
                      color: const Color(0xFFD97706),
                      compact: true,
                      onTap: _busy ? () {} : () => _cleanup(proofs: false),
                    ),
                    PosPillChip(
                      label: 'Bersihkan Bukti Bayar >3 Bln',
                      icon: Icons.auto_delete_rounded,
                      selected: false,
                      color: NfColors.danger,
                      compact: true,
                      onTap: _busy ? () {} : () => _cleanup(proofs: true),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PosGradientButton(
                  label: 'Unduh Backup Database Penuh (.json)',
                  icon: Icons.cloud_download_rounded,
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
