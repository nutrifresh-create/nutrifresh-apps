import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Satu langkah navigasi turn-by-turn gratis dari OSRM (`steps=true`) dalam Bahasa Indonesia.
class OsrmNavStep {
  const OsrmNavStep({
    required this.instruction,
    required this.streetName,
    required this.distanceMeters,
    required this.maneuverType,
    required this.modifier,
    required this.location,
  });

  final String instruction;
  final String streetName;
  final double distanceMeters;
  final String maneuverType;
  final String modifier;
  final LatLng location;

  String get distanceLabel => distanceMeters >= 1000
      ? '${(distanceMeters / 1000).toStringAsFixed(1)} km'
      : '${distanceMeters.round()} m';

  IconData get icon {
    final t = maneuverType.toLowerCase();
    final m = modifier.toLowerCase();
    if (t == 'arrive') return Icons.flag_rounded;
    if (t == 'roundabout' || t == 'rotary') return Icons.roundabout_right_rounded;
    if (m.contains('uturn')) return Icons.u_turn_left_rounded;
    if (m == 'sharp left') return Icons.turn_sharp_left_rounded;
    if (m == 'sharp right') return Icons.turn_sharp_right_rounded;
    if (m == 'slight left') return Icons.turn_slight_left_rounded;
    if (m == 'slight right') return Icons.turn_slight_right_rounded;
    if (m.contains('left')) return Icons.turn_left_rounded;
    if (m.contains('right')) return Icons.turn_right_rounded;
    return Icons.straight_rounded;
  }
}

class OsrmRouteResult {
  const OsrmRouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.steps,
  });

  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final List<OsrmNavStep> steps;

  String get distanceLabel => distanceMeters >= 1000
      ? '${(distanceMeters / 1000).toStringAsFixed(1)} km'
      : '${distanceMeters.round()} m';

  String get etaLabel {
    final mins = (durationSeconds / 60.0).ceil().clamp(1, 999);
    return '$mins mnt';
  }
}

/// Mesin rute jalan raya & panduan belokan **100% GRATIS UNLIMITED ($0)** lewat OSRM Public API.
/// Tanpa menyentuh Google Directions API sehingga kuota Google Maps tidak pernah boros!
class StaffOsrmRouter {
  StaffOsrmRouter._();

  static Future<OsrmRouteResult?> fetchDrivingRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final url =
        'https://router.project-osrm.org/route/v1/driving/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}?overview=full&geometries=geojson&steps=true';
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final json = jsonDecode(res.body);
      if (json is! Map || json['routes'] is! List) return null;
      final routes = json['routes'] as List;
      if (routes.isEmpty || routes.first is! Map) return null;
      final r0 = routes.first as Map;

      final geom = r0['geometry'];
      final coords = geom is Map ? geom['coordinates'] : null;
      if (coords is! List || coords.length < 2) return null;
      final pts = <LatLng>[];
      for (final c in coords) {
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
          pts.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()));
        }
      }
      if (pts.length < 2) return null;

      final steps = <OsrmNavStep>[];
      final legs = r0['legs'] is List ? r0['legs'] as List : const [];
      for (final leg in legs.whereType<Map>()) {
        final rawSteps = leg['steps'] is List ? leg['steps'] as List : const [];
        for (final st in rawSteps.whereType<Map>()) {
          final man = st['maneuver'] is Map ? st['maneuver'] as Map : const {};
          final loc = man['location'] is List ? man['location'] as List : const [];
          if (loc.length < 2 || loc[0] is! num || loc[1] is! num) continue;
          final type = '${man['type'] ?? ''}'.trim();
          final mod = '${man['modifier'] ?? ''}'.trim();
          final street = '${st['name'] ?? ''}'.trim();
          final dist = (st['distance'] as num?)?.toDouble() ?? 0;
          steps.add(
            OsrmNavStep(
              instruction: formatIndonesianManeuver(
                type: type,
                modifier: mod,
                streetName: street,
              ),
              streetName: street,
              distanceMeters: dist,
              maneuverType: type,
              modifier: mod,
              location: LatLng(
                (loc[1] as num).toDouble(),
                (loc[0] as num).toDouble(),
              ),
            ),
          );
        }
      }

      return OsrmRouteResult(
        points: pts,
        distanceMeters: (r0['distance'] as num?)?.toDouble() ?? 0,
        durationSeconds: (r0['duration'] as num?)?.toDouble() ?? 0,
        steps: steps,
      );
    } catch (_) {
      return null;
    }
  }

  /// Cari koordinat alamat teks gratis via Photon/Nominatim sekitar Cilacap (bila order belum punya pin GPS).
  static Future<LatLng?> geocodeAddressNearStore(
    String address, {
    required double storeLat,
    required double storeLng,
  }) async {
    final q = address.trim();
    if (q.length < 4) return null;
    try {
      final enc = Uri.encodeQueryComponent(q);
      final url =
          'https://nominatim.openstreetmap.org/search?format=json&limit=1&countrycodes=id&q=$enc';
      final res = await http.get(
        Uri.parse(url),
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final list = jsonDecode(res.body);
        if (list is List && list.isNotEmpty && list.first is Map) {
          final lat = double.tryParse('${list.first['lat']}');
          final lng = double.tryParse('${list.first['lon']}');
          if (lat != null && lng != null) return LatLng(lat, lng);
        }
      }
    } catch (_) {}
    return null;
  }

  static String formatIndonesianManeuver({
    required String type,
    required String modifier,
    required String streetName,
  }) {
    final t = type.toLowerCase();
    final m = modifier.toLowerCase();
    final road = streetName.isNotEmpty ? ' ke $streetName' : '';
    if (t == 'arrive') {
      if (m.contains('left')) return 'Tujuan di sebelah kiri Anda';
      if (m.contains('right')) return 'Tujuan di sebelah kanan Anda';
      return 'Anda telah sampai di alamat tujuan';
    }
    if (t == 'depart') {
      return streetName.isNotEmpty ? 'Mulai lewat $streetName' : 'Mulai perjalanan antar';
    }
    if (t == 'roundabout' || t == 'rotary') {
      return 'Masuk bundaran$road';
    }
    if (m.contains('uturn')) return 'Putar balik$road';
    if (m == 'sharp left') return 'Belok tajam kiri$road';
    if (m == 'sharp right') return 'Belok tajam kanan$road';
    if (m == 'slight left') return 'Serong kiri$road';
    if (m == 'slight right') return 'Serong kanan$road';
    if (m.contains('left')) return 'Belok kiri$road';
    if (m.contains('right')) return 'Belok kanan$road';
    return streetName.isNotEmpty ? 'Lurus terus di $streetName' : 'Lurus terus ikuti jalan';
  }
}
