import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/pos_config.dart';
import '../../core/utils/pos_image_watermark.dart';
import '../../core/services/nf_desktop_oauth.dart';
import '../../core/utils/terbilang.dart';
import '../../domain/models/pos_models.dart';

part 'pos_supabase_ops.dart';

/// Layanan API Supabase & Realtime untuk NutriFresh POS Flutter.
class PosSupabaseService {
  PosSupabaseService._();
  static final PosSupabaseService instance = PosSupabaseService._();

  SupabaseClient get _db => Supabase.instance.client;
  User? get currentUser => _db.auth.currentUser;

  /// Login Google Native (Android/iOS) dengan fallback OAuth browser.
  /// Mengembalikan `true` jika selesai secara native, `false` jika dibatalkan / lanjut via OAuth deep link.
  Future<bool> signInWithGoogle() async {
    if (kIsWeb) {
      final webRedirect = '${Uri.base.origin}/pos/';
      await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: webRedirect,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
    }
    if (nfIsDesktopNative) {
      return nfSignInWithGoogleDesktop(appTitle: 'NutriFresh POS');
    }
    try {
      final gsi = GoogleSignIn(
        serverClientId: PosConfig.googleWebClientId,
        scopes: const ['email', 'profile'],
      );
      final account = await gsi.signIn();
      if (account == null) {
        return false;
      }
      final gAuth = await account.authentication;
      final idToken = gAuth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw Exception('Token Google tidak diterima, coba ulang.');
      }
      await _db.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: gAuth.accessToken,
      );
      return true;
    } catch (e) {
      final msg = '$e'.toLowerCase();
      if (msg.contains('cancel') || msg.contains('dibatalkan')) return false;
      // Fallback ke OAuth Chrome Custom Tab jika Android OAuth Client ID uji coba belum didaftarkan di GCP
      await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: PosConfig.oauthRedirectUrl,
        authScreenLaunchMode: LaunchMode.inAppBrowserView,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
    }
  }

  Future<void> signOut() async {
    try {
      final uid = currentUser?.id;
      if (uid != null && uid.isNotEmpty) {
        await _db
            .from('nf_staff_roles')
            .update({'active': false})
            .eq('tenant_id', PosConfig.tenantId)
            .eq('id', uid);
      }
    } catch (_) {}
    if (!kIsWeb && !nfIsDesktopNative) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await _db.auth.signOut();
  }

  /// Verifikasi profil staf/owner lewat RPC `nf_get_my_staff_profile`.
  Future<Map<String, dynamic>> fetchMyStaffProfileRpc() async {
    final res = await _db.rpc(
      'nf_get_my_staff_profile',
      params: {'p_tenant_id': PosConfig.tenantId},
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'is_authenticated': false, 'is_owner': false, 'is_staff': false};
  }

  /// Verifikasi PIN Karyawan 4-6 digit (bcrypt + rate limit 5x/15m).
  Future<Map<String, dynamic>> verifyEmployeePinRpc({
    required String employeeId,
    required String pin,
  }) async {
    final res = await _db.rpc(
      'nf_verify_employee_pin',
      params: {
        'p_employee_id': employeeId,
        'p_pin': pin.trim(),
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': false, 'reason': 'Verifikasi PIN gagal.'};
  }

  /// Verifikasi PIN Owner untuk membuka/mengunci akses Strict Owner.
  Future<Map<String, dynamic>> verifyOwnerPinRpc(String pin) async {
    final res = await _db.rpc(
      'nf_verify_owner_pin',
      params: {
        'p_pin': pin.trim(),
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': false};
  }

  /// Sinkron `nf_staff_roles` untuk sesi aktif.
  Future<void> syncStaffRole({
    required String uid,
    required String email,
    required String employeeId,
    required String role,
    required bool isOwner,
  }) async {
    try {
      await _db.from('nf_staff_roles').upsert({
        'id': uid,
        'tenant_id': PosConfig.tenantId,
        'email': email.toLowerCase(),
        'employee_id': employeeId,
        'role': role,
        'is_owner': isOwner,
        'active': true,
        'data': {
          'email': email.toLowerCase(),
          'employeeId': employeeId,
          'role': role,
          'isOwner': isOwner,
          'active': true,
        },
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<PosStoreSettings> fetchStoreSettings() async {
    try {
      final res = await _db
          .from('nf_settings')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', 'store_settings')
          .maybeSingle();
      if (res != null) return PosStoreSettings.fromRow(res);
    } catch (_) {}
    return const PosStoreSettings();
  }

  /// Patch aman sebagian field `nf_settings(id = 'store_settings')` tanpa menimpa field lain (banner, QRIS, cabang, dll).
  Future<PosStoreSettings> patchStoreSettings(Map<String, dynamic> patch) async {
    final existing = await _db
        .from('nf_settings')
        .select('data')
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', 'store_settings')
        .maybeSingle();
    final curData = existing != null && existing['data'] is Map
        ? Map<String, dynamic>.from(existing['data'] as Map)
        : <String, dynamic>{};
    final nextData = <String, dynamic>{
      ...curData,
      ...patch,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    nextData.remove('ownerPinHash');
    await _db.from('nf_settings').upsert({
      'id': 'store_settings',
      'tenant_id': PosConfig.tenantId,
      'data': nextData,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    return PosStoreSettings.fromRow({'data': nextData});
  }

  String _shiftDocIdForBranch(String branchId) {
    final clean = branchId.trim().toLowerCase();
    if (clean.isEmpty || clean == 'cabang-1') return 'active_shift_state';
    return 'active_shift_state__$clean';
  }

  Future<PosShiftState> fetchActiveShiftState([String branchId = 'cabang-1']) async {
    final docId = _shiftDocIdForBranch(branchId);
    try {
      final res = await _db
          .from('nf_settings')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', docId)
          .maybeSingle();
      if (res != null) return PosShiftState.fromRow(res);
    } catch (_) {}
    return const PosShiftState();
  }

  Future<void> saveActiveShiftState(PosShiftState shift, [String branchId = 'cabang-1']) async {
    final docId = _shiftDocIdForBranch(branchId);
    await _db.from('nf_settings').upsert({
      'id': docId,
      'tenant_id': PosConfig.tenantId,
      'data': shift.toJson(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Ambil katalog produk + overlay stok/harga cabang aktif (menjaga saldo stok minus!).
  Future<List<PosProduct>> fetchBranchInventory(String branchId) async {
    final results = await Future.wait([
      _db
          .from('nf_inventory')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('name'),
      _db
          .from('nf_branch_inventory')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId),
    ]);

    final masterRows = (results[0] as List)
        .whereType<Map>()
        .map((e) => PosProduct.fromRow(Map<String, dynamic>.from(e)))
        .toList();

    final branchRows = (results[1] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    if (branchRows.isEmpty) return masterRows;

    final byProdId = <String, Map<String, dynamic>>{};
    for (final br in branchRows) {
      final pid = asStr(br['product_id']);
      if (pid.isNotEmpty) byProdId[pid] = br;
    }

    return masterRows.map((p) {
      final br = byProdId[p.id];
      if (br == null) {
        return branchId != 'cabang-1'
            ? p.copyWith(stock: 0, olahanStock: 0)
            : p;
      }
      final bStock = asDouble(br['stock'], p.stock);
      final bOlahan = asDouble(
        br['olahan_stock'] ??
            (br['data'] is Map ? (br['data'] as Map)['olahanStock'] : null),
        p.olahanStock,
      );
      final bMin = br['min_stock'] != null ? asDouble(br['min_stock'], p.minStock) : p.minStock;
      final bCost = asDouble(br['cost']) > 0 ? asDouble(br['cost']) : p.cost;
      final bPrice = asDouble(br['price_override']) > 0
          ? asDouble(br['price_override'])
          : p.price;
      final bActive = br['active'] != null ? asBool(br['active'], p.active) : p.active;
      return p.copyWith(
        stock: bStock,
        olahanStock: bOlahan,
        minStock: bMin,
        cost: bCost,
        price: bPrice,
        active: bActive,
      );
    }).toList();
  }

  Future<List<PosEmployee>> fetchEmployees() async {
    try {
      final res = await _db
          .from('nf_employees')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('name');
      return (res as List)
          .whereType<Map>()
          .map((e) => PosEmployee.fromRow(Map<String, dynamic>.from(e)))
          .where((e) => e.isActive)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosMember>> fetchMembers() async {
    try {
      final res = await _db
          .from('nf_members')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('total_spend', ascending: false)
          .limit(350);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosMember.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosReseller>> fetchResellers() async {
    try {
      final res = await _db
          .from('nf_resellers')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('name');
      return (res as List)
          .whereType<Map>()
          .map((e) => PosReseller.fromRow(Map<String, dynamic>.from(e)))
          .where((r) => r.status.toLowerCase() != 'non-aktif')
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosTransaction>> fetchRecentTransactions(String branchId, {int limit = 250}) async {
    try {
      final res = await _db
          .from('nf_transactions')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('tx_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosTransaction.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Ambil seluruh transaksi cabang dalam rentang waktu tertentu langsung dari server (Laporan akurat tanpa batas 200 baris!).
  Future<List<PosTransaction>> fetchTransactionsInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 2000,
  }) async {
    final res = await _db
        .from('nf_transactions')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('tx_date', startUtc.toUtc().toIso8601String())
        .lte('tx_date', endUtc.toUtc().toIso8601String())
        .order('tx_date', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosTransaction.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<PosExpense>> fetchRecentExpenses(String branchId, {int limit = 200}) async {
    try {
      final res = await _db
          .from('nf_expenses')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('expense_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosExpense.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Ambil seluruh pengeluaran cabang dalam rentang waktu tertentu langsung dari server.
  Future<List<PosExpense>> fetchExpensesInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 1500,
  }) async {
    final res = await _db
        .from('nf_expenses')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('expense_date', startUtc.toUtc().toIso8601String())
        .lte('expense_date', endUtc.toUtc().toIso8601String())
        .order('expense_date', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosExpense.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Ambil seluruh catatan buah rusak / produksi (waste_logs) dalam rentang waktu tertentu dari server.
  Future<List<PosWasteLog>> fetchWasteLogsInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 1500,
  }) async {
    final res = await _db
        .from('nf_waste_logs')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('waste_date', startUtc.toUtc().toIso8601String())
        .lte('waste_date', endUtc.toUtc().toIso8601String())
        .order('waste_date', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosWasteLog.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Ambil pemakaian bahan dalam rentang waktu tertentu dari server.
  Future<List<PosSupplyUsage>> fetchSupplyUsagesInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 1500,
  }) async {
    final res = await _db
        .from('nf_supply_usages')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('usage_date', startUtc.toUtc().toIso8601String())
        .lte('usage_date', endUtc.toUtc().toIso8601String())
        .order('usage_date', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosSupplyUsage.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Ambil seluruh faktur kulakan dalam rentang waktu tertentu dari server.
  Future<List<PosPurchase>> fetchPurchasesInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 1500,
  }) async {
    final res = await _db
        .from('nf_purchases')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('purchase_date', startUtc.toUtc().toIso8601String())
        .lte('purchase_date', endUtc.toUtc().toIso8601String())
        .order('purchase_date', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosPurchase.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Ambil seluruh log tutup shift dalam rentang waktu tertentu dari server.
  Future<List<PosShiftLog>> fetchShiftLogsInRange({
    required String branchId,
    required DateTime startUtc,
    required DateTime endUtc,
    int limit = 500,
  }) async {
    final res = await _db
        .from('nf_shift_logs')
        .select()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('branch_id', branchId)
        .gte('closed_at', startUtc.toUtc().toIso8601String())
        .lte('closed_at', endUtc.toUtc().toIso8601String())
        .order('closed_at', ascending: false)
        .limit(limit);
    return (res as List)
        .whereType<Map>()
        .map((e) => PosShiftLog.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Ambil daftar Pesanan Online (`nf_online_orders`) cabang aktif (terbaru dulu).
  Future<List<PosOnlineOrder>> fetchOnlineOrders(String branchId, {int limit = 120}) async {
    try {
      final res = await _db
          .from('nf_online_orders')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(limit);
      final target = branchId.trim().toLowerCase();
      return (res as List)
          .whereType<Map>()
          .map((e) => PosOnlineOrder.fromRow(Map<String, dynamic>.from(e)))
          .where((o) {
            final b = o.branchId.trim().toLowerCase();
            return b.isEmpty || b == target || b == 'all';
          })
          .toList();
    } catch (_) {
      return <PosOnlineOrder>[];
    }
  }

  /// Ambil daftar PO Parsel (`nf_parcel_orders`) cabang aktif.
  Future<List<PosParcelOrder>> fetchParcelOrders(String branchId, {int limit = 100}) async {
    try {
      final res = await _db
          .from('nf_parcel_orders')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(limit);
      final target = branchId.trim().toLowerCase();
      return (res as List)
          .whereType<Map>()
          .map((e) => PosParcelOrder.fromRow(Map<String, dynamic>.from(e)))
          .where((p) {
            final b = p.branchId.trim().toLowerCase();
            return b.isEmpty || b == target || b == 'all';
          })
          .toList();
    } catch (_) {
      return <PosParcelOrder>[];
    }
  }

  /// Simpan pembaruan Pesanan Online secara aman (menarik `order_chat` & foto terbaru server
  /// agar pesan/bukti yang baru masuk tidak pernah tertimpa!).
  Future<PosOnlineOrder> persistOnlineOrder(
    PosOnlineOrder order, {
    Map<String, dynamic> patch = const {},
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final mergedData = Map<String, dynamic>.from(order.rawData);
    mergedData.addAll(patch);

    // Tarik versi terbaru server tepat sebelum upsert agar chat & bukti bayar tetap utuh
    try {
      final fresh = await _db
          .from('nf_online_orders')
          .select('order_chat, payment_proof_url, delivery_proof_url, weigh_photo_url, receipt_token, data')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', order.id)
          .maybeSingle();
      if (fresh != null) {
        final srvData = fresh['data'] is Map
            ? Map<String, dynamic>.from(fresh['data'] as Map)
            : const <String, dynamic>{};
        final srvChat = fresh['order_chat'] ?? srvData['orderChat'];
        if (srvChat is List && !patch.containsKey('orderChat')) {
          mergedData['orderChat'] = srvChat;
        }
        for (final pair in const [
          ('paymentProofUrl', 'payment_proof_url'),
          ('deliveryProofUrl', 'delivery_proof_url'),
          ('weighPhotoUrl', 'weigh_photo_url'),
          ('receiptToken', 'receipt_token'),
        ]) {
          if (!patch.containsKey(pair.$1) && asStr(mergedData[pair.$1]).isEmpty) {
            final v = asStr(fresh[pair.$2], asStr(srvData[pair.$1]));
            if (v.isNotEmpty) mergedData[pair.$1] = v;
          }
        }
      }
    } catch (_) {}

    mergedData['id'] = order.id;
    mergedData['branchId'] = asStr(mergedData['branchId'], order.branchId);
    mergedData['orderCode'] = asStr(mergedData['orderCode'], order.orderCode);
    mergedData['receiptToken'] = asStr(mergedData['receiptToken'], order.receiptToken);
    mergedData['customerName'] = asStr(mergedData['customerName'], order.customerName);
    mergedData['customerPhone'] = asStr(mergedData['customerPhone'], order.customerPhone);
    mergedData['deliveryMode'] = asStr(mergedData['deliveryMode'], order.deliveryMode);
    mergedData['address'] = asStr(mergedData['address'], order.address);
    mergedData['paymentMethod'] = asStr(mergedData['paymentMethod'], order.paymentMethod);
    mergedData['orderStatus'] = asStr(mergedData['orderStatus'], order.orderStatus);
    mergedData['estimatedTotal'] = asInt(mergedData['estimatedTotal'], order.estimatedTotal);
    mergedData['finalTotal'] = asInt(mergedData['finalTotal'], order.finalTotal);
    mergedData['shippingFee'] = asInt(mergedData['shippingFee'], order.shippingFee);
    mergedData['updatedAt'] = nowIso;

    final row = <String, dynamic>{
      'id': order.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': mergedData['branchId'],
      'order_code': mergedData['orderCode'],
      'receipt_token': mergedData['receiptToken'],
      'customer_name': mergedData['customerName'],
      'customer_phone': mergedData['customerPhone'],
      'delivery_mode': mergedData['deliveryMode'],
      'address': mergedData['address'],
      'payment_method': mergedData['paymentMethod'],
      'estimated_total': mergedData['estimatedTotal'],
      'final_total': mergedData['finalTotal'],
      'shipping_fee': mergedData['shippingFee'],
      'order_status': mergedData['orderStatus'],
      'linked_tx_id': asStr(mergedData['linkedTxId']).isEmpty ? null : asStr(mergedData['linkedTxId']),
      'cashier_note': asStr(mergedData['cashierNote']),
      'courier_name': asStr(mergedData['courierName']),
      if (asStr(mergedData['weighPhotoUrl']).isNotEmpty)
        'weigh_photo_url': asStr(mergedData['weighPhotoUrl']),
      if (mergedData.containsKey('paymentProofUrl'))
        'payment_proof_url': asStr(mergedData['paymentProofUrl']),
      if (asStr(mergedData['deliveryProofUrl']).isNotEmpty)
        'delivery_proof_url': asStr(mergedData['deliveryProofUrl']),
      if (mergedData['orderChat'] is List) 'order_chat': mergedData['orderChat'],
      if (mergedData['items'] is List) 'items': mergedData['items'],
      'status_updated_at': nowIso,
      'data': mergedData,
      'updated_at': nowIso,
    };

    await _db.from('nf_online_orders').upsert(row);
    return PosOnlineOrder.fromRow(row);
  }

  /// Simpan atau buat PO Parsel (`nf_parcel_orders`) + sinkron otomatis ke cermin `nf_online_orders`.
  Future<PosParcelOrder> persistParcelOrder(
    PosParcelOrder po, {
    Map<String, dynamic> patch = const {},
    String? mirrorOnlineStatus,
    Map<String, dynamic> mirrorExtraPatch = const {},
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final merged = Map<String, dynamic>.from(po.rawData);
    merged.addAll(patch);
    merged['id'] = po.id;
    merged['branchId'] = asStr(merged['branchId'], po.branchId);
    merged['orderCode'] = asStr(merged['orderCode'], po.orderCode);
    merged['receiptToken'] = asStr(merged['receiptToken'], po.receiptToken.isNotEmpty ? po.receiptToken : generateReceiptToken());
    merged['customerName'] = asStr(merged['customerName'], po.customerName);
    merged['customerPhone'] = asStr(merged['customerPhone'], po.customerPhone);
    merged['institution'] = asStr(merged['institution'], po.institution);
    merged['source'] = asStr(merged['source'], po.source);
    merged['deliveryDate'] = asStr(merged['deliveryDate'], po.deliveryDate);
    merged['deliveryTime'] = asStr(merged['deliveryTime'], po.deliveryTime);
    merged['totalAmount'] = asInt(merged['totalAmount'], po.totalAmount);
    merged['dpAmount'] = asInt(merged['dpAmount'], po.dpAmount);
    merged['paymentStatus'] = asStr(merged['paymentStatus'], po.paymentStatus);
    merged['orderStatus'] = asStr(merged['orderStatus'], po.orderStatus);
    merged['items'] = merged['items'] ?? po.items.map((e) => e.toJson()).toList();
    merged['createdAt'] = asStr(merged['createdAt'], po.createdAt.toUtc().toIso8601String());
    merged['updatedAt'] = nowIso;

    final row = <String, dynamic>{
      'id': po.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': merged['branchId'],
      'order_code': merged['orderCode'],
      'customer_name': merged['customerName'],
      'customer_phone': merged['customerPhone'],
      'institution': merged['institution'],
      'member_id': asStr(merged['memberId']).isEmpty ? null : asStr(merged['memberId']),
      'source': merged['source'],
      'delivery_date': merged['deliveryDate'],
      'delivery_time': merged['deliveryTime'],
      'total_amount': merged['totalAmount'],
      'dp_amount': merged['dpAmount'],
      'payment_status': merged['paymentStatus'],
      'order_status': merged['orderStatus'],
      'linked_tx_id': asStr(merged['linkedTxId']).isEmpty ? null : asStr(merged['linkedTxId']),
      'items': merged['items'],
      'created_at': merged['createdAt'],
      'data': merged,
      'updated_at': nowIso,
    };

    await _db.from('nf_parcel_orders').upsert(row);
    final savedPo = PosParcelOrder.fromRow(row);

    // Sinkronkan juga ke `nf_online_orders` agar Pelanggan & Kurir Staff selalu melihat status terbaru!
    try {
      const stMap = {
        'Menunggu Konfirmasi': 'PO Menunggu Konfirmasi',
        'Dikonfirmasi': 'PO Dikonfirmasi',
        'Sedang Dirakit': 'PO Sedang Dirakit',
        'Selesai Dirakit': 'PO Selesai Dirakit',
      };
      final onlineSt = mirrorOnlineStatus ??
          stMap[savedPo.orderStatus] ??
          savedPo.orderStatus;
      final mirrorItems = savedPo.items
          .map((it) => {
                'id': 'PO-ITEM',
                'name': it.title,
                'unit': 'Paket',
                'qty': it.qty,
                'requestedQty': it.qty,
                'price': it.unitPrice,
                'subtotal': it.subtotal,
                'itemNote': it.cardMessage.isNotEmpty ? 'Ucapan: ${it.cardMessage}' : it.notes,
              })
          .toList();
      final baseOrd = PosOnlineOrder(
        id: savedPo.id,
        branchId: savedPo.branchId,
        orderCode: savedPo.orderCode,
        receiptToken: savedPo.receiptToken,
        customerName: savedPo.customerName,
        customerPhone: savedPo.customerPhone,
        deliveryMode: savedPo.hasDelivery ? 'Kirim ke Rumah' : 'Ambil di Toko',
        address: savedPo.firstAddress,
        paymentMethod: savedPo.paymentStatus == 'Lunas' ? 'Transfer' : 'Tunai / COD',
        paymentStatus: savedPo.paymentStatus,
        orderStatus: onlineSt,
        estimatedTotal: savedPo.totalAmount,
        finalTotal: savedPo.totalAmount,
        shippingFee: 0,
        isParcelOrder: true,
        createdAt: savedPo.createdAt,
        rawData: {
          'isParcelOrder': true,
          'deliveryDate': savedPo.deliveryDate,
          'deliveryTime': savedPo.deliveryTime,
          'dpAmount': savedPo.dpAmount,
          'paymentStatus': savedPo.paymentStatus,
          'assembledVerified': savedPo.assembledVerified,
          'items': mirrorItems,
          if (savedPo.parcelPhotoUrl.isNotEmpty) 'parcelPhotoUrl': savedPo.parcelPhotoUrl,
          if (savedPo.courierName.isNotEmpty) 'courierName': savedPo.courierName,
          if (savedPo.deliveryChannel.isNotEmpty) 'deliveryChannel': savedPo.deliveryChannel,
          if (savedPo.ojolProvider.isNotEmpty) 'ojolProvider': savedPo.ojolProvider,
          if (savedPo.trackingUrl.isNotEmpty) 'trackingUrl': savedPo.trackingUrl,
          if (savedPo.linkedTxId.isNotEmpty) 'linkedTxId': savedPo.linkedTxId,
        },
      );
      await persistOnlineOrder(
        baseOrd,
        patch: {
          'isParcelOrder': true,
          'orderStatus': onlineSt,
          'paymentStatus': savedPo.paymentStatus,
          'dpAmount': savedPo.dpAmount,
          'assembledVerified': savedPo.assembledVerified,
          'items': mirrorItems,
          ...mirrorExtraPatch,
        },
      );
    } catch (_) {}

    return savedPo;
  }

  /// Hapus permanen PO Parsel (`nf_parcel_orders`) beserta cerminnya di `nf_online_orders`.
  Future<void> deleteParcelOrder(String poId) async {
    await _db
        .from('nf_parcel_orders')
        .delete()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', poId);
    try {
      await _db
          .from('nf_online_orders')
          .delete()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', poId);
    } catch (_) {}
  }

  /// Unggah foto pesanan (timbang / parsel / chat) ke bucket `nutrifresh-media/nutrifresh/order_media/`.
  Future<String> uploadOrderMedia(Uint8List bytes, String filePrefix) async {
    final compressed = await PosImageCompressor.compressToJpeg(
      bytes,
      maxDimension: 960,
      initialQuality: 78,
      maxBytes: 220 * 1024,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final cleanPrefix = filePrefix.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final path = '${PosConfig.tenantId}/order_media/${cleanPrefix}_$ts.jpg';
    await _db.storage.from(PosConfig.storageBucket).uploadBinary(
          path,
          compressed,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
    return _db.storage.from(PosConfig.storageBucket).getPublicUrl(path);
  }

  /// Kirim pesan chat teks/foto dari Kasir ke Pelanggan via RPC `nf_staff_send_order_chat`.
  Future<void> sendOrderChatRpc({
    required String orderId,
    required String senderName,
    String message = '',
    String imageUrl = '',
  }) async {
    final params = <String, dynamic>{
      'p_order_id': orderId.trim(),
      'p_message': message.trim(),
      'p_sender_name': senderName.trim().isEmpty ? 'Kasir NutriFresh' : senderName.trim(),
      'p_sender_role': 'store',
      'p_tenant_id': PosConfig.tenantId,
      if (imageUrl.trim().isNotEmpty) 'p_image_url': imageUrl.trim(),
    };
    try {
      await _db.rpc('nf_staff_send_order_chat', params: params);
    } catch (e) {
      if (imageUrl.trim().isNotEmpty && '$e'.contains('p_image_url')) {
        params.remove('p_image_url');
        await _db.rpc('nf_staff_send_order_chat', params: params);
      } else {
        rethrow;
      }
    }
  }

  /// Kirim notifikasi push FCM real-time ke Pelanggan / Staff Kurir lewat Edge Function `send-push`.
  Future<void> dispatchOrderPush(Map<String, dynamic> payload) async {
    try {
      final token = _db.auth.currentSession?.accessToken ?? PosConfig.supabaseAnonKey;
      final uri = Uri.parse('${PosConfig.supabaseUrl}/functions/v1/send-push');
      await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'apikey': PosConfig.supabaseAnonKey,
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'tenant_id': PosConfig.tenantId,
          'action': 'dispatch_order_push',
          ...payload,
        }),
      );
    } catch (_) {}
  }

  /// Kirim notifikasi push real-time ke POS & Office Owner saat staf input bongkaran/kulakan baru.
  Future<void> dispatchPurchaseOwnerPush({
    required String purchaseId,
    required String branchId,
    required String title,
    required String body,
  }) async {
    try {
      final token = _db.auth.currentSession?.accessToken ?? PosConfig.supabaseAnonKey;
      final uri = Uri.parse('${PosConfig.supabaseUrl}/functions/v1/send-push');
      await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'apikey': PosConfig.supabaseAnonKey,
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'tenant_id': PosConfig.tenantId,
          'action': 'purchase_pending_owner_push',
          'purchase_id': purchaseId,
          'branch_id': branchId,
          'title': title,
          'body': body,
        }),
      );
    } catch (_) {}
  }

  /// Kirim Broadcast Push Notifikasi Promo massal ke APK Customer via Edge Function `send-push`.
  Future<Map<String, dynamic>> broadcastCustomerPush({
    required String title,
    required String body,
    String imageUrl = '',
    String targetAction = 'home',
    String targetMode = 'all', // 'all' | 'members' | 'phones'
    List<String> targetPhones = const [],
  }) async {
    final token = _db.auth.currentSession?.accessToken ?? PosConfig.supabaseAnonKey;
    final uri = Uri.parse('${PosConfig.supabaseUrl}/functions/v1/send-push');
    final resp = await http.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'apikey': PosConfig.supabaseAnonKey,
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'tenant_id': PosConfig.tenantId,
        'action': 'broadcast_customer_push',
        'title': title.trim(),
        'body': body.trim(),
        if (imageUrl.trim().isNotEmpty) 'image_url': imageUrl.trim(),
        'target_action': targetAction,
        'target_mode': targetMode,
        'target_phones': targetPhones,
      }),
    );
    final decoded = jsonDecode(resp.body);
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      if (resp.statusCode >= 400 || map['ok'] == false) {
        throw Exception(asStr(map['error'], 'Gagal mengirim Push Notifikasi (${resp.statusCode}).'));
      }
      return map;
    }
    if (resp.statusCode >= 400) {
      throw Exception('Gagal mengirim Push Notifikasi (${resp.statusCode}).');
    }
    return const {'ok': true};
  }

  /// Hitung jumlah pesanan online aktif cabang (untuk lencana tab Pesanan & chime order baru).
  Future<int> fetchActiveOnlineOrdersCount(String branchId) async {
    try {
      final res = await _db
          .from('nf_online_orders')
          .select('id, order_status')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .limit(120);
      var count = 0;
      for (final row in (res as List).whereType<Map>()) {
        final st = asStr(row['order_status']).toLowerCase();
        if (st.isNotEmpty &&
            !st.contains('selesai') &&
            !st.contains('batal') &&
            !st.contains('void')) {
          count++;
        }
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  /// Cari detail member + voucher aktif via RPC `nf_pos_get_member_details`.
  Future<PosMember?> lookupPosMemberDirect(String query) async {
    final res = await _db.rpc(
      'nf_pos_get_member_details',
      params: {
        'p_query': query.trim(),
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) {
      final m = Map<String, dynamic>.from(res);
      if (m['found'] == false) return null;
      final inner = m['member'] is Map
          ? Map<String, dynamic>.from(m['member'] as Map)
          : m;
      if (m['activeVouchers'] is List) {
        inner['activeVouchers'] = m['activeVouchers'];
      }
      if (asStr(inner['phone']).isEmpty && asStr(inner['name']).isEmpty) return null;
      return PosMember.fromRow(inner);
    }
    return null;
  }

  /// Validasi kode voucher promo manual atau voucher pribadi member via RPC.
  Future<Map<String, dynamic>> validateVoucherCode({
    required String code,
    required int subtotal,
    String phone = '',
  }) async {
    final res = await _db.rpc(
      'nf_validate_voucher_code',
      params: {
        'p_code': code.trim().toUpperCase(),
        'p_subtotal': subtotal,
        'p_phone': normalizePhoneId(phone),
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': false, 'error': 'Gagal memeriksa kode voucher.'};
  }

  /// Simpan kontak pelanggan reguler (tamu) ke CRM `nf_members` untuk riwayat & WA.
  Future<void> upsertRegularGuestContact({
    required String name,
    required String phone,
  }) async {
    final norm = normalizePhoneId(phone);
    if (norm.length < 10) return;
    try {
      final existing = await _db
          .from('nf_members')
          .select('id')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('phone', norm)
          .maybeSingle();
      if (existing != null) return;
      final id = 'MEM-G-$norm';
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await _db.from('nf_members').upsert({
        'id': id,
        'tenant_id': PosConfig.tenantId,
        'phone': norm,
        'name': name.trim().isEmpty ? 'Pelanggan $norm' : name.trim(),
        'points': 0,
        'visits': 1,
        'total_spend': 0,
        'tier': 'Reguler',
        'data': {
          'id': id,
          'phone': norm,
          'name': name.trim().isEmpty ? 'Pelanggan $norm' : name.trim(),
          'tier': 'Reguler',
          'isGuest': true,
          'isGuestCustomer': true,
          'joined': nowIso,
        },
        'updated_at': nowIso,
      });
    } catch (_) {}
  }

  /// Commit transaksi POS atomik (idempoten, izin stok minus `p_prevent_negative: false`!).
  Future<Map<String, dynamic>> commitPosTransaction({
    required Map<String, dynamic> txPayload,
    required List<Map<String, dynamic>> deductions,
    required String branchId,
    Map<String, dynamic>? memberPayload,
    String resellerId = '',
    List<String> linkedPoIds = const [],
    String? linkedOnlineId,
  }) async {
    final res = await _db.rpc(
      'nf_pos_commit_transaction',
      params: {
        'p_tx': txPayload,
        'p_deductions': deductions,
        'p_member': memberPayload,
        'p_linked_po_ids': linkedPoIds,
        'p_linked_online_id': linkedOnlineId ?? '',
        'p_reseller_id': resellerId,
        'p_prevent_negative': false,
        'p_tenant_id': PosConfig.tenantId,
        'p_branch_id': branchId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'ok': true, 'txId': txPayload['id']};
  }

  Future<void> bridgePiutangToOffice({
    required String txId,
    required String customerName,
    required String customerPhone,
    required int amount,
    required String dueDate,
    required String note,
    required String staffName,
    required String branchId,
  }) async {
    try {
      await _db.rpc(
        'nf_bridge_piutang_to_office',
        params: {
          'p_tx_id': txId,
          'p_customer_name': customerName,
          'p_customer_phone': normalizePhoneId(customerPhone),
          'p_amount': amount,
          'p_due_date': dueDate,
          'p_note': note,
          'p_staff_name': staffName,
          'p_tenant_id': PosConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  /// Catat Kas Keluar / Kas Masuk Manual (`nf_expenses`) + bridge Prive ke Office bila perlu.
  Future<PosExpense> saveExpenseRecord({
    required String branchId,
    required String cashier,
    required String description,
    required int amount,
    required String category,
    String linkedPurchaseId = '',
  }) async {
    final id = generatePosId('EXP');
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    final data = {
      'id': id,
      'date': nowIso,
      'cashier': cashier,
      'description': description.trim(),
      'desc': description.trim(),
      'amount': amount,
      'category': category,
      'status': 'active',
      'branchId': branchId,
      if (linkedPurchaseId.isNotEmpty) 'linkedPurchaseId': linkedPurchaseId,
    };
    await _db.from('nf_expenses').upsert({
      'id': id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': branchId,
      'expense_date': nowIso,
      'cashier': cashier,
      'description': description.trim(),
      'amount': amount,
      'data': data,
      'updated_at': nowIso,
    });
    if (category == 'prive') {
      try {
        await _db.rpc(
          'nf_bridge_prive_to_office',
          params: {
            'p_ref_id': id,
            'p_prive_kind': 'Prive / Tarik Untung Owner (Kasir)',
            'p_amount': amount,
            'p_note': description.trim(),
            'p_staff_name': cashier,
            'p_entry_date': todayStrWib(now),
            'p_tenant_id': PosConfig.tenantId,
            'p_branch_id': branchId,
          },
        );
      } catch (_) {}
    }
    return PosExpense(
      id: id,
      date: now,
      cashier: cashier,
      description: description.trim(),
      amount: amount,
      category: category,
      linkedPurchaseId: linkedPurchaseId,
      rawData: data,
    );
  }

  /// Simpan laporan Tutup Shift (`nf_shift_logs`) + bridge Setoran ke Office bila > 0.
  Future<void> saveShiftClosingLog({
    required PosShiftLog log,
    required String branchId,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _db.from('nf_shift_logs').upsert({
      'id': log.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': branchId,
      'opened_at': log.openedAt.toUtc().toIso8601String(),
      'closed_at': log.closedAt.toUtc().toIso8601String(),
      'cashier': log.cashier,
      'expected_cash': log.expectedCash,
      'actual_cash': log.actualCash,
      'discrepancy': log.discrepancy,
      'data': log.toDataJson(),
      'updated_at': nowIso,
    });
    if (log.depositToOffice > 0) {
      try {
        await _db.rpc(
          'nf_bridge_shift_deposit_to_office',
          params: {
            'p_shift_id': log.id,
            'p_deposit_amount': log.depositToOffice,
            'p_cashier_name': log.cashier,
            'p_note': log.note.trim().isEmpty ? 'Setoran Tutup Shift Kasir' : log.note.trim(),
            'p_entry_date': todayStrWib(log.closedAt),
            'p_tenant_id': PosConfig.tenantId,
            'p_branch_id': branchId,
          },
        );
      } catch (_) {}
    }
  }

  /// Unggah foto bukti pembayaran ke bucket `nutrifresh-media/nutrifresh/proofs/`.
  Future<String> uploadPaymentProof(Uint8List bytes, String txId) async {
    final compressed = await PosImageCompressor.compressToJpeg(
      bytes,
      maxDimension: 960,
      initialQuality: 78,
      maxBytes: 220 * 1024,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = '${PosConfig.tenantId}/proofs/${txId}_$ts.jpg';
    await _db.storage.from(PosConfig.storageBucket).uploadBinary(
          path,
          compressed,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
    return _db.storage.from(PosConfig.storageBucket).getPublicUrl(path);
  }

  /// Daftarkan token FCM perangkat POS dengan `app_role = 'pos'` dan `branch_id`.
  Future<void> registerPushToken({
    required String token,
    required String email,
    required String branchId,
  }) async {
    if (token.trim().isEmpty) return;
    final base = {
      'p_token': token.trim(),
      'p_app_role': 'pos',
      'p_user_email': email.toLowerCase(),
      'p_customer_phone': '',
      'p_platform': kIsWeb ? 'web' : 'android_flutter',
      'p_tenant_id': PosConfig.tenantId,
    };
    try {
      await _db.rpc('nf_register_push_device', params: {...base, 'p_branch_id': branchId});
    } catch (_) {
      try {
        await _db.rpc('nf_register_push_device', params: base);
      } catch (_) {}
    }
  }

  /// Pasang listener Realtime untuk pesanan online, PO parsel & pembaruan transaksi/shift.
  /// Ambil matriks Jabatan & Izin Aksi POS dari `nf_office_config` (`main_config.data.customRoles`).
  Future<List<PosCustomRole>> fetchCustomRoles() async {
    try {
      final row = await _db
          .from('nf_office_config')
          .select('data')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', 'main_config')
          .maybeSingle();
      if (row == null) return const [];
      final data = row['data'];
      if (data is! Map) return const [];
      final raw = data['customRoles'];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => PosCustomRole.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  RealtimeChannel subscribePosRealtime({
    required VoidCallback onOnlineOrderEvent,
    required VoidCallback onShiftOrTxEvent,
  }) {
    return _db
        .channel('nf_pos_live_${DateTime.now().millisecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_online_orders',
          callback: (_) => onOnlineOrderEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_parcel_orders',
          callback: (_) => onOnlineOrderEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_transactions',
          callback: (_) => onShiftOrTxEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'nf_settings',
          callback: (_) => onShiftOrTxEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_purchases',
          callback: (_) => onShiftOrTxEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'nf_office_config',
          callback: (_) => onShiftOrTxEvent(),
        )
        .subscribe();
  }
}
