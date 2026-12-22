import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// Stub Web untuk StaffGmapCanvas (di Web otomatis langsung pakai OpenStreetMap + OSRM $0).
class StaffGmapController {
  bool get isReady => false;
  Future<void> updatePositions({
    required double storeLat,
    required double storeLng,
    required double destLat,
    required double destLng,
    double? courierLat,
    double? courierLng,
    bool followCourier = false,
  }) async {}
  Future<void> setRoadRoute(List<LatLng> points) async {}
  Future<void> focusCourier() async {}
  Future<void> fitAll() async {}
  Future<void> zoomBy(double delta) async {}
}

class StaffGmapCanvas extends StatefulWidget {
  const StaffGmapCanvas({
    super.key,
    required this.apiKey,
    required this.storeLat,
    required this.storeLng,
    required this.destLat,
    required this.destLng,
    this.courierLat,
    this.courierLng,
    this.routePoints = const [],
    this.followCourier = true,
    required this.controller,
    required this.onUserDrag,
    required this.onReady,
    this.onEngineChanged,
    required this.onFailure,
  });

  final String apiKey;
  final double storeLat;
  final double storeLng;
  final double destLat;
  final double destLng;
  final double? courierLat;
  final double? courierLng;
  final List<LatLng> routePoints;
  final bool followCourier;
  final StaffGmapController controller;
  final VoidCallback onUserDrag;
  final VoidCallback onReady;
  final ValueChanged<String>? onEngineChanged;
  final VoidCallback onFailure;

  @override
  State<StaffGmapCanvas> createState() => _StaffGmapCanvasState();
}

class _StaffGmapCanvasState extends State<StaffGmapCanvas> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFailure());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
