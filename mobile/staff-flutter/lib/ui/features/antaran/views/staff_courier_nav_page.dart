import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/staff_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'staff_gmap_canvas.dart';
import 'staff_osrm_router.dart';

/// Peta Navigasi Kurir **Di Dalam Aplikasi** (Tanpa keluar ke aplikasi Google Maps!):
/// - Menggunakan **Google Maps Grab-Style** dengan pengaman batas kuota bulanan gratis (`canUseGoogleMapsThisMonth`)
///   + fallback mulus otomatis ke **OpenStreetMap (`flutter_map`)** jika offline/kuota penuh.
/// - Rute jalan raya & panduan belokan (turn-by-turn Bahasa Indonesia) **100% GRATIS UNLIMITED lewat OSRM ($0)**.
/// - Kontrol lengkap: `Ikuti Saya`, `Lihat Rute`, `Sudah Sampai` (push ke pelanggan), `Telp`, `WA`, & `Selesai Antar`.
class StaffCourierNavPage extends StatefulWidget {
  const StaffCourierNavPage({
    super.key,
    required this.order,
    required this.vm,
    this.targetDest,
  });

  final CourierOrder order;
  final StaffViewModel vm;
  final CourierDest? targetDest;

  static Future<bool?> open(
    BuildContext context, {
    required CourierOrder order,
    required StaffViewModel vm,
    CourierDest? targetDest,
  }) {
    return Navigator.of(context).push<bool>(
      NfMotion.glideRoute<bool>(
        StaffCourierNavPage(order: order, vm: vm, targetDest: targetDest),
      ),
    );
  }

  @override
  State<StaffCourierNavPage> createState() => _StaffCourierNavPageState();
}

class _StaffCourierNavPageState extends State<StaffCourierNavPage> {
  final _gmapCtrl = StaffGmapController();
  final _osmCtrl = MapController();

  bool _useVectorMap = false;
  String _mapEngine = 'openfreemap';
  bool _followCourier = true;
  bool _showAllSteps = false;
  bool _pingingArrived = false;

  LatLng? _destPoint;
  LatLng? _courierPoint;
  OsrmRouteResult? _route;
  bool _loadingRoute = false;
  DateTime? _lastRouteAt;
  LatLng? _lastRouteOrigin;
  StreamSubscription<Position>? _posSub;

  String get _destAddress =>
      widget.targetDest?.address.isNotEmpty == true
          ? widget.targetDest!.address
          : widget.order.address;

  @override
  void initState() {
    super.initState();
    _useVectorMap = !kIsWeb;
    _initCoordinates();
  }

  Future<void> _initCoordinates() async {
    final geo = widget.vm.myBranchGeo;

    // 1. Tentukan titik tujuan (multi-dest pin -> order customer pin -> fallback geocode alamat gratis)
    LatLng? dest;
    if (widget.targetDest?.lat != null && widget.targetDest?.lng != null) {
      dest = LatLng(widget.targetDest!.lat!, widget.targetDest!.lng!);
    } else if (widget.order.hasCustomerPin) {
      dest = LatLng(widget.order.customerLat!, widget.order.customerLng!);
    } else if (_destAddress.isNotEmpty) {
      dest = await StaffOsrmRouter.geocodeAddressNearStore(
        _destAddress,
        storeLat: geo.lat,
        storeLng: geo.lng,
      );
    }
    dest ??= LatLng(geo.lat, geo.lng);
    if (!mounted) return;
    setState(() => _destPoint = dest);

    // 2. Titik awal kurir (GPS terkini / live terakhir / toko)
    if (widget.vm.gps.hasCoords) {
      _courierPoint = LatLng(widget.vm.gps.lat!, widget.vm.gps.lng!);
    } else if (widget.order.courierLiveLat != null &&
        widget.order.courierLiveLng != null) {
      _courierPoint = LatLng(
        widget.order.courierLiveLat!,
        widget.order.courierLiveLng!,
      );
    } else {
      _courierPoint = LatLng(geo.lat, geo.lng);
    }
    if (mounted) setState(() {});

    // 3. Ambil rute jalan raya gratis OSRM
    await _refreshRoute(force: true);

    // 4. Dengarkan pergerakan GPS kurir secara live
    _startGpsStream();
  }

  Future<void> _startGpsStream() async {
    try {
      final allowed = await StaffPermissionHelper.ensureLocation(
        context,
        subtitle:
            'GPS dibutuhkan untuk navigasi rute kurir dan memperbarui posisi live ke pelanggan.',
      );
      if (!allowed || !mounted) return;
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((pos) {
        if (!mounted) return;
        final next = LatLng(pos.latitude, pos.longitude);
        setState(() => _courierPoint = next);
        if (_followCourier && !_useVectorMap) {
          try {
            _osmCtrl.move(next, _osmCtrl.camera.zoom < 16 ? 16.5 : _osmCtrl.camera.zoom);
          } catch (_) {}
        }
        _refreshRoute(force: false);
      });
    } catch (_) {}
  }

  Future<void> _refreshRoute({required bool force}) async {
    final orig = _courierPoint;
    final dest = _destPoint;
    if (orig == null || dest == null || _loadingRoute) return;

    if (!force && _lastRouteOrigin != null && _lastRouteAt != null) {
      final movedM = haversineMeters(
        _lastRouteOrigin!.latitude,
        _lastRouteOrigin!.longitude,
        orig.latitude,
        orig.longitude,
      );
      final elapsedSec = DateTime.now().difference(_lastRouteAt!).inSeconds;
      if (movedM < 55 && elapsedSec < 25) return;
    }

    _loadingRoute = true;
    _lastRouteOrigin = orig;
    _lastRouteAt = DateTime.now();
    try {
      final res = await StaffOsrmRouter.fetchDrivingRoute(
        origin: orig,
        destination: dest,
      );
      if (!mounted) return;
      if (res != null) {
        setState(() => _route = res);
        if (_useVectorMap && _gmapCtrl.isReady) {
          unawaited(_gmapCtrl.setRoadRoute(res.points));
        }
      }
    } finally {
      _loadingRoute = false;
    }
  }

  OsrmNavStep? get _activeStep {
    final steps = _route?.steps ?? const [];
    if (steps.isEmpty) return null;
    if (_courierPoint == null || steps.length == 1) return steps.first;
    // Pilih langkah berikutnya yang jaraknya paling relevan dari posisi kurir
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      if (i == 0 && s.maneuverType == 'depart' && steps.length > 1) {
        final d = haversineMeters(
          _courierPoint!.latitude,
          _courierPoint!.longitude,
          s.location.latitude,
          s.location.longitude,
        );
        if (d < 35) return steps[1];
      }
      final distToStep = haversineMeters(
        _courierPoint!.latitude,
        _courierPoint!.longitude,
        s.location.latitude,
        s.location.longitude,
      );
      if (distToStep > 22 || i == steps.length - 1) {
        return s;
      }
    }
    return steps.last;
  }

  Future<void> _sendArrivedPing() async {
    if (_pingingArrived) return;
    NfMotion.tap();
    setState(() => _pingingArrived = true);
    try {
      await widget.vm.pingCourierArrived(widget.order);
      if (mounted) {
        NfToast.show(context, 'Notif "Kurir Sudah Sampai" terkirim ke pelanggan!');
      }
    } catch (e) {
      if (mounted) NfToast.show(context, 'Gagal kirim notif: $e', isError: true);
    } finally {
      if (mounted) setState(() => _pingingArrived = false);
    }
  }

  void _openExternalGoogleMaps() {
    final d = _destPoint;
    final url = d != null
        ? 'https://www.google.com/maps/dir/?api=1&destination=${d.latitude},${d.longitude}&travelmode=motorcycle'
        : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(_destAddress)}';
    nfOpenExternalUrl(context, url);
  }

  @override
  void dispose() {
    _posSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final geo = widget.vm.myBranchGeo;
    final dest = _destPoint ?? LatLng(geo.lat, geo.lng);
    final cour = _courierPoint;
    final step = _activeStep;
    final topPad = MediaQuery.paddingOf(context).top;
    final botPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. KANVAS PETA: OpenFreeMap Bright Vector 60 FPS (Rp 0) / Google Maps, fallback OSM
          if (_useVectorMap)
            StaffGmapCanvas(
              apiKey: widget.vm.canUseGoogleMapsThisMonth
                  ? widget.vm.settings.googleMapsApiKey
                  : '',
              storeLat: geo.lat,
              storeLng: geo.lng,
              destLat: dest.latitude,
              destLng: dest.longitude,
              courierLat: cour?.latitude,
              courierLng: cour?.longitude,
              routePoints: _route?.points ?? const [],
              followCourier: _followCourier,
              controller: _gmapCtrl,
              onUserDrag: () {
                if (_followCourier && mounted) {
                  setState(() => _followCourier = false);
                }
              },
              onEngineChanged: (eng) {
                if (mounted) setState(() => _mapEngine = eng);
                if (eng == 'google') {
                  unawaited(widget.vm.recordGoogleMapLoad());
                }
              },
              onReady: () {
                if (_route != null && _route!.points.length >= 2) {
                  _gmapCtrl.setRoadRoute(_route!.points);
                }
              },
              onFailure: () {
                if (mounted) setState(() => _useVectorMap = false);
              },
            )
          else
            FlutterMap(
              mapController: _osmCtrl,
              options: MapOptions(
                initialCenter: cour ?? dest,
                initialZoom: 15.8,
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _followCourier && mounted) {
                    setState(() => _followCourier = false);
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'id.my.nutrifresh.staff',
                ),
                if (_route != null && _route!.points.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _route!.points,
                        color: const Color(0xFF0F766E),
                        strokeWidth: 7.5,
                      ),
                      Polyline(
                        points: _route!.points,
                        color: const Color(0xFF2DD4BF),
                        strokeWidth: 4.2,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(geo.lat, geo.lng),
                      width: 38,
                      height: 38,
                      child: const _MapPinBadge(color: Color(0xFF1B4332), icon: Icons.storefront_rounded),
                    ),
                    Marker(
                      point: dest,
                      width: 44,
                      height: 44,
                      child: const _MapPinBadge(color: Color(0xFFDC2626), icon: Icons.home_rounded),
                    ),
                    if (cour != null)
                      Marker(
                        point: cour,
                        width: 46,
                        height: 46,
                        child: const _MapPinBadge(color: Color(0xFF0F766E), icon: Icons.two_wheeler_rounded),
                      ),
                  ],
                ),
              ],
            ),

          // 2. BANNER NAVIGASI BELOKAN ATAS (Turn-by-Turn OSRM Gratis!)
          Positioned(
            top: topPad + 10,
            left: 12,
            right: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Material(
                  color: const Color(0xFF0E3B28),
                  elevation: 10,
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () {
                      NfMotion.tap();
                      setState(() => _showAllSteps = !_showAllSteps);
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2DD4BF).withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              step?.icon ?? Icons.navigation_rounded,
                              color: const Color(0xFF99F6E4),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  step?.instruction ?? 'Menghitung rute jalan terbaik...',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    if (_route != null)
                                      Text(
                                        '${_route!.distanceLabel} • ±${_route!.etaLabel}',
                                        style: const TextStyle(
                                          color: Color(0xFF99F6E4),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    else
                                      const Text(
                                        'Rute OSRM Gratis',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11,
                                        ),
                                      ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        _useVectorMap
                                            ? (_mapEngine == 'google'
                                                ? 'GMaps'
                                                : 'Peta Vektor')
                                            : 'OSM Hemat',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            _showAllSteps
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_showAllSteps && (_route?.steps.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 200),
                    decoration: BoxDecoration(
                      color: (isDark ? NfColors.cardDark : Colors.white).withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 16, offset: Offset(0, 6)),
                      ],
                    ),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shrinkWrap: true,
                      itemCount: _route!.steps.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final st = _route!.steps[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(st.icon, size: 19, color: const Color(0xFF0F766E)),
                          title: Text(
                            st.instruction,
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w700),
                          ),
                          trailing: Text(
                            st.distanceLabel,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: NfColors.mutedLight),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 3. KONTROL PETA SAMPING KANAN
          Positioned(
            right: 12,
            bottom: botPad + 215,
            child: Column(
              children: [
                _FloatingMapBtn(
                  icon: Icons.my_location_rounded,
                  active: _followCourier,
                  tooltip: 'Ikuti Kurir',
                  onTap: () {
                    NfMotion.tap();
                    setState(() => _followCourier = true);
                    if (_useVectorMap) {
                      _gmapCtrl.focusCourier();
                    } else if (cour != null) {
                      _osmCtrl.move(cour, 16.8);
                    }
                  },
                ),
                const SizedBox(height: 8),
                _FloatingMapBtn(
                  icon: Icons.alt_route_rounded,
                  tooltip: 'Lihat Semua Rute',
                  onTap: () {
                    NfMotion.tap();
                    setState(() => _followCourier = false);
                    if (_useVectorMap) {
                      _gmapCtrl.fitAll();
                    } else if (cour != null) {
                      _osmCtrl.move(
                        LatLng((cour.latitude + dest.latitude) / 2, (cour.longitude + dest.longitude) / 2),
                        14.2,
                      );
                    }
                  },
                ),
                const SizedBox(height: 8),
                _FloatingMapBtn(
                  icon: Icons.add_rounded,
                  tooltip: 'Perbesar',
                  onTap: () {
                    if (_useVectorMap) {
                      _gmapCtrl.zoomBy(1);
                    } else {
                      _osmCtrl.move(_osmCtrl.camera.center, _osmCtrl.camera.zoom + 1);
                    }
                  },
                ),
                const SizedBox(height: 6),
                _FloatingMapBtn(
                  icon: Icons.remove_rounded,
                  tooltip: 'Perkecil',
                  onTap: () {
                    if (_useVectorMap) {
                      _gmapCtrl.zoomBy(-1);
                    } else {
                      _osmCtrl.move(_osmCtrl.camera.center, _osmCtrl.camera.zoom - 1);
                    }
                  },
                ),
                const SizedBox(height: 8),
                _FloatingMapBtn(
                  icon: Icons.open_in_new_rounded,
                  tooltip: 'Buka Suara GMaps',
                  onTap: _openExternalGoogleMaps,
                ),
              ],
            ),
          ),

          // 4. KARTU AKSI KURIR BAWAH
          Positioned(
            left: 12,
            right: 12,
            bottom: botPad + 12,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? NfColors.cardDark : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                ),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 24, offset: Offset(0, 8)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.order.customerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              _destAddress.isNotEmpty
                                  ? _destAddress
                                  : 'Titik tujuan pada peta',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: widget.order.isUnpaidCod
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          widget.order.isUnpaidCod
                              ? 'COD ${formatStaffRupiah(widget.order.codDueAmount)}'
                              : 'LUNAS',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: widget.order.isUnpaidCod
                                ? const Color(0xFFB45309)
                                : const Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pingingArrived ? null : _sendArrivedPing,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: _pingingArrived
                            ? const NfFruitMorphLoader(
                                size: 16,
                                strokeWidth: 1.8,
                                color: NfColors.forest,
                              )
                            : const Icon(Icons.notifications_active_rounded, size: 16),
                        label: const Text(
                          'Sampai',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (widget.order.customerPhone.isNotEmpty) ...[
                        IconButton.filledTonal(
                          onPressed: () => nfOpenExternalUrl(
                            context,
                            'tel:${widget.order.customerPhone}',
                          ),
                          icon: const Icon(Icons.call_rounded, size: 18),
                          tooltip: 'Telepon',
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          onPressed: () {
                            final phone = normalizeWaPhoneId(widget.order.customerPhone);
                            final txt = Uri.encodeComponent(
                              'Halo Kak ${widget.order.customerName}, saya kurir NutriFresh sedang menuju lokasi untuk pesanan #${widget.order.orderCode}.',
                            );
                            nfOpenExternalUrl(context, 'https://wa.me/$phone?text=$txt');
                          },
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          tooltip: 'WhatsApp',
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => Navigator.of(context).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.check_circle_rounded, size: 17),
                          label: const Text(
                            'Selesai Antar',
                            style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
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

class _MapPinBadge extends StatelessWidget {
  const _MapPinBadge({required this.color, required this.icon});
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
      ),
      child: Icon(icon, color: Colors.white, size: 20),
    );
  }
}

class _FloatingMapBtn extends StatelessWidget {
  const _FloatingMapBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active
            ? const Color(0xFF0F766E)
            : (isDark ? NfColors.cardDark : Colors.white),
        elevation: 6,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              icon,
              size: 20,
              color: active
                  ? Colors.white
                  : (isDark ? Colors.white : const Color(0xFF102218)),
            ),
          ),
        ),
      ),
    );
  }
}
