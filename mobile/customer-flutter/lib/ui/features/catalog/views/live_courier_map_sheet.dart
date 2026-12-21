import 'dart:async';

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

/// Peta Lacak Posisi Kurir Live berbasis **Google Maps asli** (sama seperti pemilih alamat & web),
/// lengkap dengan polling tiap 2,5 detik, marker kurir meluncur halus, rute putus-putus,
/// ETA menit, status dekat/sampai, dan tombol **Bagikan Titik Rumah GPS**.
/// Fallback otomatis ke `flutter_map` bila Google Maps API key belum diisi.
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
  String _mapStyle = 'simpel';
  bool _sendingPin = false;
  bool _gmapsFailed = false;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      if (mounted) {
        widget.shopVm.refreshOrders(phone: widget.memberPhone, silent: true);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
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

  Future<void> _shareMyGps(OnlineOrderSummary ord) async {
    setState(() => _sendingPin = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Izin lokasi diperlukan untuk membagikan titik rumah.');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      final ok = await widget.shopVm.shareOrderCustomerPin(
        order: ord,
        lat: pos.latitude,
        lng: pos.longitude,
        phone: widget.memberPhone,
      );
      if (!mounted) return;
      NfMotion.success();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Titik rumah tersimpan! Notif kurir mendekat aktif.'
                : 'Gagal menyimpan titik lokasi rumah.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingPin = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.86,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          builder: (_, __) => ListenableBuilder(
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

              String statusTxt = 'Menunggu sinyal GPS kurir...';
              if (courPt != null && custPt != null) {
                final distM =
                    const Distance().as(LengthUnit.Meter, courPt, custPt);
                if (distM <= 65) {
                  statusTxt = 'Kurir sudah sampai di depan rumah!';
                } else if (distM <= 300) {
                  statusTxt = 'Kurir sangat dekat (${distM.round()} m)';
                } else {
                  final etaMin = (distM / 280.0).ceil().clamp(1, 90);
                  statusTxt =
                      'Estimasi tiba ± $etaMin menit (${(distM / 1000).toStringAsFixed(1)} km)';
                }
              }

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
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                statusTxt,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? NfColors.mint
                                      : NfColors.forest,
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
                            Positioned(
                              top: 10,
                              right: 10,
                              child: SizedBox(
                                width: 196,
                                child: NfSlidingSegment(
                                  options: const ['simpel', 'bersih', 'satelit'],
                                  labels: const ['Simpel', 'Bersih', 'Satelit'],
                                  selected: _mapStyle,
                                  height: 30,
                                  fontSize: 10.5,
                                  onSelect: (v) =>
                                      setState(() => _mapStyle = v),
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
                                    onTap: () {
                                      NfMotion.tap();
                                      if (useGoogleMaps) {
                                        _gmapCtrl.focusCourier();
                                      } else if (courPt != null) {
                                        _osmCtrl.move(courPt, 16.5);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  _MapFab(
                                    icon: Icons.fit_screen_rounded,
                                    tooltip: 'Lihat Rute',
                                    color: NfColors.forest,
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
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: NfPrimaryButton(
                                label: custPt == null
                                    ? 'Bagikan Titik Rumah'
                                    : 'Perbarui Titik Rumah',
                                height: 44,
                                accentColor: NfColors.forest,
                                isLoading: _sendingPin,
                                onPressed: () => _shareMyGps(ord),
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
      ),
    );
  }
}

class _MapFab extends StatelessWidget {
  const _MapFab({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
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
