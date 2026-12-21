import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'nf_google_map_view.dart';

/// Peta Lacak Posisi Kurir Live berbasis **Google Maps asli**:
/// - **Rute jalan raya asli** (Google Directions API → fallback OSRM jalan raya → garis putus bila offline).
/// - **Kamera tetap stabil** saat pelanggan memperbesar/menggeser peta (tidak melompat ke lokasi HP).
/// - Menampilkan info **Alamat Tujuan**, waktu pembaruan GPS kurir, & 3 tombol fokus (`Kurir`, `Tujuan`, `Rute`).
/// - Tombol ubah titik tujuan menyediakan pilihan aman: **Pin Alamat Tersimpan** vs **GPS HP Saat Ini**.
class LiveCourierMapSheet extends StatefulWidget {
  const LiveCourierMapSheet({
    super.key,
    required this.orderCode,
    required this.shopVm,
    this.memberPhone = '',
  });

  final String orderCode;
  final ShopViewModel shopVm;
  final String memberPhone;

  static Future<void> show(
    BuildContext context, {
    required String orderCode,
    required ShopViewModel shopVm,
    String memberPhone = '',
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      enableDrag: false,
      builder: (_) => LiveCourierMapSheet(
        orderCode: orderCode,
        shopVm: shopVm,
        memberPhone: memberPhone,
      ),
    );
  }

  @override
  State<LiveCourierMapSheet> createState() => _LiveCourierMapSheetState();
}

class _LiveCourierMapSheetState extends State<LiveCourierMapSheet> {
  final _osmCtrl = MapController();
  final _gmapCtrl = NfGoogleLiveMapController();
  Timer? _pollTimer;
  bool _pollInFlight = false;
  String _mapStyle = 'simpel';
  bool _sendingPin = false;
  bool _gmapsFailed = false;
  LiveRouteInfo? _roadRouteInfo;
  List<LatLng> _osmRoadPoints = const [];
  String _lastOsmRouteKey = '';

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) async {
      if (!mounted || _pollInFlight) return;
      _pollInFlight = true;
      try {
        await widget.shopVm.refreshOrders(
          phone: widget.memberPhone,
          silent: true,
        );
      } finally {
        _pollInFlight = false;
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _osmCtrl.dispose();
    super.dispose();
  }

  OnlineOrderSummary? _findOrder() {
    final target = widget.orderCode.trim().toLowerCase();
    for (final o in widget.shopVm.orders) {
      if (o.orderCode.trim().toLowerCase() == target ||
          o.orderId.trim().toLowerCase() == target) {
        return o;
      }
    }
    return null;
  }

  Future<void> _fetchOsmRoadRouteIfNeeded(LatLng? orig, LatLng? dest) async {
    if (orig == null || dest == null) return;
    final key =
        '${orig.latitude.toStringAsFixed(3)},${orig.longitude.toStringAsFixed(3)}->${dest.latitude.toStringAsFixed(3)},${dest.longitude.toStringAsFixed(3)}';
    if (key == _lastOsmRouteKey) return;
    _lastOsmRouteKey = key;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final url =
          'https://router.project-osrm.org/route/v1/driving/${orig.longitude},${orig.latitude};${dest.longitude},${dest.latitude}?overview=full&geometries=geojson';
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) return;
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      if (json is! Map || json['routes'] is! List) return;
      final routes = json['routes'] as List;
      if (routes.isEmpty || routes.first is! Map) return;
      final r0 = routes.first as Map;
      final geom = r0['geometry'];
      final coords = geom is Map ? geom['coordinates'] : null;
      if (coords is! List || coords.length < 2) return;
      final pts = <LatLng>[];
      for (final c in coords) {
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
          pts.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()));
        }
      }
      if (!mounted || pts.length < 2) return;
      final distM = (r0['distance'] as num?)?.toDouble() ?? 0;
      final durS = (r0['duration'] as num?)?.toDouble() ?? 0;
      setState(() {
        _osmRoadPoints = pts;
        if (distM > 0) {
          _roadRouteInfo = LiveRouteInfo(
            distanceMeters: distM,
            durationSeconds: durS,
            isRoadRoute: true,
          );
        }
      });
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _updateDestinationPin(OnlineOrderSummary ord) async {
    if (_sendingPin) return;
    final savedAddr = widget.shopVm.selectedAddress;
    final hasSavedPin = savedAddr != null && savedAddr.hasPin;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Atur Titik Alamat Tujuan',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pastikan titik rumah sesuai alamat tujuan pesanan (bukan lokasi HP jika Anda sedang di luar rumah).',
                  style: TextStyle(
                    fontSize: 11.8,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                ),
                const SizedBox(height: 10),
                if (hasSavedPin)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.home_rounded, color: NfColors.forest),
                    title: Text(
                      'Pakai Pin Alamat "${savedAddr.label}"',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      savedAddr.address,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.of(ctx).pop('saved'),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.my_location_rounded, color: Color(0xFF0284C7)),
                  title: const Text(
                    'Pakai GPS HP Saat Ini',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Pilih ini hanya jika Anda sedang berada di lokasi tujuan pengiriman.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onTap: () => Navigator.of(ctx).pop('gps'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice == 'saved' && hasSavedPin) {
      setState(() => _sendingPin = true);
      try {
        final ok = await widget.shopVm.shareOrderCustomerPin(
          order: ord,
          lat: savedAddr.lat!,
          lng: savedAddr.lng!,
          phone: widget.memberPhone,
        );
        if (!mounted) return;
        NfToast.show(
          context,
          ok
              ? 'Titik tujuan diperbarui ke pin "${savedAddr.label}".'
              : 'Gagal memperbarui titik alamat tujuan.',
          isSuccess: ok,
          isError: !ok,
        );
      } finally {
        if (mounted) setState(() => _sendingPin = false);
      }
      return;
    }

    setState(() => _sendingPin = true);
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        throw Exception('GPS HP sedang mati. Aktifkan Lokasi terlebih dahulu.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Izin lokasi diperlukan untuk membagikan titik GPS.');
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
        throw Exception('Sinyal GPS terlalu lemah. Coba lagi di tempat terbuka.');
      }
      final ok = await widget.shopVm.shareOrderCustomerPin(
        order: ord,
        lat: pos.latitude,
        lng: pos.longitude,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      if (ok) NfMotion.success();
      NfToast.show(
        context,
        ok
            ? 'Titik tujuan tersimpan! Notif kurir mendekat aktif.'
            : 'Gagal menyimpan titik lokasi rumah.',
        isSuccess: ok,
        isError: !ok,
      );
    } catch (e) {
      if (!mounted) return;
      NfToast.show(
        context,
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _sendingPin = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.88,
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: ListenableBuilder(
          listenable: widget.shopVm,
          builder: (context, _) {
            final ord = _findOrder();
            final br = widget.shopVm.activeBranch;
            final gKey = widget.shopVm.settings.googleMapsApiKey.trim();
            final useGoogleMaps = gKey.isNotEmpty && !_gmapsFailed;

            final storePt = LatLng(br.lat, br.lng);
            final custPt = (ord?.customerLat != null && ord?.customerLng != null)
                ? LatLng(ord!.customerLat!, ord.customerLng!)
                : null;
            final courPt = (ord?.courierLat != null && ord?.courierLng != null)
                ? LatLng(ord!.courierLat!, ord.courierLng!)
                : null;
            final center = courPt ?? custPt ?? storePt;

            if (!useGoogleMaps && custPt != null) {
              _fetchOsmRoadRouteIfNeeded(courPt ?? storePt, custPt);
            }

            String statusTxt = 'Menunggu sinyal GPS kurir...';
            if (courPt != null && custPt != null) {
              final straightM =
                  const Distance().as(LengthUnit.Meter, courPt, custPt);
              final distM = _roadRouteInfo?.distanceMeters ?? (straightM * 1.28);
              if (straightM <= 65) {
                statusTxt = 'Kurir sudah sampai di depan alamat tujuan!';
              } else if (straightM <= 300) {
                statusTxt = 'Kurir sangat dekat (±${straightM.round()} m)';
              } else {
                final etaMin = _roadRouteInfo != null &&
                        _roadRouteInfo!.durationSeconds > 0
                    ? (_roadRouteInfo!.durationSeconds / 60.0)
                        .ceil()
                        .clamp(1, 120)
                    : (distM / 320.0).ceil().clamp(1, 120);
                final roadTag =
                    _roadRouteInfo?.isRoadRoute == true ? 'rute jalan' : '';
                statusTxt =
                    'Estimasi tiba ± $etaMin menit (${(distM / 1000).toStringAsFixed(1)} km${roadTag.isNotEmpty ? ' $roadTag' : ''})';
              }
            }
            final updatedRel = (ord?.courierUpdatedAt ?? '').isNotEmpty
                ? NfTime.formatRelative(ord!.courierUpdatedAt)
                : '';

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
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7)
                              .withValues(alpha: isDark ? 0.24 : 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.delivery_dining_rounded,
                          color: Color(0xFF0284C7),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Lacak Kurir #${widget.orderCode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              updatedRel.isNotEmpty
                                  ? '$statusTxt • GPS $updatedRel'
                                  : statusTxt,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.4,
                                fontWeight: FontWeight.w700,
                                color: isDark ? NfColors.mint : NfColors.forest,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (useGoogleMaps)
                            NfGoogleLiveTrackingMap(
                              apiKey: gKey,
                              storeLat: br.lat,
                              storeLng: br.lng,
                              customerLat: ord?.customerLat,
                              customerLng: ord?.customerLng,
                              courierLat: ord?.courierLat,
                              courierLng: ord?.courierLng,
                              courierName: (ord?.courierName ?? '').isNotEmpty
                                  ? ord!.courierName
                                  : 'Kurir NutriFresh',
                              mapStyle: _mapStyle,
                              controller: _gmapCtrl,
                              onRouteInfo: (info) {
                                if (mounted) {
                                  setState(() => _roadRouteInfo = info);
                                }
                              },
                              onAuthFailure: () {
                                if (mounted) {
                                  setState(() => _gmapsFailed = true);
                                }
                              },
                            )
                          else
                            FlutterMap(
                              mapController: _osmCtrl,
                              options: MapOptions(
                                initialCenter: center,
                                initialZoom: 15.0,
                                maxZoom: 19.0,
                                minZoom: 5.0,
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
                                if (_osmRoadPoints.length >= 2)
                                  PolylineLayer(
                                    polylines: [
                                      Polyline(
                                        points: _osmRoadPoints,
                                        strokeWidth: 7,
                                        color: const Color(0xFF0369A1),
                                      ),
                                      Polyline(
                                        points: _osmRoadPoints,
                                        strokeWidth: 4,
                                        color: const Color(0xFF38BDF8),
                                      ),
                                    ],
                                  )
                                else if (custPt != null)
                                  PolylineLayer(
                                    polylines: [
                                      Polyline(
                                        points: [courPt ?? storePt, custPt],
                                        strokeWidth: 3.5,
                                        color: const Color(0xFF0284C7),
                                      ),
                                    ],
                                  ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: storePt,
                                      width: 38,
                                      height: 38,
                                      child: const _MapPin(
                                        icon: Icons.storefront_rounded,
                                        color: NfColors.forest,
                                      ),
                                    ),
                                    if (custPt != null)
                                      Marker(
                                        point: custPt,
                                        width: 40,
                                        height: 40,
                                        child: const _MapPin(
                                          icon: Icons.home_rounded,
                                          color: NfColors.danger,
                                        ),
                                      ),
                                    if (courPt != null)
                                      Marker(
                                        point: courPt,
                                        width: 44,
                                        height: 44,
                                        child: const _MapPin(
                                          icon: Icons.delivery_dining_rounded,
                                          color: Color(0xFF0284C7),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          // Pill mode peta berlatar opak lembut agar selalu terbaca jelas di atas ikon peta/satelit
                          Positioned(
                            top: 10,
                            right: 10,
                            child: Container(
                              width: 198,
                              decoration: BoxDecoration(
                                color: (isDark
                                        ? NfColors.surfaceDark
                                        : Colors.white)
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
                                height: 32,
                                fontSize: 10.6,
                                onSelect: (v) => setState(() => _mapStyle = v),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 10,
                            bottom: 12,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MapFab(
                                  icon: Icons.delivery_dining_rounded,
                                  tooltip: 'Fokus Kurir',
                                  color: const Color(0xFF0284C7),
                                  isDark: isDark,
                                  onTap: () {
                                    NfMotion.tap();
                                    if (courPt == null) {
                                      NfToast.show(
                                        context,
                                        'Posisi GPS kurir belum tersedia.',
                                      );
                                      return;
                                    }
                                    if (useGoogleMaps) {
                                      _gmapCtrl.focusCourier();
                                    } else {
                                      _osmCtrl.move(courPt, 16.5);
                                    }
                                  },
                                ),
                                if (custPt != null) ...[
                                  const SizedBox(height: 8),
                                  _MapFab(
                                    icon: Icons.home_rounded,
                                    tooltip: 'Fokus Alamat Tujuan',
                                    color: NfColors.danger,
                                    isDark: isDark,
                                    onTap: () {
                                      NfMotion.tap();
                                      if (useGoogleMaps) {
                                        _gmapCtrl.focusDestination();
                                      } else {
                                        _osmCtrl.move(custPt, 16.5);
                                      }
                                    },
                                  ),
                                ],
                                const SizedBox(height: 8),
                                _MapFab(
                                  icon: Icons.fit_screen_rounded,
                                  tooltip: 'Lihat Seluruh Rute',
                                  color: isDark ? NfColors.mint : NfColors.forest,
                                  isDark: isDark,
                                  onTap: () {
                                    NfMotion.tap();
                                    if (useGoogleMaps) {
                                      _gmapCtrl.fitAll();
                                    } else {
                                      _osmCtrl.move(center, 14.5);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (ord != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, 2, 14, bottomPad + 14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? NfColors.elevatedDark : NfColors.ivory,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDark
                              ? NfColors.hairlineDark
                              : NfColors.hairlineLight,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.home_rounded,
                            size: 18,
                            color: NfColors.danger,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  custPt != null
                                      ? 'Alamat Tujuan (Pin Aktif)'
                                      : 'Alamat Tujuan Belum Ber-Pin',
                                  style: const TextStyle(
                                    fontSize: 11.4,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (ord.address.isNotEmpty)
                                  Text(
                                    ord.address,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 7,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _sendingPin
                                ? null
                                : () => _updateDestinationPin(ord),
                            child: Text(
                              _sendingPin
                                  ? 'Menyimpan...'
                                  : (custPt == null
                                      ? 'Pasang Pin'
                                      : 'Ubah Titik'),
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MapFab extends StatelessWidget {
  const _MapFab({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: (isDark ? NfColors.surfaceDark : Colors.white)
          .withValues(alpha: 0.95),
      shape: const CircleBorder(),
      elevation: 3,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 19, color: color),
          ),
        ),
      ),
    );
  }
}

class _MapPin extends StatelessWidget {
  const _MapPin({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: 19),
    );
  }
}
