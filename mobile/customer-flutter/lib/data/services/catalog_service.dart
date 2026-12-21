import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';

/// Saran lokasi dari Photon / Nominatim Indonesia (sama seperti `web/index.html`).
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.name,
    required this.lat,
    required this.lng,
    this.shortName = '',
    this.isPoi = false,
    this.distKm = 9999,
  });

  final String name;
  final String shortName;
  final double lat;
  final double lng;
  final bool isPoi;
  final double distKm;

  String get distanceLabel {
    if (distKm >= 999) return '';
    return distKm < 1
        ? '${(distKm * 1000).round()} m'
        : '${distKm.toStringAsFixed(1)} km';
  }
}

/// Service data belanja live NutriFresh (katalog, pengaturan toko, checkout online, pesanan, voucher).
class CatalogService {
  CatalogService({SupabaseClient? client}) : _overrideClient = client;

  final SupabaseClient? _overrideClient;
  SupabaseClient get _client => _overrideClient ?? Supabase.instance.client;

  Future<List<Map<String, dynamic>>> fetchProducts({int limit = 500}) async {
    // Prioritaskan view publik `nf_inventory_public` yang sudah membersihkan `cost` & resep internal.
    try {
      final res = await _client
          .from('nf_inventory_public')
          .select('id, name, category, unit, price, stock, active, img_url, data')
          .eq('tenant_id', SupabaseConfig.tenantId)
          .eq('active', true)
          .order('name', ascending: true)
          .limit(limit);
      final list = (res as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
      if (list.isNotEmpty) return list;
    } catch (_) {}
    final res = await _client
        .from('nf_inventory')
        .select('id, name, category, unit, price, stock, active, img_url, data')
        .eq('tenant_id', SupabaseConfig.tenantId)
        .eq('active', true)
        .order('name', ascending: true)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> fetchStoreSettings() async {
    final row = await _client
        .from('nf_settings')
        .select('id, data')
        .eq('tenant_id', SupabaseConfig.tenantId)
        .eq('id', 'store_settings')
        .maybeSingle();
    if (row == null) return const {};
    final data = row['data'];
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  Future<Map<String, dynamic>> submitOnlineOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    required String deliveryMode,
    required String address,
    required String paymentMethod,
    required int estimatedTotal,
    String voucherCode = '',
    String voucherTitle = '',
    String branchId = SupabaseConfig.defaultBranchId,
    String? idempotencyKey,
  }) async {
    final idem = idempotencyKey ?? _makeIdemKey('ORD');
    final params = <String, dynamic>{
      'p_customer_name': customerName.trim(),
      'p_customer_phone': customerPhone.trim(),
      'p_items': items,
      'p_delivery_mode': deliveryMode.trim(),
      'p_address': address.trim(),
      'p_payment_method': paymentMethod.trim(),
      'p_voucher_code': voucherCode.trim(),
      'p_voucher_title': voucherTitle.trim(),
      'p_estimated_total': estimatedTotal < 0 ? 0 : estimatedTotal,
      'p_branch_id': branchId.trim(),
      'p_tenant_id': SupabaseConfig.tenantId,
    };

    try {
      final res = await _client.rpc(
        'nf_submit_online_order',
        params: {...params, 'p_idempotency_key': idem},
      );
      return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    } catch (e) {
      // Fallback bila fungsi RPC server belum menambahkan parameter idempotency.
      if ('$e'.contains('p_idempotency_key')) {
        final res = await _client.rpc('nf_submit_online_order', params: params);
        return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      }
      rethrow;
    }
  }

  String _normIdPhone(String raw) {
    final d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '';
    if (d.startsWith('0')) return '62${d.substring(1)}';
    if (d.startsWith('8')) return '62$d';
    return d;
  }

  Future<Map<String, dynamic>> fetchCustomerOrdersPayload({
    required List<Map<String, String>> refs,
    String phone = '',
    String sessionToken = '',
  }) async {
    final cleanRefs = refs
        .where((r) => (r['id'] ?? '').isNotEmpty && (r['token'] ?? '').isNotEmpty)
        .take(30)
        .map((r) => <String, dynamic>{'id': r['id']!, 'token': r['token']!})
        .toList();
    final cleanPhone = _normIdPhone(phone);
    final rawTok = sessionToken.trim().replaceFirst(RegExp(r'^SES:'), '');
    final sesAuth = rawTok.isNotEmpty ? 'SES:$rawTok' : '';

    // Server live NutriFresh memakai signature 3 parameter dengan
    // memberAuth: 'SES:<sessionToken>' di dalam p_refs (sama persis dengan web/supabase-adapter.js).
    final refsWithAuth = List<Map<String, dynamic>>.from(cleanRefs);
    if (sesAuth.isNotEmpty && cleanPhone.isNotEmpty) {
      refsWithAuth.add({'memberAuth': sesAuth});
    }
    try {
      final res = await _client.rpc(
        'nf_customer_get_orders',
        params: {
          'p_refs': refsWithAuth,
          'p_phone': cleanPhone,
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (res is Map) return Map<String, dynamic>.from(res);
      return const {};
    } catch (_) {
      // Fallback bila suatu saat server di-upgrade ke signature 4 parameter.
      final res = await _client.rpc(
        'nf_customer_get_orders',
        params: {
          'p_refs': cleanRefs,
          'p_phone': cleanPhone,
          'p_tenant_id': SupabaseConfig.tenantId,
          'p_session_token': rawTok,
        },
      );
      return res is Map ? Map<String, dynamic>.from(res) : const {};
    }
  }

  Future<Map<String, dynamic>> submitParcelOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    String institution = '',
    String note = '',
    String paymentPlan = 'Konfirmasi WA',
    String branchId = SupabaseConfig.defaultBranchId,
    String? idempotencyKey,
  }) async {
    final idem = idempotencyKey ?? _makeIdemKey('PO');
    final params = <String, dynamic>{
      'p_customer_name': customerName.trim(),
      'p_customer_phone': customerPhone.trim(),
      'p_items': items,
      'p_institution': institution.trim(),
      'p_note': note.trim(),
      'p_payment_plan': paymentPlan.trim(),
      'p_branch_id': branchId.trim(),
      'p_tenant_id': SupabaseConfig.tenantId,
    };
    try {
      final res = await _client.rpc(
        'nf_submit_parcel_order',
        params: {...params, 'p_idempotency_key': idem},
      );
      return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    } catch (e) {
      if ('$e'.contains('p_idempotency_key')) {
        final res = await _client.rpc('nf_submit_parcel_order', params: params);
        return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      }
      rethrow;
    }
  }

  Future<void> saveMemberAddresses({
    required String phone,
    required List<Map<String, dynamic>> addresses,
    String sessionToken = '',
  }) async {
    final cleanTok = sessionToken.trim();
    final authTok = cleanTok.isEmpty
        ? ''
        : (cleanTok.startsWith('SES:') ? cleanTok : 'SES:$cleanTok');
    await _client.rpc(
      'nf_member_save_addresses',
      params: {
        'p_phone': _normIdPhone(phone),
        'p_addresses': addresses,
        'p_current_pin': authTok,
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
  }

  Future<void> approveCustomerOrder({
    required String orderId,
    required String token,
  }) async {
    await _client.rpc(
      'nf_customer_approve_order',
      params: {
        'p_order_id': orderId.trim(),
        'p_token': token.trim().toUpperCase(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
  }

  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180.0;
    final dLon = (lon2 - lon1) * pi / 180.0;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180.0) *
            cos(lat2 * pi / 180.0) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return r * c;
  }

  /// Reverse geocoding **Hemat Kuota ($0)**:
  /// 1. Prioritas Nominatim OpenStreetMap Indonesia (100% gratis tanpa kuota Google).
  /// 2. Fallback Google Geocoding REST hanya jika Nominatim kosong & `googleApiKey` diizinkan.
  Future<String?> reverseGeocodeIndonesia(
    double lat,
    double lng, {
    String googleApiKey = '',
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (!kIsWeb) 'User-Agent': 'NutriFreshCustomerApp/2.6',
    };
    try {
      // 1. Gratis terlebih dahulu via Nominatim Indonesia ($0)
      try {
        final url =
            'https://nominatim.openstreetmap.org/reverse?format=json&zoom=18&addressdetails=1&accept-language=id&lat=$lat&lon=$lng';
        final res = await http
            .get(Uri.parse(url), headers: headers)
            .timeout(const Duration(seconds: 5));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map) {
            final addr =
                decoded['address'] is Map ? decoded['address'] as Map : const {};
            final road =
                '${addr['road'] ?? addr['pedestrian'] ?? addr['residential'] ?? ''}'
                    .trim();
            final house = '${addr['house_number'] ?? ''}'.trim();
            final street = [road, if (house.isNotEmpty) 'No. $house']
                .where((s) => s.isNotEmpty)
                .join(' ');
            final kel =
                '${addr['village'] ?? addr['suburb'] ?? addr['neighbourhood'] ?? addr['quarter'] ?? ''}'
                    .trim();
            final kec =
                '${addr['city_district'] ?? addr['district'] ?? addr['municipality'] ?? addr['county'] ?? ''}'
                    .trim();
            final city =
                '${addr['city'] ?? addr['town'] ?? addr['regency'] ?? ''}'
                    .trim();
            final parts = <String>{
              if (street.isNotEmpty) street,
              if (kel.isNotEmpty) kel,
              if (kec.isNotEmpty) kec,
              if (city.isNotEmpty) city,
            }.toList();
            if (parts.isNotEmpty) return parts.join(', ');
            final disp = '${decoded['display_name'] ?? ''}'
                .replaceAll(RegExp(r',\s*Indonesia$', caseSensitive: false), '')
                .trim();
            if (disp.isNotEmpty) return disp;
          }
        }
      } catch (_) {}

      // 2. Fallback Google Geocoding REST hanya bila Nominatim gagal/kosong
      final gKey = googleApiKey.trim();
      if (gKey.isNotEmpty) {
        final gUrl =
            'https://maps.googleapis.com/maps/api/geocode/json?latlng=$lat,$lng&language=id&key=${Uri.encodeQueryComponent(gKey)}';
        final gRes = await http
            .get(Uri.parse(gUrl), headers: headers)
            .timeout(const Duration(seconds: 6));
        if (gRes.statusCode >= 200 && gRes.statusCode < 300) {
          final gDecoded = jsonDecode(gRes.body);
          if (gDecoded is Map && gDecoded['results'] is List) {
            final results = gDecoded['results'] as List;
            if (results.isNotEmpty && results.first is Map) {
              final fmt = '${(results.first as Map)['formatted_address'] ?? ''}'
                  .replaceAll(RegExp(r',\s*Indonesia$', caseSensitive: false), '')
                  .trim();
              if (fmt.isNotEmpty) return fmt;
            }
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Pencarian alamat Indonesia **Hemat Kuota ($0)** sekitar gerai aktif:
  /// 1. Prioritas Photon + Nominatim Indonesia (100% gratis, urut jarak terdekat).
  /// 2. Fallback Google Places Text Search REST hanya jika hasil gratis kosong & `googleApiKey` diizinkan.
  Future<List<PlaceSuggestion>> searchIndonesiaPlaces(
    String query, {
    double biasLat = -7.705366,
    double biasLng = 109.014959,
    String googleApiKey = '',
  }) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final minLon = (biasLng - 0.55).toStringAsFixed(4);
    final minLat = (biasLat - 0.45).toStringAsFixed(4);
    final maxLon = (biasLng + 0.55).toStringAsFixed(4);
    final maxLat = (biasLat + 0.45).toStringAsFixed(4);
    final encoded = Uri.encodeQueryComponent(q);

    final out = <PlaceSuggestion>[];
    final seen = <String>{};
    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      if (!kIsWeb) 'User-Agent': 'NutriFreshCustomerApp/2.6',
    };

    Future<dynamic> getJson(String url) async {
      final res = await http
          .get(Uri.parse(url), headers: reqHeaders)
          .timeout(const Duration(seconds: 7));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return jsonDecode(res.body);
    }

    try {
      // 1. Photon Komoot (Gratis $0, cepat & terikat sekitar gerai aktif)
      final photonUrl =
          'https://photon.komoot.io/api/?q=$encoded&limit=6&lat=$biasLat&lon=$biasLng&bbox=$minLon,$minLat,$maxLon,$maxLat';
      final pJson = await getJson(photonUrl);
      if (pJson is Map && pJson['features'] is List) {
        for (final raw in pJson['features'] as List) {
          if (raw is! Map) continue;
          final props =
              raw['properties'] is Map ? raw['properties'] as Map : const {};
          if (props['countrycode'] != null &&
              '${props['countrycode']}'.toUpperCase() != 'ID') {
            continue;
          }
          final geom =
              raw['geometry'] is Map ? raw['geometry'] as Map : const {};
          final coords =
              geom['coordinates'] is List ? geom['coordinates'] as List : const [];
          if (coords.length < 2) continue;
          final lng = (coords[0] is num) ? (coords[0] as num).toDouble() : null;
          final lat = (coords[1] is num) ? (coords[1] as num).toDouble() : null;
          if (lat == null || lng == null) continue;
          final parts = <String>[
            for (final k in [
              'name',
              'street',
              'district',
              'suburb',
              'city',
              'county',
              'state',
            ])
              if (props[k] != null && '${props[k]}'.trim().isNotEmpty)
                '${props[k]}'.trim(),
          ];
          final uniq = parts.toSet().join(', ');
          if (uniq.isEmpty || seen.contains(uniq.toLowerCase())) continue;
          seen.add(uniq.toLowerCase());
          out.add(PlaceSuggestion(
            name: uniq,
            shortName: '${props['name'] ?? ''}'.trim(),
            lat: lat,
            lng: lng,
            distKm: _haversineKm(biasLat, biasLng, lat, lng),
            isPoi: props['osm_key'] != null &&
                props['osm_key'] != 'highway' &&
                props['osm_key'] != 'place',
          ));
        }
      }

      // 2. Nominatim Indonesia (Gratis $0)
      if (out.length < 4) {
        final nomUrl =
            'https://nominatim.openstreetmap.org/search?format=json&limit=5&countrycodes=id&viewbox=$minLon,$maxLat,$maxLon,$minLat&bounded=1&accept-language=id&q=$encoded';
        final nJson = await getJson(nomUrl);
        if (nJson is List) {
          for (final raw in nJson) {
            if (raw is! Map) continue;
            final disp = '${raw['display_name'] ?? ''}'
                .replaceAll(RegExp(r',\s*Indonesia$', caseSensitive: false), '')
                .trim();
            final lat = double.tryParse('${raw['lat'] ?? ''}');
            final lng = double.tryParse('${raw['lon'] ?? ''}');
            if (disp.isEmpty ||
                lat == null ||
                lng == null ||
                seen.contains(disp.toLowerCase())) {
              continue;
            }
            seen.add(disp.toLowerCase());
            out.add(PlaceSuggestion(
              name: disp,
              shortName: '${raw['name'] ?? disp.split(',').first}'.trim(),
              lat: lat,
              lng: lng,
              distKm: _haversineKm(biasLat, biasLng, lat, lng),
              isPoi: raw['class'] != null &&
                  raw['class'] != 'highway' &&
                  raw['class'] != 'place',
            ));
          }
        }
      }

      // 3. Fallback Google Places Text Search REST hanya jika hasil gratis benar-benar kosong & key diizinkan
      final gKey = googleApiKey.trim();
      if (out.isEmpty && gKey.isNotEmpty) {
        try {
          final pRes = await http
              .post(
                Uri.parse('https://places.googleapis.com/v1/places:searchText'),
                headers: {
                  'Content-Type': 'application/json',
                  'X-Goog-Api-Key': gKey,
                  'X-Goog-FieldMask':
                      'places.displayName,places.formattedAddress,places.location',
                },
                body: jsonEncode({
                  'textQuery': q,
                  'regionCode': 'ID',
                  'languageCode': 'id',
                  'maxResultCount': 6,
                  'locationBias': {
                    'circle': {
                      'center': {'latitude': biasLat, 'longitude': biasLng},
                      'radius': 30000.0,
                    },
                  },
                }),
              )
              .timeout(const Duration(seconds: 7));
          if (pRes.statusCode >= 200 && pRes.statusCode < 300) {
            final pJson = jsonDecode(pRes.body);
            if (pJson is Map && pJson['places'] is List) {
              for (final raw in pJson['places'] as List) {
                if (raw is! Map) continue;
                final loc =
                    raw['location'] is Map ? raw['location'] as Map : const {};
                final lat = (loc['latitude'] is num)
                    ? (loc['latitude'] as num).toDouble()
                    : null;
                final lng = (loc['longitude'] is num)
                    ? (loc['longitude'] as num).toDouble()
                    : null;
                if (lat == null || lng == null) continue;
                final disp = raw['displayName'] is Map
                    ? '${(raw['displayName'] as Map)['text'] ?? ''}'.trim()
                    : '';
                final fAddr = '${raw['formattedAddress'] ?? ''}'
                    .replaceAll(
                        RegExp(r',\s*Indonesia$', caseSensitive: false), '')
                    .trim();
                final combined = [
                  if (disp.isNotEmpty) disp,
                  if (fAddr.isNotEmpty && !fAddr.startsWith(disp)) fAddr,
                ].join(' — ');
                if (combined.isEmpty || seen.contains(combined.toLowerCase())) {
                  continue;
                }
                seen.add(combined.toLowerCase());
                out.add(PlaceSuggestion(
                  name: combined,
                  shortName: disp,
                  lat: lat,
                  lng: lng,
                  isPoi: disp.isNotEmpty,
                  distKm: _haversineKm(biasLat, biasLng, lat, lng),
                ));
              }
            }
          }
        } catch (_) {}
      }
      if (out.isEmpty) {
        final fallbackUrl =
            'https://nominatim.openstreetmap.org/search?format=json&limit=5&countrycodes=id&accept-language=id&q=$encoded';
        final fJson = await getJson(fallbackUrl);
        if (fJson is List) {
          for (final raw in fJson) {
            if (raw is! Map) continue;
            final disp = '${raw['display_name'] ?? ''}'
                .replaceAll(RegExp(r',\s*Indonesia$', caseSensitive: false), '')
                .trim();
            final lat = double.tryParse('${raw['lat'] ?? ''}');
            final lng = double.tryParse('${raw['lon'] ?? ''}');
            if (disp.isEmpty || lat == null || lng == null || seen.contains(disp.toLowerCase())) {
              continue;
            }
            seen.add(disp.toLowerCase());
            out.add(PlaceSuggestion(
              name: disp,
              shortName: '${raw['name'] ?? disp.split(',').first}'.trim(),
              lat: lat,
              lng: lng,
              distKm: _haversineKm(biasLat, biasLng, lat, lng),
            ));
          }
        }
      }
    } catch (_) {
      // Abaikan error jaringan pencarian alamat agar UI tetap responsif.
    }

    final tokens = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length >= 3).toList();
    out.sort((a, b) {
      final aMatch = tokens.where((t) => a.name.toLowerCase().contains(t)).length;
      final bMatch = tokens.where((t) => b.name.toLowerCase().contains(t)).length;
      if (a.distKm <= 50 && b.distKm <= 50 && aMatch != bMatch) {
        return bMatch.compareTo(aMatch);
      }
      return a.distKm.compareTo(b.distKm);
    });
    return out;
  }

  Future<List<Map<String, dynamic>>> fetchPublicPointRewards() async {
    try {
      final rows = await _client
          .from('nf_point_rewards')
          .select()
          .eq('tenant_id', SupabaseConfig.tenantId)
          .eq('active', true);
      final list = <Map<String, dynamic>>[];
      for (final item in (rows as List)) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final dataRaw = map['data'];
        final merged = dataRaw is Map
            ? <String, dynamic>{...Map<String, dynamic>.from(dataRaw), ...map}
            : map;
        list.add(merged);
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> registerPushDevice({
    required String token,
    String customerPhone = '',
    String userEmail = '',
    String? platform,
    String branchId = SupabaseConfig.defaultBranchId,
  }) async {
    final cleanTok = token.trim();
    if (cleanTok.length < 16) return false;
    final cleanPhone = _normIdPhone(customerPhone);
    // Android Flutter mendaftar sebagai 'android' (data-only) agar `NfPushDataReceiver`
    // merender MessagingStyle + tombol Balas (Direct Reply) & Live Order Progress Bar!
    // iOS Flutter tetap 'ios_flutter' agar APNs menampilkan banner background.
    final resolvedPlatform = (platform != null && platform.trim().isNotEmpty)
        ? platform.trim().toLowerCase()
        : (defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios_flutter'
            : 'android');
    final params = <String, dynamic>{
      'p_token': cleanTok,
      'p_app_role': 'customer',
      'p_user_email': userEmail.trim().toLowerCase(),
      'p_customer_phone': cleanPhone,
      'p_platform': resolvedPlatform,
      'p_tenant_id': SupabaseConfig.tenantId,
      'p_branch_id': branchId.trim().isNotEmpty
          ? branchId.trim().toLowerCase()
          : SupabaseConfig.defaultBranchId,
    };
    try {
      await _client.rpc('nf_register_push_device', params: params);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> fetchMemberPortal({
    required String phone,
    String pin = '',
    String sessionToken = '',
  }) async {
    final cleanPhone = _normIdPhone(phone);
    final rawTok = sessionToken.trim().replaceFirst(RegExp(r'^SES:'), '');
    final pinOrSes = pin.trim().isNotEmpty
        ? pin.trim()
        : (rawTok.isNotEmpty ? 'SES:$rawTok' : '');
    try {
      // Server live NutriFresh memakai 3 parameter (p_pin menerima 'SES:<token>').
      final res = await _client.rpc(
        'nf_member_get_portal',
        params: {
          'p_phone': cleanPhone,
          'p_pin': pinOrSes,
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      return res is Map ? Map<String, dynamic>.from(res) : const {};
    } catch (e) {
      final msg = '$e'.toLowerCase();
      if (rawTok.isNotEmpty &&
          (msg.contains('pgrst202') ||
              msg.contains('signature') ||
              msg.contains('unauthorized'))) {
        final res = await _client.rpc(
          'nf_member_get_portal',
          params: {
            'p_phone': cleanPhone,
            'p_pin': pin.trim(),
            'p_tenant_id': SupabaseConfig.tenantId,
            'p_session_token': rawTok,
          },
        );
        return res is Map ? Map<String, dynamic>.from(res) : const {};
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> sendOrderChat({
    required String orderId,
    required String token,
    required String message,
    String senderName = '',
    String imageUrl = '',
  }) async {
    final res = await _client.rpc(
      'nf_customer_send_order_chat',
      params: {
        'p_order_id': orderId.trim(),
        'p_token': token.trim().toUpperCase(),
        'p_message': message.trim(),
        'p_sender_name': senderName.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
        'p_image_url': imageUrl.trim(),
      },
    );
    if (res is Map && res['orderChat'] is List) {
      return (res['orderChat'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    }
    return const [];
  }

  Future<Map<String, dynamic>> uploadOrderProof({
    required String orderId,
    required String token,
    required String proofUrl,
    String paymentMethod = '',
  }) async {
    final res = await _client.rpc(
      'nf_customer_upload_order_proof',
      params: {
        'p_order_id': orderId.trim(),
        'p_token': token.trim().toUpperCase(),
        'p_proof_url': proofUrl.trim(),
        'p_payment_method': paymentMethod.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : const {};
  }

  /// Unggah gambar (bukti bayar / foto chat) ke bucket Supabase `nutrifresh-media`.
  /// Bila storage gagal, fallback ke `data:image/jpeg;base64,...` bila ukurannya aman (<240 KB).
  Future<String> uploadMediaImage({
    required Uint8List bytes,
    required String folder, // 'proofs' | 'chat_media'
  }) async {
    final name =
        '$folder/cust_${DateTime.now().millisecondsSinceEpoch}_${Random.secure().nextInt(99999)}.jpg';
    try {
      await _client.storage.from('nutrifresh-media').uploadBinary(
            name,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: true,
            ),
          );
      return _client.storage.from('nutrifresh-media').getPublicUrl(name);
    } catch (_) {
      final b64 = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      if (b64.length <= 240000) return b64;
      throw Exception(
        'Gagal mengunggah foto ke server. Coba pilih foto berukuran lebih kecil.',
      );
    }
  }

  Future<Map<String, dynamic>> fetchPublicReceipt({
    required String refId,
    required String token,
  }) async {
    final res = await _client.rpc(
      'nf_get_public_receipt',
      params: {
        'p_ref_id': refId.trim(),
        'p_token': token.trim().toUpperCase(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : const {};
  }

  Future<List<Map<String, dynamic>>> fetchBranchInventory(String branchId) async {
    try {
      // FIX C1: skema asli `nf_branch_inventory` memakai `price_override, promo_price` (bukan `price`)!
      var query = _client
          .from('nf_branch_inventory')
          .select('branch_id, product_id, price_override, promo_price, stock, active')
          .eq('tenant_id', SupabaseConfig.tenantId);
      if (branchId.trim().isNotEmpty && branchId != 'ALL') {
        query = query.eq('branch_id', branchId.trim().toLowerCase());
      }
      final res = await query.limit(1000);
      return (res as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Ambil ulasan & rata-rata rating produk dari seluruh pelanggan via `nf_get_product_reviews`.
  Future<Map<String, dynamic>> fetchProductReviews(
    String productName, {
    int limit = 20,
  }) async {
    final clean = productName.trim();
    if (clean.isEmpty) return const {};
    try {
      final res = await _client.rpc(
        'nf_get_product_reviews',
        params: {
          'p_product_name': clean,
          'p_limit': limit,
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      return res is Map ? Map<String, dynamic>.from(res) : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Berlangganan Realtime Supabase untuk pembaruan stok/harga/setting otomatis (selaras Web).
  RealtimeChannel subscribeCatalogChanges(VoidCallback onChanged) {
    final ch = _client.channel('nf-cust-catalog-live');
    ch
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_inventory',
          callback: (_) => onChanged(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_branch_inventory',
          callback: (_) => onChanged(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_settings',
          callback: (_) => onChanged(),
        )
        .subscribe();
    return ch;
  }

  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {
    if (channel == null) return;
    try {
      await _client.removeChannel(channel);
    } catch (_) {}
  }

  /// Cek rilis APK terbaru di GitHub Releases (`latest-apks/update-customer.json` resmi).
  Future<Map<String, dynamic>?> fetchLatestReleaseManifest() async {
    if (kIsWeb) return null;
    try {
      final res = await http.get(
        Uri.parse(
          'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-apks/update-customer.json',
        ),
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'NutriFreshCustomerApp/2.6',
        },
      ).timeout(const Duration(seconds: 7));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }

      final res2 = await http.get(
        Uri.parse(
          'https://api.github.com/repos/nutrifresh-create/nutrifresh-apps/releases/latest',
        ),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'NutriFreshCustomerApp/2.6',
        },
      ).timeout(const Duration(seconds: 7));
      if (res2.statusCode < 200 || res2.statusCode >= 300) return null;
      final decoded2 = jsonDecode(res2.body);
      return decoded2 is Map ? Map<String, dynamic>.from(decoded2) : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> callSendPushEdge(
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await _client.functions.invoke('send-push', body: body);
      final data = res.data;
      return data is Map ? Map<String, dynamic>.from(data) : const {'ok': true};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> redeemMemberReward({
    required String phone,
    required String rewardId,
    String sessionToken = '',
    String? idempotencyKey,
  }) async {
    final idem = idempotencyKey ?? _makeIdemKey('RDM');
    final cleanTok = sessionToken.trim().replaceFirst(RegExp(r'^SES:'), '');
    final params = <String, dynamic>{
      'p_phone': _normIdPhone(phone),
      'p_reward_id': rewardId.trim(),
      'p_pin': cleanTok.isNotEmpty ? 'SES:$cleanTok' : '',
      'p_tenant_id': SupabaseConfig.tenantId,
    };
    try {
      final res = await _client.rpc(
        'nf_member_redeem_reward',
        params: {...params, 'p_idempotency_key': idem},
      );
      return res is Map ? Map<String, dynamic>.from(res) : const {};
    } catch (e) {
      if ('$e'.contains('p_idempotency_key')) {
        final res = await _client.rpc('nf_member_redeem_reward', params: params);
        return res is Map ? Map<String, dynamic>.from(res) : const {};
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateMemberProfile({
    required String phone,
    required String name,
    String address = '',
    String addressNote = '',
    String currentPin = '',
    String newPin = '',
    String sessionToken = '',
  }) async {
    final cleanTok = sessionToken.trim().replaceFirst(RegExp(r'^SES:'), '');
    // Izinkan member Google (!hasPin) membuat PIN pertama via SES:<token> saat currentPin kosong!
    final authTok = currentPin.trim().isNotEmpty
        ? currentPin.trim()
        : (cleanTok.isNotEmpty ? 'SES:$cleanTok' : '');
    final res = await _client.rpc(
      'nf_member_update_profile',
      params: {
        'p_phone': _normIdPhone(phone),
        'p_name': name.trim(),
        'p_address': address.trim(),
        'p_address_note': addressNote.trim(),
        'p_current_pin': authTok,
        'p_new_pin': newPin.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : const {};
  }

  Future<Map<String, dynamic>> validateManualVoucherCode({
    required String code,
    required int subtotal,
    String phone = '',
  }) async {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) {
      return {'ok': false, 'error': 'Masukkan kode voucher terlebih dahulu.'};
    }
    try {
      final res = await _client.rpc(
        'nf_validate_voucher_code',
        params: {
          'p_code': clean,
          'p_subtotal': subtotal,
          'p_phone': _normIdPhone(phone),
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (res is Map && res['ok'] == true) {
        return Map<String, dynamic>.from(res);
      }
      final err = res is Map ? '${res['error'] ?? ''}' : '';
      return {
        'ok': false,
        'error': err.isNotEmpty ? err : 'Kode voucher tidak valid atau sudah habis.',
      };
    } catch (_) {
      return {
        'ok': false,
        'error':
            'Kode "$clean" belum ditemukan. Untuk kode promo event, aktifkan menu voucher di Office/POS atau pakai voucher member.',
      };
    }
  }

  Future<bool> cancelCustomerOrder({
    required String orderId,
    required String token,
    required String reason,
  }) async {
    try {
      final res = await _client.rpc(
        'nf_customer_cancel_order',
        params: {
          'p_order_id': orderId.trim(),
          'p_receipt_token': token.trim().toUpperCase(),
          'p_reason': reason.trim(),
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (res is Map) return res['ok'] != false;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> submitOrderReviewRemote({
    required String orderCode,
    required int rating,
    required List<String> tags,
    required String comment,
    required List<String> productNames,
    required String reviewerName,
    String token = '',
  }) async {
    try {
      final res = await _client.rpc(
        'nf_submit_order_review',
        params: {
          'p_order_code': orderCode.trim(),
          'p_receipt_token': token.trim().toUpperCase(),
          'p_rating': rating.clamp(1, 5),
          'p_tags': tags,
          'p_comment': comment.trim(),
          'p_product_names': productNames,
          'p_reviewer_name': reviewerName.trim(),
          'p_tenant_id': SupabaseConfig.tenantId,
        },
      );
      if (res is Map) return Map<String, dynamic>.from(res);
      return const {'ok': true, 'bonus_points': 0};
    } catch (_) {
      return const {'ok': false, 'bonus_points': 0};
    }
  }

  String _makeIdemKey(String prefix) {
    final rnd = Random.secure();
    final bytes = List<int>.generate(6, (_) => rnd.nextInt(36));
    const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final suffix = bytes.map((b) => chars[b]).join();
    return '$prefix-${DateTime.now().millisecondsSinceEpoch}-$suffix';
  }
}
