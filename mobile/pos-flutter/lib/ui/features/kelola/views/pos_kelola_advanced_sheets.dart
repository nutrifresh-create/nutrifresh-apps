import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

// ============================================================================
// 1. BROADCAST PUSH NOTIFIKASI MASSAL APK CUSTOMER + WA RELAY 1-TAP
// ============================================================================
class PosPushBroadcastSheet extends StatefulWidget {
  const PosPushBroadcastSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosPushBroadcastSheet(vm: vm),
      );

  @override
  State<PosPushBroadcastSheet> createState() => _PosPushBroadcastSheetState();
}

class _PosPushBroadcastSheetState extends State<PosPushBroadcastSheet> {
  int _modeTab = 0; // 0 = Push Notif APK Massal, 1 = WA Relay 1-Tap

  // Tab 0: Push APK
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _phonesCtrl = TextEditingController();
  String _targetMode = 'all'; // all | members | phones
  String _targetAction = 'home'; // home | obral | parcel | rewards | orders
  String _imageUrl = '';
  bool _uploadingImg = false;
  bool _sendingPush = false;
  bool _showAsCatalogPopup = true;
  int _popupDurationHours = 24; // 12 | 24 | 72 | 168 (jam)
  bool _savingPopupToggle = false;
  String? _lastPushResult;

  // Tab 1: WA Relay 1-Tap
  final _relayMsgCtrl = TextEditingController(
    text: 'Halo Kak {nama}! Ada buah segar baru turun di NutriFresh hari ini. Yuk cek katalog atau balas pesan ini untuk langsung pesan ya!',
  );
  String _relayFilter = 'MEMBER_ONLY'; // ALL | MEMBER_ONLY | GUEST_ONLY
  final Set<String> _relayedIds = {};

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _phonesCtrl.dispose();
    _relayMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPromoImage() async {
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 80,
      );
      if (x == null) return;
      setState(() => _uploadingImg = true);
      final bytes = await x.readAsBytes();
      final url = await widget.vm.uploadBroadcastImage(bytes);
      if (mounted) {
        setState(() {
          _imageUrl = url;
          _uploadingImg = false;
        });
        PosToast.show(context, 'Foto promo berhasil diunggah!');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingImg = false);
        PosToast.show(context, 'Gagal unggah foto: $e', isError: true);
      }
    }
  }

  Future<void> _sendPush() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.length < 3 || body.length < 5) {
      PosToast.show(context, 'Isi judul (min. 3 huruf) & isi pesan (min. 5 huruf).', isWarning: true);
      return;
    }
    var targetPhones = <String>[];
    if (_targetMode == 'phones') {
      targetPhones = _phonesCtrl.text
          .split(RegExp(r'[\n,;]+'))
          .map((e) => normalizePhoneId(e))
          .where((e) => e.length >= 10)
          .toList();
      if (targetPhones.isEmpty) {
        PosToast.show(context, 'Masukkan minimal 1 nomor HP tujuan yang valid.', isWarning: true);
        return;
      }
    } else if (_targetMode == 'members') {
      targetPhones = widget.vm.members
          .where((m) => !m.isGuest && normalizePhoneId(m.phone).length >= 10)
          .map((m) => normalizePhoneId(m.phone))
          .toList();
    }

    final targetLabel = _targetMode == 'all'
        ? 'SEMUA HP pelanggan APK NutriFresh'
        : (_targetMode == 'members'
            ? '${targetPhones.length} Member Resmi'
            : '${targetPhones.length} nomor tertentu');
    final ok = await showPosConfirmSheet(
      context,
      title: 'Kirim Push Notifikasi Sekarang?',
      message: 'Notifikasi "$title" akan langsung muncul di layar HP $targetLabel.',
      confirmLabel: 'Kirim Push Sekarang',
      icon: Icons.notifications_active_rounded,
      color: const Color(0xFF0F766E),
    );
    if (!ok || !mounted) return;

    setState(() {
      _sendingPush = true;
      _lastPushResult = null;
    });
    try {
      final res = await widget.vm.sendCustomerPushBroadcast(
        title: title,
        body: body,
        imageUrl: _imageUrl,
        targetAction: _targetAction,
        targetMode: _targetMode,
        targetPhones: targetPhones,
      );
      if (_showAsCatalogPopup) {
        await widget.vm.saveBroadcastPopupSettings(
          active: true,
          title: title,
          body: body,
          imageUrl: _imageUrl,
          targetAction: _targetAction,
          durationHours: _popupDurationHours,
        );
      }
      final found = asInt(res['tokensFound']);
      final sent = asInt(res['fcmSent']);
      if (mounted) {
        setState(() {
          _lastPushResult = found == 0
              ? 'Belum ada perangkat APK pelanggan terdaftar untuk target ini.'
              : 'Berhasil terkirim ke $sent dari $found perangkat HP pelanggan!';
        });
        PosToast.show(
          context,
          _lastPushResult!,
          isWarning: found == 0,
        );
      }
    } catch (e) {
      if (mounted) {
        PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    } finally {
      if (mounted) setState(() => _sendingPush = false);
    }
  }

  String _renderRelayText(PosMember m) {
    return _relayMsgCtrl.text
        .replaceAll('{nama}', m.name)
        .replaceAll('{poin}', '${m.points}')
        .replaceAll('{tier}', m.tier);
  }

  Future<void> _sendSingleWaRelay(PosMember m) async {
    final phone = phoneToWa62(m.phone);
    if (phone.length < 10) return;
    final msg = _renderRelayText(m);
    final url = 'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}';
    setState(() => _relayedIds.add(m.id));
    await nfOpenExternalUrl(
      context,
      url,
      fallbackError: 'Gagal membuka WhatsApp untuk ${m.name}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);
    final vm = widget.vm;

    final relayTargets = vm.members.where((m) {
      if (normalizePhoneId(m.phone).length < 10) return false;
      if (_relayFilter == 'MEMBER_ONLY') return !m.isGuest;
      if (_relayFilter == 'GUEST_ONLY') return m.isGuest;
      return true;
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.58,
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
              const PosSquircleIcon(
                icon: Icons.notifications_active_rounded,
                color: Color(0xFF0284C7),
                size: 44,
                iconSize: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Push Notif APK & WA Relay',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Kirim promo instan ke layar HP pelanggan secara gratis',
                      style: TextStyle(fontSize: 11.4, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PosPillChip(
                  label: 'Push Notif APK',
                  icon: Icons.notifications_active_rounded,
                  selected: _modeTab == 0,
                  color: const Color(0xFF0284C7),
                  onTap: () => setState(() => _modeTab = 0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PosPillChip(
                  label: 'WA Relay 1-Tap',
                  icon: Icons.chat_rounded,
                  selected: _modeTab == 1,
                  color: const Color(0xFF15803D),
                  onTap: () => setState(() => _modeTab = 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_modeTab == 0) ...[
            // Live Android Notification Preview
            PosCard(
              padding: const EdgeInsets.all(13),
              radius: 18,
              tintColor: isDark
                  ? Color.lerp(NfColors.cardDark, const Color(0xFF0284C7), 0.16)
                  : Color.lerp(Colors.white, const Color(0xFF0284C7), 0.06),
              borderColor: const Color(0xFF0284C7).withValues(alpha: 0.25),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'NutriFresh • baru saja (Pratinjau Notifikasi HP)',
                        style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _titleCtrl.text.trim().isEmpty
                        ? 'Durian Montong Segar Baru Turun!'
                        : _titleCtrl.text.trim(),
                    style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _bodyCtrl.text.trim().isEmpty
                        ? 'Stok terbatas hari ini — langsung pesan di aplikasi NutriFresh sebelum kehabisan.'
                        : _bodyCtrl.text.trim(),
                    style: TextStyle(fontSize: 12, color: muted, height: 1.35),
                  ),
                  if (_imageUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _imageUrl,
                        height: 120,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            PosCard(
              padding: const EdgeInsets.all(14),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _titleCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Judul Notifikasi *',
                      hintText: 'Contoh: Flash Sale Anggur Muscat!',
                      prefixIcon: Icon(Icons.title_rounded, size: 19),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _bodyCtrl,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Isi Pesan Promo *',
                      hintText: 'Tulis info promo singkat & menarik...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _uploadingImg ? null : _pickPromoImage,
                          icon: _uploadingImg
                              ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8)
                              : const Icon(Icons.add_photo_alternate_rounded, size: 18),
                          label: Text(
                            _imageUrl.isEmpty ? 'Lampirkan Foto Promo' : 'Ganti Foto Promo',
                            style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      if (_imageUrl.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          onPressed: () => setState(() => _imageUrl = ''),
                          icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Halaman Tujuan Saat Pelanggan Mengetuk Notifikasi:',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final a in const [
                        (id: 'home', l: 'Beranda'),
                        (id: 'obral', l: 'Promo Obral'),
                        (id: 'parcel', l: 'Pesan Parsel'),
                        (id: 'rewards', l: 'Tukar Poin'),
                        (id: 'orders', l: 'Pesanan'),
                      ])
                        PosPillChip(
                          label: a.l,
                          selected: _targetAction == a.id,
                          color: accent,
                          compact: true,
                          onTap: () => setState(() => _targetAction = a.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Target Penerima:',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in const [
                        (id: 'all', l: 'Semua APK'),
                        (id: 'members', l: 'Member Resmi'),
                        (id: 'phones', l: 'Nomor Tertentu'),
                      ])
                        PosPillChip(
                          label: t.l,
                          selected: _targetMode == t.id,
                          color: const Color(0xFF0284C7),
                          compact: true,
                          onTap: () => setState(() => _targetMode = t.id),
                        ),
                    ],
                  ),
                  if (_targetMode == 'phones') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _phonesCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Daftar Nomor WA (pisahkan koma / baris baru)',
                        hintText: '081338082277, 0857...',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.14 : 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: accent.withValues(alpha: 0.22)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _showAsCatalogPopup,
                          activeTrackColor: accent,
                          onChanged: (v) => setState(() => _showAsCatalogPopup = v),
                          title: const Text(
                            'Tampilkan juga sebagai Popup Katalog',
                            style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            'Otomatis hilang saat batas waktu habis',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ),
                        if (_showAsCatalogPopup) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final d in const [
                                (h: 12, l: '12 Jam'),
                                (h: 24, l: '1 Hari'),
                                (h: 72, l: '3 Hari'),
                                (h: 168, l: '7 Hari'),
                              ])
                                PosPillChip(
                                  label: d.l,
                                  selected: _popupDurationHours == d.h,
                                  color: accent,
                                  compact: true,
                                  onTap: () => setState(() => _popupDurationHours = d.h),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _savingPopupToggle
                              ? null
                              : () async {
                                  setState(() => _savingPopupToggle = true);
                                  try {
                                    await widget.vm.saveBroadcastPopupSettings(active: false);
                                    if (mounted) {
                                      PosToast.show(context, 'Popup promo katalog berhasil dimatikan!');
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      PosToast.show(context, '$e', isError: true);
                                    }
                                  } finally {
                                    if (mounted) setState(() => _savingPopupToggle = false);
                                  }
                                },
                          icon: const Icon(Icons.visibility_off_rounded, size: 16, color: NfColors.danger),
                          label: const Text(
                            'Matikan Popup Promo Aktif Sekarang',
                            style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800, color: NfColors.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_lastPushResult != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF15803D).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _lastPushResult!,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  PosGradientButton(
                    label: 'Kirim Push Notifikasi ke Pelanggan',
                    icon: Icons.send_rounded,
                    colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
                    loading: _sendingPush,
                    onTap: _sendPush,
                  ),
                ],
              ),
            ),
          ] else ...[
            // TAB 1: WA RELAY 1-TAP
            PosCard(
              padding: const EdgeInsets.all(14),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _relayMsgCtrl,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Template Pesan WA Relay',
                      hintText: 'Gunakan {nama}, {poin}, {tier}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in const ['{nama}', '{poin}', '{tier}'])
                        PosPillChip(
                          label: '+ $v',
                          selected: false,
                          color: const Color(0xFF15803D),
                          compact: true,
                          onTap: () {
                            _relayMsgCtrl.text = '${_relayMsgCtrl.text} $v';
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in const [
                        (id: 'MEMBER_ONLY', l: 'Member Resmi'),
                        (id: 'ALL', l: 'Semua Kontak'),
                        (id: 'GUEST_ONLY', l: 'Tamu'),
                      ])
                        PosPillChip(
                          label: f.l,
                          selected: _relayFilter == f.id,
                          color: accent,
                          compact: true,
                          onTap: () => setState(() => _relayFilter = f.id),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            PosSectionHeader(
              title: 'Daftar Kirim WA 1-Tap',
              subtitle: 'Terkirim di sesi ini: ${_relayedIds.length} / ${relayTargets.length}',
              color: const Color(0xFF15803D),
            ),
            const SizedBox(height: 8),
            for (final m in relayTargets.take(80))
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: PosCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  radius: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.name,
                              style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              '${m.phone} • ${m.isGuest ? 'Tamu' : '${m.points} Poin (${m.tier})'}',
                              style: TextStyle(fontSize: 11.2, color: muted),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _sendSingleWaRelay(m),
                        style: FilledButton.styleFrom(
                          backgroundColor: _relayedIds.contains(m.id)
                              ? const Color(0xFF64748B)
                              : const Color(0xFF15803D),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: Icon(
                          _relayedIds.contains(m.id) ? Icons.check_rounded : Icons.chat_rounded,
                          size: 15,
                        ),
                        label: Text(
                          _relayedIds.contains(m.id) ? 'Terkirim' : 'Kirim WA',
                          style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// 2. PROFIL CABANG, PIN GPS & 6 TARIF ONGKIR PER CABANG (STRICT OWNER)
// ============================================================================
class PosBranchShippingSheet extends StatefulWidget {
  const PosBranchShippingSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosBranchShippingSheet(vm: vm),
      );

  @override
  State<PosBranchShippingSheet> createState() => _PosBranchShippingSheetState();
}

class _PosBranchShippingSheetState extends State<PosBranchShippingSheet> {
  late String _selectedId;
  late TextEditingController _nameCtrl;
  late TextEditingController _addrCtrl;
  late TextEditingController _waCtrl;
  late TextEditingController _hoursCtrl;
  late TextEditingController _mapsCtrl;
  late TextEditingController _latCtrl;
  late TextEditingController _lngCtrl;
  late TextEditingController _baseFeeCtrl;
  late TextEditingController _baseKmCtrl;
  late TextEditingController _perKmCtrl;
  late TextEditingController _maxKmCtrl;
  late TextEditingController _freeMinCtrl;
  late TextEditingController _freeMaxKmCtrl;
  String _deliveryChannel = 'ojol';
  bool _active = true;
  bool _capturingGps = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.vm.activeBranchId;
    _initFieldsForBranch(widget.vm.settings.branchById(_selectedId));
  }

  void _initFieldsForBranch(PosBranch b) {
    _nameCtrl = TextEditingController(text: b.name);
    _addrCtrl = TextEditingController(text: b.address);
    _waCtrl = TextEditingController(text: b.waNumber);
    _hoursCtrl = TextEditingController(text: b.openHours);
    _mapsCtrl = TextEditingController(text: b.mapsUrl);
    _latCtrl = TextEditingController(text: b.lat?.toStringAsFixed(6) ?? '');
    _lngCtrl = TextEditingController(text: b.lng?.toStringAsFixed(6) ?? '');
    _baseFeeCtrl = TextEditingController(text: '${b.shippingBaseFee}');
    _baseKmCtrl = TextEditingController(text: '${b.shippingBaseKm}');
    _perKmCtrl = TextEditingController(text: '${b.shippingPerKmFee}');
    _maxKmCtrl = TextEditingController(text: '${b.maxDeliveryKm}');
    _freeMinCtrl = TextEditingController(text: '${b.freeShippingMinOrder}');
    _freeMaxKmCtrl = TextEditingController(text: '${b.freeShippingMaxKm}');
    _deliveryChannel = b.deliveryChannel;
    _active = b.active;
  }

  void _disposeFields() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _waCtrl.dispose();
    _hoursCtrl.dispose();
    _mapsCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _baseFeeCtrl.dispose();
    _baseKmCtrl.dispose();
    _perKmCtrl.dispose();
    _maxKmCtrl.dispose();
    _freeMinCtrl.dispose();
    _freeMaxKmCtrl.dispose();
  }

  @override
  void dispose() {
    _disposeFields();
    super.dispose();
  }

  void _switchEditedBranch(String branchId) {
    if (branchId == _selectedId) return;
    _disposeFields();
    setState(() {
      _selectedId = branchId;
      _initFieldsForBranch(widget.vm.settings.branchById(branchId));
    });
  }

  Future<void> _captureGps() async {
    setState(() => _capturingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) {
          PosToast.show(context, 'Izin lokasi GPS ditolak. Aktifkan izin lokasi di Pengaturan HP.', isWarning: true);
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (mounted) {
        setState(() {
          _latCtrl.text = pos.latitude.toStringAsFixed(6);
          _lngCtrl.text = pos.longitude.toStringAsFixed(6);
        });
        PosToast.show(context, 'GPS gerai tertangkap (±${pos.accuracy.round()} m)!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal menangkap GPS: $e', isError: true);
    } finally {
      if (mounted) setState(() => _capturingGps = false);
    }
  }

  int _simulateFee(double km) {
    final baseFee = asInt(_baseFeeCtrl.text, 5000);
    final baseKm = asDouble(_baseKmCtrl.text.replaceAll(',', '.'), 2.0);
    final perKm = asInt(_perKmCtrl.text, 2500);
    if (km <= baseKm) return baseFee;
    return baseFee + ((km - baseKm).ceil() * perKm);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final orig = widget.vm.settings.branchById(_selectedId);
      final lat = double.tryParse(_latCtrl.text.trim().replaceAll(',', '.'));
      final lng = double.tryParse(_lngCtrl.text.trim().replaceAll(',', '.'));
      final updated = orig.copyWith(
        name: _nameCtrl.text.trim().isEmpty ? orig.name : _nameCtrl.text.trim(),
        address: _addrCtrl.text.trim(),
        waNumber: _waCtrl.text.trim(),
        openHours: _hoursCtrl.text.trim(),
        mapsUrl: _mapsCtrl.text.trim(),
        lat: lat ?? orig.lat,
        lng: lng ?? orig.lng,
        deliveryChannel: _deliveryChannel,
        active: _active,
        shippingBaseFee: asInt(_baseFeeCtrl.text, 5000).clamp(0, 500000),
        shippingBaseKm: asDouble(_baseKmCtrl.text.replaceAll(',', '.'), 2.0).clamp(0, 50),
        shippingPerKmFee: asInt(_perKmCtrl.text, 2500).clamp(0, 100000),
        maxDeliveryKm: asDouble(_maxKmCtrl.text.replaceAll(',', '.'), 10.0).clamp(1, 100),
        freeShippingMinOrder: asInt(_freeMinCtrl.text).clamp(0, 10000000),
        freeShippingMaxKm: asDouble(_freeMaxKmCtrl.text.replaceAll(',', '.'), 5.0).clamp(0, 100),
      );
      await widget.vm.saveBranchProfile(updated);
      if (mounted) {
        PosToast.show(context, 'Pengaturan GPS & tarif ongkir ${updated.name} tersimpan!');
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
    const accent = Color(0xFF059669);
    final branches = widget.vm.settings.branches;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.96,
      minChildSize: 0.58,
      builder: (_, sc) => ListView(
        controller: sc,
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
              const PosSquircleIcon(icon: Icons.location_on_rounded, color: accent, size: 44, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Profil Cabang, GPS & Tarif Ongkir', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                    Text('Atur titik lokasi gerai & rumus ongkir otomatis di Customer', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          if (branches.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final b in branches) ...[
                    PosPillChip(
                      label: b.name,
                      selected: _selectedId == b.id,
                      color: accent,
                      compact: true,
                      onTap: () => _switchEditedBranch(b.id),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Identitas & Armada Gerai', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Cabang')),
                const SizedBox(height: 8),
                TextField(controller: _addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat Lengkap Gerai')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _waCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'No. WA Cabang'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _hoursCtrl,
                        decoration: const InputDecoration(labelText: 'Jam Buka', hintText: '07.00 - 21.00'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _mapsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Link Google Maps Gerai (Opsional)',
                    hintText: 'https://maps.app.goo.gl/...',
                  ),
                ),
                const SizedBox(height: 10),
                Text('Mode Pengiriman Default Cabang:', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted)),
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
                        label: 'Kurir Staff',
                        icon: Icons.delivery_dining_rounded,
                        selected: _deliveryChannel == 'staff',
                        color: const Color(0xFF0F766E),
                        compact: true,
                        onTap: () => setState(() => _deliveryChannel = 'staff'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Titik Koordinat GPS Gerai', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                    ),
                    if (_latCtrl.text.isNotEmpty && _lngCtrl.text.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => nfOpenExternalUrl(
                          context,
                          'https://www.google.com/maps/search/?api=1&query=${_latCtrl.text.trim()},${_lngCtrl.text.trim()}',
                        ),
                        icon: const Icon(Icons.map_rounded, size: 15),
                        label: const Text('Cek Maps', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _latCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Latitude', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _lngCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: const InputDecoration(labelText: 'Longitude', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _capturingGps ? null : _captureGps,
                  icon: _capturingGps
                      ? const NfFruitMorphLoader(size: 16, strokeWidth: 1.8)
                      : const Icon(Icons.my_location_rounded, size: 17),
                  label: const Text('Tangkap GPS Lokasi Toko Sekarang', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PosCard(
            padding: const EdgeInsets.all(14),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('6 Parameter Tarif Ongkir Cabang', style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _baseFeeCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Ongkir Dasar (Rp)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _baseKmCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Jarak Dasar (Km)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _perKmCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Tarif / Km Berikutnya', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _maxKmCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Maks Jarak Antar (Km)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _freeMinCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Min. Gratis Ongkir (Rp)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _freeMaxKmCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Maks Radius Gratis (Km)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.18 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Simulasi Ongkir: 1,5 Km = ${formatRupiah(_simulateFee(1.5))} • 4 Km = ${formatRupiah(_simulateFee(4))} • 7 Km = ${formatRupiah(_simulateFee(7))}',
                    style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: accent),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PosGradientButton(
            label: 'Simpan Profil & Tarif Cabang',
            icon: Icons.check_circle_rounded,
            colors: const [accent, Color(0xFF0F766E)],
            loading: _saving,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. PENAMPIL LOG ERROR SISTEM (`nf_error_logs` — STRICT OWNER)
// ============================================================================
class PosErrorLogsSheet extends StatefulWidget {
  const PosErrorLogsSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosErrorLogsSheet(vm: vm),
      );

  @override
  State<PosErrorLogsSheet> createState() => _PosErrorLogsSheetState();
}

class _PosErrorLogsSheetState extends State<PosErrorLogsSheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _logs = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.vm.fetchClientErrorLogs(limit: 80);
      if (mounted) {
        setState(() {
          _logs = rows;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFDC2626);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, sc) => CustomScrollView(
        controller: sc,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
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
                      const PosSquircleIcon(icon: Icons.bug_report_rounded, color: accent, size: 42, iconSize: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Log Error Sistem (${_logs.length})', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                            Text('Catatan error terbaru dari perangkat Customer, Staff & POS', style: TextStyle(fontSize: 11.4, color: muted)),
                          ],
                        ),
                      ),
                      IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
                      IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: NfFruitMorphLoader(size: 34, label: 'Memuat log error server...')),
            )
          else if (_logs.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(18, 12, 18, 30),
              sliver: SliverToBoxAdapter(
                child: PosEmptyCard(
                  icon: Icons.verified_rounded,
                  title: 'Bersih! Tidak Ada Laporan Error',
                  subtitle: 'Belum ada error yang tercatat dari perangkat pelanggan maupun kasir.',
                  color: Color(0xFF15803D),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
              sliver: SliverList.builder(
                itemCount: _logs.length,
                itemBuilder: (_, i) {
                  final row = _logs[i];
                  final msg = asStr(row['message'], asStr(row['error'], 'Error tanpa pesan'));
                  final src = asStr(row['source'], asStr(row['app'], 'Client'));
                  final created = asDateTime(row['created_at']);
                  final detail = row['stack'] ?? row['context'] ?? row['data'];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              PosStatusBadge(label: src, color: accent, compact: true),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  formatDateTimeId(created),
                                  style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: jsonEncode(row)));
                                  PosToast.show(context, 'Detail log error disalin!');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 16),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            msg,
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800, height: 1.35),
                          ),
                          if (detail != null && '$detail'.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '$detail',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.6, color: muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. DAFTAR KARYAWAN, JADWAL SHIFT & RADIUS GPS ABSENSI (STRICT OWNER)
// ============================================================================
class PosEmployeesShiftSheet extends StatefulWidget {
  const PosEmployeesShiftSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosEmployeesShiftSheet(vm: vm),
      );

  @override
  State<PosEmployeesShiftSheet> createState() => _PosEmployeesShiftSheetState();
}

class _PosEmployeesShiftSheetState extends State<PosEmployeesShiftSheet> {
  String _search = '';
  final _radiusCtrl = TextEditingController(text: '100');
  bool _savingRadius = false;

  @override
  void initState() {
    super.initState();
    final rawRad = asInt(widget.vm.activeBranch.rawData['attendanceRadiusMeter'], 100);
    _radiusCtrl.text = '$rawRad';
  }

  @override
  void dispose() {
    _radiusCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAttendanceRadius() async {
    final rad = asInt(_radiusCtrl.text, 100).clamp(20, 2000);
    setState(() => _savingRadius = true);
    try {
      final b = widget.vm.activeBranch;
      final nextRaw = Map<String, dynamic>.from(b.rawData);
      nextRaw['attendanceRadiusMeter'] = rad;
      final updated = PosBranch(
        id: b.id,
        name: b.name,
        address: b.address,
        waNumber: b.waNumber,
        active: b.active,
        lat: b.lat,
        lng: b.lng,
        deliveryChannel: b.deliveryChannel,
        shippingBaseFee: b.shippingBaseFee,
        shippingBaseKm: b.shippingBaseKm,
        shippingPerKmFee: b.shippingPerKmFee,
        maxDeliveryKm: b.maxDeliveryKm,
        freeShippingMinOrder: b.freeShippingMinOrder,
        freeShippingMaxKm: b.freeShippingMaxKm,
        openHours: b.openHours,
        mapsUrl: b.mapsUrl,
        rawData: nextRaw,
      );
      await widget.vm.saveBranchProfile(updated);
      if (mounted) PosToast.show(context, 'Radius absensi GPS cabang disetel ke $rad meter!');
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _savingRadius = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);
    final q = _search.trim().toLowerCase();

    final list = vm.employees.where((e) {
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.role.toLowerCase().contains(q) ||
          e.email.toLowerCase().contains(q) ||
          e.branch.toLowerCase().contains(q);
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, sc) => ListView(
        controller: sc,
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
              const PosSquircleIcon(icon: Icons.badge_rounded, color: accent, size: 44, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tim & Karyawan (${vm.employees.length})', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                    Text('Daftar staf aktif, status PIN kasir & radius GPS absensi', style: TextStyle(fontSize: 11.4, color: muted)),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          const SizedBox(height: 12),

          // Kartu Pengaturan GPS Absensi Cabang
          PosCard(
            padding: const EdgeInsets.all(13),
            radius: 18,
            tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.07),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.my_location_rounded, size: 17, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'GPS Absensi ${vm.activeBranch.name}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        PosBranchShippingSheet.show(context, vm: vm);
                      },
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      child: const Text('Ubah Pin GPS', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                Text(
                  vm.activeBranch.lat != null
                      ? 'Titik: ${vm.activeBranch.lat!.toStringAsFixed(5)}, ${vm.activeBranch.lng!.toStringAsFixed(5)}'
                      : 'Titik GPS gerai belum diatur — atur di Profil Cabang & GPS.',
                  style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _radiusCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Radius Absen Staff',
                          suffixText: 'meter',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _savingRadius ? null : _saveAttendanceRadius,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _savingRadius
                          ? const NfFruitMorphLoader(size: 16, strokeWidth: 2, color: Colors.white)
                          : const Text('Simpan', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _search = v),
            decoration: const InputDecoration(
              hintText: 'Cari nama staf, jabatan, atau cabang...',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),

          if (list.isEmpty)
            const PosEmptyCard(
              icon: Icons.people_outline_rounded,
              title: 'Belum ada data karyawan',
              subtitle: 'Tambahkan & atur gaji/PIN karyawan melalui portal NutriFresh Office.',
              color: accent,
            )
          else
            for (final emp in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: accent.withValues(alpha: isDark ? 0.25 : 0.12),
                        child: Text(
                          emp.name.isNotEmpty ? emp.name[0].toUpperCase() : 'S',
                          style: const TextStyle(fontWeight: FontWeight.w900, color: accent),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    emp.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                PosStatusBadge(
                                  label: emp.isDummyTerminalAccount ? 'PERANGKAT' : emp.role,
                                  color: emp.role.toLowerCase().contains('kepala')
                                      ? const Color(0xFFD97706)
                                      : accent,
                                  compact: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${emp.branch}${emp.email.isNotEmpty ? ' • ${emp.email}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.8, color: muted),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                PosStatusBadge(
                                  label: emp.hasPin ? 'PIN Kasir ✓' : 'Belum Set PIN',
                                  color: emp.hasPin ? const Color(0xFF15803D) : const Color(0xFFD97706),
                                  compact: true,
                                ),
                                if (emp.shiftStart.isNotEmpty || emp.shiftEnd.isNotEmpty)
                                  PosStatusBadge(
                                    label: 'Shift ${emp.shiftStart.isNotEmpty ? emp.shiftStart : '--'}–${emp.shiftEnd.isNotEmpty ? emp.shiftEnd : '--'}',
                                    color: const Color(0xFF0284C7),
                                    compact: true,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (emp.phone.length >= 10)
                        IconButton(
                          tooltip: 'Chat WA ${emp.name}',
                          onPressed: () {
                            final wa = phoneToWa62(emp.phone);
                            nfOpenExternalUrl(context, 'https://wa.me/$wa');
                          },
                          icon: const Icon(Icons.chat_rounded, color: Color(0xFF15803D), size: 20),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
