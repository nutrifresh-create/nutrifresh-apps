import 'dart:convert';
import 'dart:io';
import 'dart:math';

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
  });

  final String name;
  final String shortName;
  final double lat;
  final double lng;
  final bool isPoi;
}

/// Service data belanja live NutriFresh (katalog, pengaturan toko, checkout online, pesanan, voucher).
class CatalogService {
  CatalogService({SupabaseClient? client}) : _overrideClient = client;

  final SupabaseClient? _overrideClient;
  SupabaseClient get _client => _overrideClient ?? Supabase.instance.client;

  Future<List<Map<String, dynamic>>> fetchProducts({int limit = 150}) async {
    // Sengaja tidak membaca kolom internal `cost`.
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

  Future<Map<String, dynamic>> fetchCustomerOrdersPayload({
    required List<Map<String, String>> refs,
    String phone = '',
  }) async {
    final cleanRefs = refs
        .where((r) => (r['id'] ?? '').isNotEmpty && (r['token'] ?? '').isNotEmpty)
        .take(30)
        .toList();
    final res = await _client.rpc(
      'nf_customer_get_orders',
      params: {
        'p_refs': cleanRefs,
        'p_phone': phone.replaceAll(RegExp(r'\D'), ''),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : const {};
  }

  Future<void> saveMemberAddresses({
    required String phone,
    required List<Map<String, dynamic>> addresses,
  }) async {
    await _client.rpc(
      'nf_member_save_addresses',
      params: {
        'p_phone': phone.replaceAll(RegExp(r'\D'), ''),
        'p_addresses': addresses,
        'p_current_pin': '',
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
        'p_receipt_token': token.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
  }

  /// Pencarian alamat Indonesia sekitar toko Cilacap (Photon + Nominatim, gratis tanpa API key).
  Future<List<PlaceSuggestion>> searchIndonesiaPlaces(
    String query, {
    double biasLat = -7.705366,
    double biasLng = 109.014959,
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);

    Future<dynamic> getJson(String url) async {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'NutriFreshCustomerApp/1.2');
      req.headers.set('Accept', 'application/json');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body = await res.transform(utf8.decoder).join();
      return jsonDecode(body);
    }

    try {
      final photonUrl =
          'https://photon.komoot.io/api/?q=$encoded&limit=6&lat=$biasLat&lon=$biasLng&bbox=$minLon,$minLat,$maxLon,$maxLat';
      final pJson = await getJson(photonUrl);
      if (pJson is Map && pJson['features'] is List) {
        for (final raw in pJson['features'] as List) {
          if (raw is! Map) continue;
          final props = raw['properties'] is Map ? raw['properties'] as Map : const {};
          if (props['countrycode'] != null &&
              '${props['countrycode']}'.toUpperCase() != 'ID') {
            continue;
          }
          final geom = raw['geometry'] is Map ? raw['geometry'] as Map : const {};
          final coords = geom['coordinates'] is List ? geom['coordinates'] as List : const [];
          if (coords.length < 2) continue;
          final lng = (coords[0] is num) ? (coords[0] as num).toDouble() : null;
          final lat = (coords[1] is num) ? (coords[1] as num).toDouble() : null;
          if (lat == null || lng == null) continue;
          final parts = <String>[
            for (final k in ['name', 'street', 'district', 'suburb', 'city', 'county', 'state'])
              if (props[k] != null && '${props[k]}'.trim().isNotEmpty) '${props[k]}'.trim(),
          ];
          final uniq = parts.toSet().join(', ');
          if (uniq.isEmpty || seen.contains(uniq.toLowerCase())) continue;
          seen.add(uniq.toLowerCase());
          out.add(PlaceSuggestion(
            name: uniq,
            shortName: '${props['name'] ?? ''}'.trim(),
            lat: lat,
            lng: lng,
            isPoi: props['osm_key'] != null &&
                props['osm_key'] != 'highway' &&
                props['osm_key'] != 'place',
          ));
        }
      }

      if (out.length < 3) {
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
            if (disp.isEmpty || lat == null || lng == null || seen.contains(disp.toLowerCase())) {
              continue;
            }
            seen.add(disp.toLowerCase());
            out.add(PlaceSuggestion(
              name: disp,
              shortName: '${raw['name'] ?? disp.split(',').first}'.trim(),
              lat: lat,
              lng: lng,
              isPoi: raw['class'] != null &&
                  raw['class'] != 'highway' &&
                  raw['class'] != 'place',
            ));
          }
        }
      }
    } catch (_) {
      // Abaikan error jaringan pencarian alamat agar UI tetap responsif.
    } finally {
      client.close(force: true);
    }
    return out;
  }

  Future<Map<String, dynamic>> fetchMemberPortal({
    required String phone,
    String pin = '',
  }) async {
    final res = await _client.rpc(
      'nf_member_get_portal',
      params: {
        'p_phone': phone.trim(),
        'p_pin': pin.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    return res is Map ? Map<String, dynamic>.from(res) : const {};
  }

  String _makeIdemKey(String prefix) {
    final rnd = Random.secure();
    final bytes = List<int>.generate(6, (_) => rnd.nextInt(36));
    const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final suffix = bytes.map((b) => chars[b]).join();
    return '$prefix-${DateTime.now().millisecondsSinceEpoch}-$suffix';
  }
}
