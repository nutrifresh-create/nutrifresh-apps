import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../data/services/catalog_service.dart';
import '../../../../domain/models/member_account.dart';
import '../view_models/shop_view_model.dart';
import 'nf_google_map_view.dart';

/// Buku Alamat Tersimpan dengan **Peta Interaktif** (OpenStreetMap via `flutter_map`, tanpa API key),
/// pin tengah yang bisa digeser + reverse geocoding otomatis Indonesia, pencarian urut jarak terdekat,
/// penanda **Alamat Utama**, dan sinkronisasi penuh ke akun web (`nf_member_save_addresses`).
class AddressBookSheet extends StatefulWidget {
  const AddressBookSheet({
    super.key,
    required this.shopVm,
    this.memberPhone = '',
    this.onRequestRelogin,
  });

  final ShopViewModel shopVm;
  final String memberPhone;
  final VoidCallback? onRequestRelogin;

  static Future<SavedAddress?> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    String memberPhone = '',
    VoidCallback? onRequestRelogin,
  }) {
    return NfMotion.showSmoothSheet<SavedAddress>(
      context: context,
      enableDrag: false,
      barrierColor: Colors.black.withValues(alpha: 0.50),
      builder: (_) => AddressBookSheet(
        shopVm: shopVm,
        memberPhone: memberPhone,
        onRequestRelogin: onRequestRelogin,
      ),
    );
  }

  @override
  State<AddressBookSheet> createState() => _AddressBookSheetState();
}

class _AddressBookSheetState extends State<AddressBookSheet> {
  bool _isFormMode = false;
  bool _mapExpanded = false;
  bool _gmapFailed = false;
  bool _locatingGps = false;
  bool _manualAddrDirty = false;
  String _mapStyle = 'simpel'; // 'simpel' | 'bersih' | 'satelit'
  String? _editingId;
  String _label = 'Rumah';
  bool _isDefault = false;
  double _lat = -7.705366;
  double _lng = 109.014959;
  String? _detectedPoiName;
  String? _detectedPoiAddr;

  final _mapCtrl = MapController();
  final _gmapCtrl = NfGoogleMapController();
  final _searchCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _customLabelCtrl = TextEditingController();

  Timer? _searchDebounce;
  Timer? _revDebounce;
  int _searchSeq = 0;
  int _revSeq = 0;
  bool _searching = false;
  bool _resolvingPin = false;
  bool _saving = false;
  bool _skipNextReverse = false;
  List<PlaceSuggestion> _suggestions = const [];
  List<GooglePlacePrediction> _googlePreds = const [];
  SavedAddress? _lastDeletedAddr;
  Timer? _undoAddrTimer;

  static const _labelPresets = ['Rumah', 'Kantor', 'Orang Tua', 'Lainnya'];

  @override
  void initState() {
    super.initState();
    final br = widget.shopVm.activeBranch;
    _lat = br.lat;
    _lng = br.lng;
    if (widget.shopVm.addresses.isEmpty) {
      _isFormMode = true;
      _isDefault = true;
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _revDebounce?.cancel();
    _undoAddrTimer?.cancel();
    _mapCtrl.dispose();
    _searchCtrl.dispose();
    _addrCtrl.dispose();
    _noteCtrl.dispose();
    _customLabelCtrl.dispose();
    super.dispose();
  }

  bool get _useGoogleMaps =>
      widget.shopVm.settings.googleMapsApiKey.trim().isNotEmpty && !_gmapFailed;

  void _moveActiveMap(double lat, double lng, {double zoom = 17.0}) {
    if (_useGoogleMaps) {
      _gmapCtrl.moveTo(lat, lng, zoom: zoom);
    } else {
      try {
        _mapCtrl.move(LatLng(lat, lng), zoom);
      } catch (_) {}
    }
  }

  void _openForm({SavedAddress? edit}) {
    final editLabel = edit?.label ?? 'Rumah';
    final isPreset = _labelPresets.contains(editLabel);
    final br = widget.shopVm.activeBranch;
    setState(() {
      _isFormMode = true;
      _editingId = edit?.id;
      _label = isPreset ? editLabel : 'Lainnya';
      _customLabelCtrl.text = isPreset ? '' : editLabel;
      _addrCtrl.text = edit?.address ?? '';
      _noteCtrl.text = edit?.note ?? '';
      _searchCtrl.clear();
      _lat = edit?.lat ?? br.lat;
      _lng = edit?.lng ?? br.lng;
      _isDefault = edit?.isDefault ?? widget.shopVm.addresses.isEmpty;
      _suggestions = const [];
      _googlePreds = const [];
      _detectedPoiName = null;
      _detectedPoiAddr = null;
      _manualAddrDirty = false;
      _skipNextReverse = edit != null && edit.address.isNotEmpty;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _moveActiveMap(_lat, _lng, zoom: 16.0);
    });
  }

  void _onSearchChanged(String val, {bool immediate = false}) {
    _searchDebounce?.cancel();
    final seq = ++_searchSeq;
    final q = val.trim();
    if (q.length < 2) {
      setState(() {
        _suggestions = const [];
        _googlePreds = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    Future<void> runSearch() async {
      final br = widget.shopVm.activeBranch;
      final biasLat = _lat != 0 ? _lat : br.lat;
      final biasLng = _lng != 0 ? _lng : br.lng;
      // 1. Prioritas Google Places Autocomplete JS SDK (identik 100% dengan web!)
      if (_useGoogleMaps && _gmapCtrl.isReady) {
        final gHits = await _gmapCtrl.searchPlaces(
          q,
          biasLat: biasLat,
          biasLng: biasLng,
        );
        if (!mounted || seq != _searchSeq) return;
        if (gHits.isNotEmpty) {
          setState(() {
            _googlePreds = gHits;
            _suggestions = const [];
            _searching = false;
          });
          return;
        }
      }
      // 2. Fallback Photon + Nominatim Indonesia terikat sekitar gerai aktif
      final hits = await widget.shopVm.searchPlaces(
        q,
        biasLat: biasLat,
        biasLng: biasLng,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _googlePreds = const [];
        _suggestions = hits;
        _searching = false;
      });
    }

    if (immediate) {
      runSearch();
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 280), runSearch);
    }
  }

  Future<void> _pickGooglePred(GooglePlacePrediction p) async {
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _googlePreds = const [];
    });
    double? lat = p.lat;
    double? lng = p.lng;
    String fullAddr = p.text;
    String shortN = p.shortName;
    if (lat == null || lng == null) {
      final details = await _gmapCtrl.pickPlace(p.placeId);
      if (details != null) {
        lat = (details['lat'] as num?)?.toDouble();
        lng = (details['lng'] as num?)?.toDouble();
        final a = '${details['address'] ?? ''}'.trim();
        final n = '${details['name'] ?? ''}'.trim();
        if (a.isNotEmpty) fullAddr = a;
        if (n.isNotEmpty) shortN = n;
      }
    }
    if (!mounted) return;
    setState(() => _searching = false);
    if (lat != null && lng != null) {
      setState(() {
        _lat = lat!;
        _lng = lng!;
        _addrCtrl.text = fullAddr;
        _searchCtrl.text = shortN;
        _manualAddrDirty = true;
        _detectedPoiName = null;
        _detectedPoiAddr = null;
        _skipNextReverse = true;
      });
      _moveActiveMap(lat, lng, zoom: 17.0);
    } else {
      _onSearchChanged(p.text, immediate: true);
    }
  }

  void _pickSuggestion(PlaceSuggestion s) {
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _lat = s.lat;
      _lng = s.lng;
      _addrCtrl.text = s.name;
      _suggestions = const [];
      _googlePreds = const [];
      _searchCtrl.text = s.shortName.isNotEmpty ? s.shortName : '';
      _manualAddrDirty = true;
      _detectedPoiName = null;
      _detectedPoiAddr = null;
      _skipNextReverse = true;
    });
    _moveActiveMap(s.lat, s.lng, zoom: 17.0);
  }

  void _triggerReverseGeocode(double lat, double lng) {
    _lat = lat;
    _lng = lng;
    _revDebounce?.cancel();
    final seq = ++_revSeq;
    _revDebounce = Timer(const Duration(milliseconds: 500), () async {
      if (_skipNextReverse) {
        _skipNextReverse = false;
        return;
      }
      if (!mounted || seq != _revSeq) return;
      setState(() => _resolvingPin = true);
      // 1. Prioritas deteksi POI terdaftar (28m) + Geocoder Google Maps JS (identik web!)
      String? resolved;
      String? poiName;
      if (_useGoogleMaps && _gmapCtrl.isReady) {
        final pinRes = await _gmapCtrl.resolvePin(_lat, _lng);
        if (!mounted || seq != _revSeq) return;
        if (pinRes != null && pinRes.hasAny) {
          resolved = pinRes.address.isNotEmpty ? pinRes.address : pinRes.name;
          if (pinRes.isPoi && pinRes.name.isNotEmpty) {
            poiName = pinRes.name;
          }
        }
      }
      // 2. Fallback HTTP Geocoder / Nominatim
      resolved ??= await widget.shopVm.reverseGeocode(_lat, _lng);
      if (!mounted || seq != _revSeq) return;
      setState(() {
        _resolvingPin = false;
        if (resolved != null && resolved.isNotEmpty) {
          if (!_manualAddrDirty) {
            _addrCtrl.text = resolved;
            _detectedPoiName = poiName;
            _detectedPoiAddr = poiName != null ? resolved : null;
          } else {
            _detectedPoiName = poiName ?? 'Lokasi Pin Baru';
            _detectedPoiAddr = resolved;
          }
        }
      });
    });
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;
    _triggerReverseGeocode(camera.center.latitude, camera.center.longitude);
  }

  void _zoomBy(double delta) {
    if (_useGoogleMaps) {
      _gmapCtrl.zoomBy(delta);
    } else {
      try {
        final nextZoom = (_mapCtrl.camera.zoom + delta).clamp(5.0, 19.0);
        _mapCtrl.move(_mapCtrl.camera.center, nextZoom);
      } catch (_) {}
    }
  }

  Future<void> _locateMyGps() async {
    if (_locatingGps) return;
    NfMotion.tap();
    setState(() => _locatingGps = true);
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        throw Exception('GPS HP sedang mati. Aktifkan Lokasi atau geser pin manual.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Izin lokasi belum diaktifkan. Anda tetap bisa geser pin manual.');
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        throw Exception('Sinyal GPS belum terbaca. Geser peta secara manual ke titik tujuan.');
      }
      if (!mounted) return;
      _lat = pos.latitude;
      _lng = pos.longitude;
      _manualAddrDirty = false;
      _skipNextReverse = false;
      _moveActiveMap(_lat, _lng, zoom: 17.0);
      _triggerReverseGeocode(_lat, _lng);
      NfMotion.success();
    } catch (e) {
      if (!mounted) return;
      NfToast.show(
        context,
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _locatingGps = false);
    }
  }

  void _recenterToStore() {
    NfMotion.tap();
    final br = widget.shopVm.activeBranch;
    _moveActiveMap(br.lat, br.lng, zoom: 16.0);
    setState(() {
      _lat = br.lat;
      _lng = br.lng;
      _manualAddrDirty = false;
      _skipNextReverse = false;
    });
    _triggerReverseGeocode(br.lat, br.lng);
  }

  Future<void> _saveEntry() async {
    final addr = _addrCtrl.text.trim();
    if (addr.length < 5) {
      NfToast.show(
        context,
        'Geser pin peta atau cari alamat lengkap dulu.',
        isError: true,
      );
      return;
    }
    setState(() => _saving = true);
    final finalLabel = _label == 'Lainnya' && _customLabelCtrl.text.trim().isNotEmpty
        ? _customLabelCtrl.text.trim()
        : _label;
    final entry = SavedAddress(
      id: _editingId ?? 'ADDR-${DateTime.now().millisecondsSinceEpoch}',
      label: finalLabel,
      address: addr,
      note: _noteCtrl.text.trim(),
      lat: _lat,
      lng: _lng,
      isDefault: _isDefault,
    );
    await widget.shopVm.saveAddress(entry, phone: widget.memberPhone);
    if (!mounted) return;
    NfMotion.success();
    setState(() => _saving = false);
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final accent = widget.shopVm.activeMood.accent;

    final canPopDirectly = !(_isFormMode && widget.shopVm.addresses.isNotEmpty);
    return PopScope(
      canPop: canPopDirectly,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFormMode && widget.shopVm.addresses.isNotEmpty) {
          NfMotion.tap();
          setState(() => _isFormMode = false);
        }
      },
      child: Padding(
      padding: EdgeInsets.only(top: 16, bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 28,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.90,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          builder: (context, scrollCtrl) {
            return ListenableBuilder(
              listenable: widget.shopVm,
              builder: (context, _) {
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
                      child: Row(
                        children: [
                          if (_isFormMode && widget.shopVm.addresses.isNotEmpty)
                            IconButton(
                              onPressed: () =>
                                  setState(() => _isFormMode = false),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          Expanded(
                            child: Text(
                              _isFormMode
                                  ? (_editingId != null
                                      ? 'Ubah Alamat & Pin'
                                      : 'Tambah Alamat Baru')
                                  : 'Pilih Alamat Pengiriman',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 340),
                        switchInCurve: NfMotion.glide,
                        switchOutCurve: NfMotion.exit,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.03, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: _isFormMode
                            ? KeyedSubtree(
                                key: const ValueKey('addr_form'),
                                child: _buildForm(scrollCtrl, isDark, accent),
                              )
                            : KeyedSubtree(
                                key: const ValueKey('addr_list'),
                                child: _buildList(scrollCtrl, isDark, accent),
                              ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    ),
    );
  }

  Widget _buildList(
    ScrollController scrollCtrl,
    bool isDark,
    Color accent,
  ) {
    final list = widget.shopVm.addresses;
    final selectedId = widget.shopVm.selectedAddress?.id;
    final needsRelogin = widget.memberPhone.isNotEmpty &&
        !widget.shopVm.hasCloudSession &&
        widget.onRequestRelogin != null;

    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad + 24),
      children: [
        if (needsRelogin)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NfColors.amber.withValues(alpha: isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: NfColors.amber.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.sync_rounded, color: NfColors.amber, size: 20),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Masuk ulang 1× agar alamat tersimpan dari web ikut tersinkron otomatis.',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onRequestRelogin!();
                  },
                  child: const Text('Masuk Ulang'),
                ),
              ],
            ),
          ),
        for (final a in list) ...[
          NfPressScale(
            onTap: () async {
              if (!a.hasPin) {
                NfMotion.tap();
                NfToast.show(
                  context,
                  'Atur pin peta dulu untuk "${a.label}" agar ongkir & antar akurat.',
                );
                _openForm(edit: a);
                return;
              }
              await widget.shopVm.selectAddress(a.id);
              if (!mounted) return;
              NfMotion.tap();
              Navigator.of(context).pop(a);
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: a.id == selectedId
                    ? accent.withValues(alpha: isDark ? 0.22 : 0.08)
                    : (isDark ? NfColors.elevatedDark : NfColors.ivory),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  width: a.id == selectedId ? 1.6 : 1,
                  color: a.id == selectedId
                      ? accent
                      : (isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        a.id == selectedId
                            ? Icons.radio_button_checked_rounded
                            : Icons.location_on_outlined,
                        size: 18,
                        color: a.id == selectedId
                            ? (isDark ? NfColors.mint : accent)
                            : (isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              a.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                            if (a.isDefault)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Utama',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            if (a.hasPin)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: NfColors.leaf.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.pin_drop_rounded,
                                      size: 11,
                                      color: isDark ? NfColors.mint : NfColors.leaf,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      'Pin Aktif • ${(const Distance().as(LengthUnit.Kilometer, LatLng(widget.shopVm.activeBranch.lat, widget.shopVm.activeBranch.lng), LatLng(a.lat!, a.lng!)) * 1.28).toStringAsFixed(1)} km',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? NfColors.mint : NfColors.forest,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Ubah',
                        onPressed: () => _openForm(edit: a),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Hapus',
                        onPressed: () async {
                          final removed = a;
                          await widget.shopVm.deleteAddress(
                            a.id,
                            phone: widget.memberPhone,
                          );
                          if (!mounted) return;
                          _undoAddrTimer?.cancel();
                          setState(() => _lastDeletedAddr = removed);
                          _undoAddrTimer = Timer(const Duration(seconds: 5), () {
                            if (mounted) setState(() => _lastDeletedAddr = null);
                          });
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: NfColors.danger,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    a.address,
                    style: const TextStyle(fontSize: 12.5, height: 1.35),
                  ),
                  if (a.note.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Patokan: ${a.note}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color:
                            isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                  ],
                  if (!a.isDefault) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => widget.shopVm.setPrimaryAddress(
                        a.id,
                        phone: widget.memberPhone,
                      ),
                      child: const Text(
                        'Jadikan Alamat Utama',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (_lastDeletedAddr != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: NfColors.forest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Alamat "${_lastDeletedAddr!.label}" dihapus.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final restore = _lastDeletedAddr!;
                    _undoAddrTimer?.cancel();
                    setState(() => _lastDeletedAddr = null);
                    await widget.shopVm.saveAddress(
                      restore,
                      phone: widget.memberPhone,
                    );
                  },
                  child: const Text(
                    'Urungkan',
                    style: TextStyle(
                      color: NfColors.mint,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        NfPrimaryButton(
          label: '+ Tambah Alamat Baru',
          accentColor: accent,
          height: 48,
          onPressed: () => _openForm(),
        ),
      ],
    );
  }

  Widget _buildForm(
    ScrollController scrollCtrl,
    bool isDark,
    Color accent,
  ) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad + 28),
      children: [
        // 1. Kotak pencarian lokasi Indonesia (Photon + Nominatim urut jarak!)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? NfColors.elevatedDark : NfColors.ivory,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 19,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => _onSearchChanged(v),
                  onSubmitted: (v) => _onSearchChanged(v, immediate: true),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Cari jalan, perumahan, atau nama tempat...',
                  ),
                ),
              ),
              if (_searching)
                NfFruitMorphLoader(size: 20, strokeWidth: 1.8, color: accent)
              else if (_searchCtrl.text.isNotEmpty)
                IconButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {
                      _suggestions = const [];
                      _googlePreds = const [];
                    });
                  },
                  icon: const Icon(Icons.close_rounded, size: 17),
                ),
            ],
          ),
        ),
        AnimatedSize(
          duration: NfMotion.medium,
          curve: NfMotion.glide,
          child: (_googlePreds.isEmpty && _suggestions.isEmpty)
              ? const SizedBox.shrink()
              : Container(
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: isDark ? NfColors.elevatedDark : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight,
                    ),
                  ),
                  child: Column(
                    children: _googlePreds.isNotEmpty
                        ? [
                            for (var i = 0; i < _googlePreds.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.location_on_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                                title: Text(
                                  _googlePreds[i].text,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                trailing: _googlePreds[i]
                                        .distanceLabel
                                        .isNotEmpty
                                    ? Text(
                                        _googlePreds[i].distanceLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? NfColors.mint
                                              : accent,
                                        ),
                                      )
                                    : null,
                                onTap: () => _pickGooglePred(_googlePreds[i]),
                              ),
                            ],
                          ]
                        : [
                            for (var i = 0; i < _suggestions.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              ListTile(
                                dense: true,
                                leading: Icon(
                                  _suggestions[i].isPoi
                                      ? Icons.store_rounded
                                      : Icons.location_on_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                                title: Text(
                                  _suggestions[i].name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                trailing: _suggestions[i]
                                        .distanceLabel
                                        .isNotEmpty
                                    ? Text(
                                        _suggestions[i].distanceLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? NfColors.mint
                                              : accent,
                                        ),
                                      )
                                    : null,
                                onTap: () => _pickSuggestion(_suggestions[i]),
                              ),
                            ],
                          ],
                  ),
                ),
        ),
        const SizedBox(height: 12),

        // 2. Peta Interaktif: **Google Maps asli** (bila `googleMapsApiKey` POS aktif) + fallback OSM/Esri mulus
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: NfMotion.medium,
            curve: NfMotion.glide,
            height: _mapExpanded ? 400 : 256,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  child: _useGoogleMaps
                      ? NfGoogleMapView(
                          key: const ValueKey('map_gmaps'),
                          apiKey: widget.shopVm.settings.googleMapsApiKey,
                          initialLat: _lat,
                          initialLng: _lng,
                          mapStyle: _mapStyle,
                          controller: _gmapCtrl,
                          onCameraIdle: _triggerReverseGeocode,
                          onPoiDetected: (name, addr, lat, lng) {
                            if (!mounted) return;
                            NfMotion.tap();
                            setState(() {
                              _lat = lat;
                              _lng = lng;
                              _detectedPoiName = name;
                              _detectedPoiAddr =
                                  [if (name.isNotEmpty) name, if (addr.isNotEmpty) addr]
                                      .join(', ');
                            });
                          },
                          onAuthFailure: () {
                            if (!mounted) return;
                            setState(() => _gmapFailed = true);
                          },
                        )
                      : FlutterMap(
                          key: const ValueKey('map_osm'),
                          mapController: _mapCtrl,
                          options: MapOptions(
                            initialCenter: LatLng(_lat, _lng),
                            initialZoom: 15.5,
                            maxZoom: 19.0,
                            minZoom: 5.0,
                            onPositionChanged: _onMapPositionChanged,
                          ),
                          children: [
                            if (_mapStyle == 'satelit') ...[
                              TileLayer(
                                urlTemplate:
                                    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                                userAgentPackageName:
                                    'id.my.nutrifresh.customer',
                              ),
                              TileLayer(
                                urlTemplate:
                                    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
                                userAgentPackageName:
                                    'id.my.nutrifresh.customer',
                              ),
                            ] else if (_mapStyle == 'bersih')
                              TileLayer(
                                urlTemplate:
                                    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
                                userAgentPackageName:
                                    'id.my.nutrifresh.customer',
                              )
                            else
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName:
                                    'id.my.nutrifresh.customer',
                              ),
                          ],
                        ),
                ),
                // Pin tengah tetap
                IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 34),
                      child: Icon(
                        Icons.location_pin,
                        size: 42,
                        color: NfColors.danger,
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Tombol Perbesar/Perkecil + Mode Peta (Simpel | Bersih | Satelit)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(99),
                    elevation: 2,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () =>
                          setState(() => _mapExpanded = !_mapExpanded),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _mapExpanded
                                  ? Icons.close_fullscreen_rounded
                                  : Icons.open_in_full_rounded,
                              size: 12,
                              color: NfColors.inkLight,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _mapExpanded ? 'Perkecil' : 'Perbesar',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: NfColors.inkLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 198,
                    decoration: BoxDecoration(
                      color: (isDark ? NfColors.surfaceDark : Colors.white)
                          .withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: NfSlidingSegment(
                      options: const ['simpel', 'bersih', 'satelit'],
                      labels: const ['Simpel', 'Bersih', 'Satelit'],
                      selected: _mapStyle,
                      height: 31,
                      fontSize: 10.5,
                      onSelect: (v) => setState(() => _mapStyle = v),
                    ),
                  ),
                ),
                // Status reverse geocoding (di atas logo Google Maps agar tidak bertabrakan)
                Positioned(
                  bottom: _useGoogleMaps ? 30 : 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_resolvingPin)
                          const NfFruitMorphLoader(
                            size: 14,
                            strokeWidth: 1.6,
                            color: NfColors.forest,
                          )
                        else
                          const Icon(
                            Icons.pan_tool_alt_rounded,
                            size: 13,
                            color: NfColors.forest,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          _resolvingPin
                              ? 'Membaca jalan...'
                              : 'Geser peta ke titik rumah',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: NfColors.inkLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Tombol zoom +/- & kembali ke area toko
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MapBtn(icon: Icons.add_rounded, onTap: () => _zoomBy(1)),
                      const SizedBox(height: 6),
                      _MapBtn(
                        icon: Icons.remove_rounded,
                        onTap: () => _zoomBy(-1),
                      ),
                      const SizedBox(height: 6),
                      _MapBtn(
                        icon: Icons.storefront_rounded,
                        onTap: _recenterToStore,
                      ),
                      const SizedBox(height: 6),
                      _MapBtn(
                        icon: _locatingGps
                            ? Icons.gps_fixed_rounded
                            : Icons.my_location_rounded,
                        onTap: _locateMyGps,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSize(
          duration: NfMotion.medium,
          curve: NfMotion.glide,
          child: (_detectedPoiAddr == null || _detectedPoiAddr!.isEmpty)
              ? const SizedBox.shrink()
              : Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: NfColors.leaf.withValues(alpha: isDark ? 0.22 : 0.11),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: NfColors.leaf.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.storefront_rounded,
                        size: 18,
                        color: isDark ? NfColors.mint : NfColors.forest,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Terdaftar: ${_detectedPoiName?.isNotEmpty == true ? _detectedPoiName! : _detectedPoiAddr!}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: NfColors.forest,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          NfMotion.tap();
                          setState(() {
                            _addrCtrl.text = _detectedPoiAddr!;
                            _detectedPoiName = null;
                            _detectedPoiAddr = null;
                          });
                        },
                        child: const Text(
                          'Isi Alamat',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),

        // 3. Label, Alamat Lengkap, Patokan, & Alamat Utama
        Wrap(
          spacing: 8,
          children: [
            for (final lbl in _labelPresets)
              ChoiceChip(
                label: Text(lbl),
                selected: _label == lbl,
                onSelected: (_) => setState(() => _label = lbl),
              ),
          ],
        ),
        AnimatedSize(
          duration: NfMotion.fast,
          curve: NfMotion.glide,
          child: _label == 'Lainnya'
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: NfUnderlineField(
                    controller: _customLabelCtrl,
                    label: 'Tulis label alamat (mis. Kontrakan / Toko Ibu)',
                    icon: Icons.label_outline_rounded,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 12),
        if (widget.shopVm.settings.googleMapsApiKey.trim().isNotEmpty && _gmapFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 15, color: NfColors.amber),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Google Maps sedang dialihkan ke peta cadangan.',
                    style: TextStyle(fontSize: 11.2, color: NfColors.amber),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _gmapFailed = false),
                  child: const Text('Coba lagi', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),
        NfUnderlineField(
          controller: _addrCtrl,
          label: 'Alamat Lengkap (terisi otomatis dari pin)',
          icon: Icons.location_on_outlined,
          onChanged: (_) => _manualAddrDirty = true,
        ),
        const SizedBox(height: 10),
        NfUnderlineField(
          controller: _noteCtrl,
          label: 'Patokan / Nomor Rumah / Pagar',
          icon: Icons.signpost_outlined,
        ),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _isDefault,
          onChanged: (v) => setState(() => _isDefault = v),
          title: const Text(
            'Jadikan Alamat Utama',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'Otomatis terpilih setiap kali Anda berbelanja.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 14),
        NfPrimaryButton(
          label: 'Simpan & Pakai Alamat',
          accentColor: accent,
          isLoading: _saving,
          onPressed: _saveEntry,
        ),
      ],
    );
  }
}

class _MapBtn extends StatelessWidget {
  const _MapBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: NfColors.inkLight),
        ),
      ),
    );
  }
}
