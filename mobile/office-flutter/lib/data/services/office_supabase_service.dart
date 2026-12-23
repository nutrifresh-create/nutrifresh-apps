import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/office_config.dart';
import '../../core/utils/terbilang.dart';
import '../../domain/models/office_models.dart';

/// Layanan Supabase, RPC, Edge Function & Realtime untuk NutriFresh Office Flutter.
class OfficeSupabaseService {
  OfficeSupabaseService._();
  static final OfficeSupabaseService instance = OfficeSupabaseService._();

  SupabaseClient get _db => Supabase.instance.client;
  User? get currentUser => _db.auth.currentUser;

  /// Login Google OAuth (Android Native via ID Token + fallback browser; Web redirect ke `/office/`).
  Future<bool> signInWithGoogle() async {
    if (kIsWeb) {
      final webRedirect = '${Uri.base.origin}/office/';
      await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: webRedirect,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
    }
    try {
      final gsi = GoogleSignIn(
        serverClientId: OfficeConfig.googleWebClientId,
        scopes: const ['email', 'profile'],
      );
      final account = await gsi.signIn();
      if (account == null) return false;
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
      await _db.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: OfficeConfig.oauthRedirectUrl,
        authScreenLaunchMode: LaunchMode.inAppBrowserView,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
    }
  }

  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await _db.auth.signOut();
  }

  /// Verifikasi profil & peran server (`owner`, `bendahara`, `hr`).
  Future<Map<String, dynamic>> fetchMyStaffProfileRpc() async {
    final res = await _db.rpc(
      'nf_get_my_staff_profile',
      params: {'p_tenant_id': OfficeConfig.tenantId},
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'is_authenticated': false, 'is_owner': false, 'is_staff': false};
  }

  /// Agregasi saldo Kas Utama, Kas Cadangan & Piutang Karyawan langsung dari PostgreSQL.
  Future<OfficeCashSummary> fetchServerCashSummary(String branchFilter) async {
    try {
      final res = await _db.rpc(
        'nf_get_office_cash_summary',
        params: {
          'p_tenant_id': OfficeConfig.tenantId,
          'p_branch_id': branchFilter == 'ALL' ? null : branchFilter,
        },
      );
      if (res is Map) {
        final m = Map<String, dynamic>.from(res);
        return OfficeCashSummary(
          mainCash: asInt(m['main_cash']),
          reserveCash: asInt(m['reserve_cash']),
          employeeReceivable: asInt(m['employee_receivable']),
          totalActiveRows: asInt(m['total_active_rows']),
          fromServer: true,
        );
      }
    } catch (_) {}
    return const OfficeCashSummary();
  }

  Future<OfficeStoreSettings> fetchStoreSettings() async {
    try {
      final res = await _db
          .from('nf_settings')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .eq('id', 'store_settings')
          .maybeSingle();
      if (res != null) return OfficeStoreSettings.fromRow(Map<String, dynamic>.from(res));
    } catch (_) {}
    return const OfficeStoreSettings();
  }

  Future<OfficeConfigModel> fetchOfficeConfig() async {
    try {
      final res = await _db
          .from('nf_office_config')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .eq('id', 'main_config')
          .maybeSingle();
      if (res != null) return OfficeConfigModel.fromRow(Map<String, dynamic>.from(res));
    } catch (_) {}
    return const OfficeConfigModel();
  }

  Future<List<OfficeCashbookEntry>> fetchCashbook(String ym) async {
    final byId = <String, OfficeCashbookEntry>{};
    try {
      final latest = await _db
          .from('nf_office_cashbook')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('entry_date', ascending: false)
          .order('updated_at', ascending: false)
          .limit(500);
      for (final row in latest) {
        final e = OfficeCashbookEntry.fromRow(Map<String, dynamic>.from(row));
        if (e.id.isNotEmpty) byId[e.id] = e;
      }
    } catch (_) {}
    try {
      final monthRows = await _db
          .from('nf_office_cashbook')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('entry_date', '$ym-01')
          .lte('entry_date', '$ym-31')
          .order('entry_date', ascending: false)
          .limit(1500);
      for (final row in monthRows) {
        final e = OfficeCashbookEntry.fromRow(Map<String, dynamic>.from(row));
        if (e.id.isNotEmpty) byId[e.id] = e;
      }
    } catch (_) {}
    final list = byId.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<List<OfficeDebt>> fetchDebts() async {
    try {
      final rows = await _db
          .from('nf_office_debts')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(300);
      return rows.map((r) => OfficeDebt.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeAsset>> fetchAssets() async {
    try {
      final rows = await _db
          .from('nf_office_assets')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('purchase_date', ascending: false)
          .limit(200);
      return rows.map((r) => OfficeAsset.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeHrRequest>> fetchHrRequests() async {
    try {
      final rows = await _db
          .from('nf_office_hr_requests')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('req_date', ascending: false)
          .limit(300);
      return rows.map((r) => OfficeHrRequest.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficePayrollEntry>> fetchPayroll() async {
    try {
      final rows = await _db
          .from('nf_office_payroll')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('ym', ascending: false)
          .limit(500);
      return rows.map((r) => OfficePayrollEntry.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeLoan>> fetchLoans() async {
    try {
      final rows = await _db
          .from('nf_hr_loans')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(150);
      return rows.map((r) => OfficeLoan.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeEmployee>> fetchEmployees() async {
    try {
      final rows = await _db
          .from('nf_employees')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('name', ascending: true)
          .limit(300);
      return rows.map((r) => OfficeEmployee.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeAttendance>> fetchAttendance() async {
    try {
      final rows = await _db
          .from('nf_attendance')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('clock_in_time', ascending: false)
          .limit(500);
      return rows.map((r) => OfficeAttendance.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeSchedule>> fetchSchedules() async {
    try {
      final rows = await _db
          .from('nf_hr_schedules')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('sched_date', ascending: false)
          .limit(200);
      return rows.map((r) => OfficeSchedule.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeAnnouncement>> fetchAnnouncements() async {
    try {
      final rows = await _db
          .from('nf_hr_announcements')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(30);
      return rows.map((r) => OfficeAnnouncement.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeLeaveQuota>> fetchLeaveQuotas() async {
    try {
      final rows = await _db
          .from('nf_hr_leave_quotas')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(150);
      return rows.map((r) => OfficeLeaveQuota.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeDzikir>> fetchDzikir() async {
    try {
      final rows = await _db
          .from('nf_hr_dzikir')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('date_str', ascending: false)
          .limit(300);
      return rows.map((r) => OfficeDzikir.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Ambil transaksi POS untuk bulan `ym` (WIB) agar Laba Rugi & Durian akurat penuh!
  Future<List<OfficePosTx>> fetchPosTransactionsForMonth(String ym) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      final rows = await _db
          .from('nf_transactions')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('tx_date', startIso)
          .lte('tx_date', endIso)
          .order('tx_date', ascending: false)
          .limit(3000);
      return rows.map((r) => OfficePosTx.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficePosWaste>> fetchPosWasteForMonth(String ym) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      final rows = await _db
          .from('nf_waste_logs')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('waste_date', startIso)
          .lte('waste_date', endIso)
          .order('waste_date', ascending: false)
          .limit(1500);
      return rows.map((r) => OfficePosWaste.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficePosExpense>> fetchPosExpensesForMonth(String ym) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      final rows = await _db
          .from('nf_expenses')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('expense_date', startIso)
          .lte('expense_date', endIso)
          .order('expense_date', ascending: false)
          .limit(1500);
      return rows.map((r) => OfficePosExpense.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficePosProduct>> fetchPosInventory() async {
    try {
      final rows = await _db
          .from('nf_inventory')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(1000);
      return rows.map((r) => OfficePosProduct.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeBranchStock>> fetchBranchInventory() async {
    try {
      final rows = await _db
          .from('nf_branch_inventory')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(2000);
      return rows.map((r) => OfficeBranchStock.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OfficeStockTransfer>> fetchStockTransfers() async {
    try {
      final rows = await _db
          .from('nf_stock_transfers')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(60);
      return rows.map((r) => OfficeStockTransfer.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return const [];
    }
  }

  // =========================================================================
  // MUTATIONS (BUKU KAS, HUTANG/PIUTANG, ASET, ANTREAN ACC, AUDIT, BACKUP)
  // =========================================================================

  Future<void> upsertCashbookEntry(OfficeCashbookEntry entry) async {
    await _db.from('nf_office_cashbook').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': entry.branchId,
        'id': entry.id,
        'entry_date': entry.date,
        'kind': entry.kind,
        'category': entry.category,
        'note': entry.note,
        'amount': entry.amount,
        'data': entry.toDataJson(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> upsertDebt(OfficeDebt debt) async {
    final dataJson = {
      ...debt.rawData,
      'id': debt.id,
      'branchId': debt.branchId,
      'type': debt.debtType,
      'party': debt.party,
      'dueDate': debt.dueDate,
      'amount': debt.amount,
      'status': debt.status,
      'note': debt.note,
      if (debt.sourceType.isNotEmpty) 'sourceType': debt.sourceType,
      if (debt.sourceRef.isNotEmpty) 'sourceRef': debt.sourceRef,
      if (debt.voidReason.isNotEmpty) 'voidReason': debt.voidReason,
    };
    await _db.from('nf_office_debts').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': debt.branchId,
        'id': debt.id,
        'debt_type': debt.debtType,
        'party': debt.party,
        'due_date': debt.dueDate,
        'amount': debt.amount,
        'status': debt.status,
        'note': debt.note,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> settlePosTempoPurchaseRpc({
    required String purchaseId,
    required String actorName,
    required String branchId,
  }) async {
    await _db.rpc(
      'nf_bridge_settle_tempo_sync',
      params: {
        'p_purchase_id': purchaseId,
        'p_actor_name': actorName,
        'p_tenant_id': OfficeConfig.tenantId,
        'p_branch_id': branchId,
      },
    );
  }

  Future<void> upsertAsset(OfficeAsset asset) async {
    final dataJson = {
      ...asset.rawData,
      'id': asset.id,
      'branchId': asset.branchId,
      'name': asset.name,
      'purchaseDate': asset.purchaseDate,
      'lifeMonths': asset.lifeMonths,
      'cost': asset.cost,
      'salvage': asset.salvage,
      'status': asset.status,
      if (asset.voidReason.isNotEmpty) 'voidReason': asset.voidReason,
      if (asset.cashbookId.isNotEmpty) 'cashbookId': asset.cashbookId,
    };
    await _db.from('nf_office_assets').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': asset.branchId,
        'id': asset.id,
        'name': asset.name,
        'purchase_date': asset.purchaseDate,
        'life_months': asset.lifeMonths,
        'cost': asset.cost,
        'salvage': asset.salvage,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> upsertPayrollEntry(OfficePayrollEntry p) async {
    final dataJson = {
      ...p.rawData,
      'id': p.id,
      'branchId': p.branchId,
      'ym': p.ym,
      'empName': p.empName,
      'baseSalary': p.baseSalary,
      'allowance': p.allowance,
      'isPaid': p.isPaid,
      'paymentStatus': p.paymentStatus,
      'submittedBy': p.submittedBy,
      'paidBy': p.paidBy,
      'transferRef': p.transferRef,
      'netPay': p.netPay,
      'kasbonDeducted': p.kasbonDeducted,
      if (p.employeeId.isNotEmpty) 'employeeId': p.employeeId,
    };
    await _db.from('nf_office_payroll').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': p.branchId,
        'id': p.id,
        'ym': p.ym,
        'emp_name': p.empName,
        'base_salary': p.baseSalary,
        'allowance': p.allowance,
        'is_paid': p.isPaid,
        'payment_status': p.paymentStatus,
        'submitted_by': p.submittedBy,
        'paid_by': p.paidBy,
        'transfer_ref': p.transferRef,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> upsertHrRequest(OfficeHrRequest r) async {
    final dataJson = {
      ...r.rawData,
      'id': r.id,
      'branchId': r.branchId,
      'empName': r.empName,
      'type': r.reqType,
      'date': r.reqDate,
      'status': r.status,
      'hours': r.hours,
      'cashAmount': r.cashAmount,
      'note': r.note,
      'disbursementStatus': r.disbursementStatus,
      'disbursedBy': r.disbursedBy,
      'transferRef': r.transferRef,
    };
    await _db.from('nf_office_hr_requests').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': r.branchId,
        'id': r.id,
        'emp_name': r.empName,
        'req_type': r.reqType,
        'req_date': r.reqDate,
        'status': r.status,
        'hours': r.hours,
        'cash_amount': r.cashAmount,
        'note': r.note,
        'disbursement_status': r.disbursementStatus,
        'disbursed_by': r.disbursedBy,
        'transfer_ref': r.transferRef,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> upsertLoan(OfficeLoan l) async {
    final dataJson = {
      ...l.rawData,
      'id': l.id,
      'branchId': l.branchId,
      'employeeId': l.employeeId,
      'employeeName': l.employeeName,
      'loanDate': l.loanDate,
      'totalAmount': l.totalAmount,
      'paidAmount': l.paidAmount,
      'monthlyInstallment': l.monthlyInstallment,
      'status': l.status,
      'note': l.note,
      'disbursedBy': l.disbursedBy,
      'transferRef': l.transferRef,
    };
    await _db.from('nf_hr_loans').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': l.branchId,
        'id': l.id,
        'employee_id': l.employeeId,
        'employee_name': l.employeeName,
        'loan_date': l.loanDate,
        'total_amount': l.totalAmount,
        'paid_amount': l.paidAmount,
        'monthly_installment': l.monthlyInstallment,
        'status': l.status,
        'note': l.note,
        'disbursed_by': l.disbursedBy,
        'transfer_ref': l.transferRef,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> logAuditEvent({
    required String action,
    required String entityType,
    required String entityId,
    required String summary,
    String reason = '',
    required String actorName,
    required String actorRole,
    required String branchId,
    Map<String, dynamic> payload = const {},
  }) async {
    try {
      await _db.rpc(
        'nf_log_audit_event',
        params: {
          'p_action': action,
          'p_entity_type': entityType,
          'p_entity_id': entityId,
          'p_summary': summary,
          'p_reason': reason,
          'p_actor_name': actorName,
          'p_actor_role': actorRole,
          'p_payload': payload,
          'p_tenant_id': OfficeConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  Future<void> sendStaffPushNotice({
    required String title,
    required String body,
    String eventType = 'hr_update',
    String targetEmail = '',
    String refId = '',
  }) async {
    try {
      await _db.functions.invoke(
        'send-push',
        body: {
          'action': 'dispatch_order_push',
          'tenant_id': OfficeConfig.tenantId,
          'target_roles': ['staff'],
          if (targetEmail.isNotEmpty) 'target_email': targetEmail.toLowerCase(),
          'event_type': eventType,
          'title': title,
          'body': body,
          if (refId.isNotEmpty) 'ref_id': refId,
        },
      );
    } catch (_) {}
  }

  Future<String> exportFullBackupJson() async {
    final res = await _db.rpc('nf_export_full_backup');
    return const JsonEncoder.withIndent('  ').convert(res ?? const {});
  }

  Future<void> registerPushToken({
    required String token,
    required String email,
    required String branchId,
  }) async {
    try {
      await _db.rpc(
        'nf_register_push_device',
        params: {
          'p_token': token,
          'p_app_role': 'office',
          'p_user_email': email.toLowerCase(),
          'p_customer_phone': '',
          'p_platform': kIsWeb ? 'web' : 'android_flutter',
          'p_tenant_id': OfficeConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  RealtimeChannel subscribeOfficeChanges(VoidCallback onRemoteChange) {
    final ch = _db.channel('nf_office_live_${DateTime.now().millisecondsSinceEpoch}');
    for (final tbl in const [
      'nf_office_cashbook',
      'nf_office_debts',
      'nf_office_assets',
      'nf_office_hr_requests',
      'nf_office_payroll',
      'nf_hr_loans',
      'nf_transactions',
    ]) {
      ch.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: tbl,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'tenant_id',
          value: OfficeConfig.tenantId,
        ),
        callback: (_) => onRemoteChange(),
      );
    }
    ch.subscribe();
    return ch;
  }
}
