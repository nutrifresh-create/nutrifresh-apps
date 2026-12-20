import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';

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

  Future<List<Map<String, dynamic>>> fetchCustomerOrders({
    required List<String> refs,
    String phone = '',
  }) async {
    final res = await _client.rpc(
      'nf_customer_get_orders',
      params: {
        'p_refs': refs,
        'p_phone': phone.trim(),
        'p_tenant_id': SupabaseConfig.tenantId,
      },
    );
    if (res is Map && res['orders'] is List) {
      return (res['orders'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    }
    return const [];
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
