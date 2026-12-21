import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/pos_config.dart';
import '../../core/utils/terbilang.dart';
import '../../domain/models/pos_models.dart';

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
      await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: PosConfig.oauthRedirectUrl,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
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
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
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

  Future<PosShiftState> fetchActiveShiftState() async {
    try {
      final res = await _db
          .from('nf_settings')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', 'active_shift_state')
          .maybeSingle();
      if (res != null) return PosShiftState.fromRow(res);
    } catch (_) {}
    return const PosShiftState();
  }

  Future<void> saveActiveShiftState(PosShiftState shift) async {
    await _db.from('nf_settings').upsert({
      'id': 'active_shift_state',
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
        return branchId != 'cabang-1' ? p.copyWith(stock: 0) : p;
      }
      final bStock = asDouble(br['stock'], p.stock);
      final bMin = br['min_stock'] != null ? asDouble(br['min_stock'], p.minStock) : p.minStock;
      final bCost = asDouble(br['cost']) > 0 ? asDouble(br['cost']) : p.cost;
      final bPrice = asDouble(br['price_override']) > 0
          ? asDouble(br['price_override'])
          : p.price;
      final bActive = br['active'] != null ? asBool(br['active'], p.active) : p.active;
      return p.copyWith(
        stock: bStock,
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

  Future<List<PosTransaction>> fetchRecentTransactions(String branchId, {int limit = 200}) async {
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

  Future<List<PosExpense>> fetchRecentExpenses(String branchId, {int limit = 150}) async {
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
  }) async {
    final id = generatePosId('EXP');
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    final data = {
      'id': id,
      'date': nowIso,
      'cashier': cashier,
      'description': description.trim(),
      'amount': amount,
      'category': category,
      'status': 'active',
      'branchId': branchId,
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
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = '${PosConfig.tenantId}/proofs/${txId}_$ts.jpg';
    await _db.storage.from(PosConfig.storageBucket).uploadBinary(
          path,
          bytes,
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

  /// Pasang listener Realtime untuk pesanan online & pembaruan transaksi/shift.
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
          table: 'nf_transactions',
          callback: (_) => onShiftOrTxEvent(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'nf_settings',
          callback: (_) => onShiftOrTxEvent(),
        )
        .subscribe();
  }
}
