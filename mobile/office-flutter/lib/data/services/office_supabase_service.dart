import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/office_config.dart';
import '../../core/services/nf_desktop_oauth.dart';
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
    if (nfIsDesktopNative) {
      return nfSignInWithGoogleDesktop(appTitle: 'NutriFresh Office');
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
    if (!kIsWeb && !nfIsDesktopNative) {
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
  Future<OfficeCashSummary?> fetchServerCashSummary(String branchFilter) async {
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
          branchFilter: branchFilter,
        );
      }
      return OfficeCashSummary(branchFilter: branchFilter);
    } catch (_) {
      return null;
    }
  }

  Future<OfficeStoreSettings?> fetchStoreSettings() async {
    try {
      final res = await _db
          .from('nf_settings')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .eq('id', 'store_settings')
          .maybeSingle();
      if (res != null) return OfficeStoreSettings.fromRow(Map<String, dynamic>.from(res));
      return const OfficeStoreSettings();
    } catch (_) {
      return null;
    }
  }

  Future<OfficeConfigModel?> fetchOfficeConfig() async {
    try {
      final res = await _db
          .from('nf_office_config')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .eq('id', 'main_config')
          .maybeSingle();
      if (res != null) return OfficeConfigModel.fromRow(Map<String, dynamic>.from(res));
      return const OfficeConfigModel();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeCashbookEntry>?> fetchCashbook(String ym, {String branchFilter = 'ALL'}) async {
    final byId = <String, OfficeCashbookEntry>{};
    var anyOk = false;
    final endDate = monthEndDateStr(ym);
    try {
      var q1 = _db
          .from('nf_office_cashbook')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId);
      if (branchFilter != 'ALL') q1 = q1.eq('branch_id', branchFilter);
      final latest = await q1
          .order('entry_date', ascending: false)
          .order('updated_at', ascending: false)
          .limit(500);
      anyOk = true;
      for (final row in latest) {
        final e = OfficeCashbookEntry.fromRow(Map<String, dynamic>.from(row));
        if (e.id.isNotEmpty) byId[e.id] = e;
      }
    } catch (_) {}
    try {
      var q2 = _db
          .from('nf_office_cashbook')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId);
      if (branchFilter != 'ALL') q2 = q2.eq('branch_id', branchFilter);
      final monthRows = await q2
          .gte('entry_date', '$ym-01')
          .lte('entry_date', endDate)
          .order('entry_date', ascending: false)
          .limit(1500);
      anyOk = true;
      for (final row in monthRows) {
        final e = OfficeCashbookEntry.fromRow(Map<String, dynamic>.from(row));
        if (e.id.isNotEmpty) byId[e.id] = e;
      }
    } catch (_) {}
    if (!anyOk) return null;
    final list = byId.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<List<OfficeDebt>?> fetchDebts() async {
    try {
      final rows = await _db
          .from('nf_office_debts')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(400);
      return rows.map((r) => OfficeDebt.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeAsset>?> fetchAssets() async {
    try {
      final rows = await _db
          .from('nf_office_assets')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('purchase_date', ascending: false)
          .limit(300);
      return rows.map((r) => OfficeAsset.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeHrRequest>?> fetchHrRequests() async {
    try {
      final rows = await _db
          .from('nf_office_hr_requests')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('req_date', ascending: false)
          .limit(500);
      return rows.map((r) => OfficeHrRequest.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficePayrollEntry>?> fetchPayroll() async {
    try {
      final rows = await _db
          .from('nf_office_payroll')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('ym', ascending: false)
          .limit(600);
      return rows.map((r) => OfficePayrollEntry.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeLoan>?> fetchLoans() async {
    try {
      final rows = await _db
          .from('nf_hr_loans')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(200);
      return rows.map((r) => OfficeLoan.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeEmployee>?> fetchEmployees() async {
    try {
      final rows = await _db
          .from('nf_employees')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('name', ascending: true)
          .limit(300);
      return rows.map((r) => OfficeEmployee.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeAttendance>?> fetchAttendance(String ym) async {
    final byId = <String, OfficeAttendance>{};
    var anyOk = false;
    final endDate = monthEndDateStr(ym);
    try {
      final monthRows = await _db
          .from('nf_attendance')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('date_str', '$ym-01')
          .lte('date_str', endDate)
          .order('clock_in_time', ascending: false)
          .limit(1200);
      anyOk = true;
      for (final r in monthRows) {
        final a = OfficeAttendance.fromRow(Map<String, dynamic>.from(r));
        if (a.id.isNotEmpty) byId[a.id] = a;
      }
    } catch (_) {}
    try {
      final latestRows = await _db
          .from('nf_attendance')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('clock_in_time', ascending: false)
          .limit(300);
      anyOk = true;
      for (final r in latestRows) {
        final a = OfficeAttendance.fromRow(Map<String, dynamic>.from(r));
        if (a.id.isNotEmpty) byId[a.id] = a;
      }
    } catch (_) {}
    if (!anyOk) return null;
    final out = byId.values.toList()
      ..sort((a, b) => b.clockInTime.compareTo(a.clockInTime));
    return out;
  }

  Future<List<OfficeSchedule>?> fetchSchedules(String ym) async {
    final byId = <String, OfficeSchedule>{};
    var anyOk = false;
    final startPad = addDaysIso('$ym-01', -14);
    final endPad = addDaysIso(monthEndDateStr(ym), 14);
    try {
      final rangeRows = await _db
          .from('nf_hr_schedules')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('sched_date', startPad)
          .lte('sched_date', endPad)
          .order('sched_date', ascending: false)
          .limit(1200);
      anyOk = true;
      for (final r in rangeRows) {
        final s = OfficeSchedule.fromRow(Map<String, dynamic>.from(r));
        if (s.id.isNotEmpty) byId[s.id] = s;
      }
    } catch (_) {}
    try {
      final latestRows = await _db
          .from('nf_hr_schedules')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('sched_date', ascending: false)
          .limit(300);
      anyOk = true;
      for (final r in latestRows) {
        final s = OfficeSchedule.fromRow(Map<String, dynamic>.from(r));
        if (s.id.isNotEmpty) byId[s.id] = s;
      }
    } catch (_) {}
    if (!anyOk) return null;
    final out = byId.values.toList()
      ..sort((a, b) => b.schedDate.compareTo(a.schedDate));
    return out;
  }

  Future<List<OfficeAnnouncement>?> fetchAnnouncements() async {
    try {
      final rows = await _db
          .from('nf_hr_announcements')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(40);
      return rows.map((r) => OfficeAnnouncement.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeLeaveQuota>?> fetchLeaveQuotas() async {
    try {
      final rows = await _db
          .from('nf_hr_leave_quotas')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(200);
      return rows.map((r) => OfficeLeaveQuota.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeDzikir>?> fetchDzikir(String ym) async {
    final byId = <String, OfficeDzikir>{};
    var anyOk = false;
    final endDate = monthEndDateStr(ym);
    try {
      final monthRows = await _db
          .from('nf_hr_dzikir')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .gte('date_str', '$ym-01')
          .lte('date_str', endDate)
          .order('date_str', ascending: false)
          .limit(600);
      anyOk = true;
      for (final r in monthRows) {
        final dz = OfficeDzikir.fromRow(Map<String, dynamic>.from(r));
        if (dz.id.isNotEmpty) byId[dz.id] = dz;
      }
    } catch (_) {}
    try {
      final latestRows = await _db
          .from('nf_hr_dzikir')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('date_str', ascending: false)
          .limit(300);
      anyOk = true;
      for (final r in latestRows) {
        final dz = OfficeDzikir.fromRow(Map<String, dynamic>.from(r));
        if (dz.id.isNotEmpty) byId[dz.id] = dz;
      }
    } catch (_) {}
    if (!anyOk) return null;
    return byId.values.toList();
  }

  /// Ambil transaksi POS untuk bulan `ym` (WIB) agar Laba Rugi & Durian akurat penuh!
  Future<List<OfficePosTx>?> fetchPosTransactionsForMonth(
    String ym, {
    String branchFilter = 'ALL',
  }) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      var q = _db
          .from('nf_transactions')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId);
      if (branchFilter != 'ALL') q = q.eq('branch_id', branchFilter);
      final rows = await q
          .gte('tx_date', startIso)
          .lte('tx_date', endIso)
          .order('tx_date', ascending: false)
          .limit(3000);
      return rows.map((r) => OfficePosTx.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficePosWaste>?> fetchPosWasteForMonth(
    String ym, {
    String branchFilter = 'ALL',
  }) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      var q = _db
          .from('nf_waste_logs')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId);
      if (branchFilter != 'ALL') q = q.eq('branch_id', branchFilter);
      final rows = await q
          .gte('waste_date', startIso)
          .lte('waste_date', endIso)
          .order('waste_date', ascending: false)
          .limit(1500);
      return rows.map((r) => OfficePosWaste.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficePosExpense>?> fetchPosExpensesForMonth(
    String ym, {
    String branchFilter = 'ALL',
  }) async {
    final (startIso, endIso) = wibMonthUtcRange(ym);
    try {
      var q = _db
          .from('nf_expenses')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId);
      if (branchFilter != 'ALL') q = q.eq('branch_id', branchFilter);
      final rows = await q
          .gte('expense_date', startIso)
          .lte('expense_date', endIso)
          .order('expense_date', ascending: false)
          .limit(1500);
      return rows.map((r) => OfficePosExpense.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficePosProduct>?> fetchPosInventory() async {
    try {
      final rows = await _db
          .from('nf_inventory')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(1500);
      return rows.map((r) => OfficePosProduct.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeBranchStock>?> fetchBranchInventory() async {
    try {
      final rows = await _db
          .from('nf_branch_inventory')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .limit(5000);
      return rows.map((r) => OfficeBranchStock.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<OfficeStockTransfer>?> fetchStockTransfers() async {
    try {
      final rows = await _db
          .from('nf_stock_transfers')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('updated_at', ascending: false)
          .limit(80);
      return rows.map((r) => OfficeStockTransfer.fromRow(Map<String, dynamic>.from(r))).toList();
    } catch (_) {
      return null;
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
      'base': p.baseSalary,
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
      if (r.employeeId.isNotEmpty) 'employeeId': r.employeeId,
      'days': r.days,
      if (r.swapWithEmpId.isNotEmpty) 'swapWithEmpId': r.swapWithEmpId,
      if (r.swapWithEmpName.isNotEmpty) 'swapWithEmpName': r.swapWithEmpName,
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
      'date': l.loanDate,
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

  Future<void> upsertSchedule(
    OfficeSchedule s, {
    String branchLabel = '',
    String autoFromHrId = '',
  }) async {
    final dataJson = {
      'id': s.id,
      'branchId': s.branchId,
      'date': s.schedDate,
      'schedDate': s.schedDate,
      'employeeId': s.employeeId,
      'employeeName': s.employeeName,
      'branch': branchLabel.isNotEmpty ? branchLabel : s.branchId,
      'shiftName': s.shiftName,
      'note': s.note,
      if (autoFromHrId.isNotEmpty) 'autoFromHrId': autoFromHrId,
    };
    await _db.from('nf_hr_schedules').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': s.branchId,
        'id': s.id,
        'sched_date': s.schedDate,
        'employee_id': s.employeeId.isEmpty ? null : s.employeeId,
        'employee_name': s.employeeName,
        'shift_name': s.shiftName,
        'note': s.note,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> deleteSchedule(String id) async {
    await _db
        .from('nf_hr_schedules')
        .delete()
        .eq('tenant_id', OfficeConfig.tenantId)
        .eq('id', id);
  }

  /// Simpan perubahan jadwal shift secara batch lewat Edge Function `send-push` (`hr_save_schedule_batch`),
  /// dengan fallback aman ke upsert/delete langsung bila Edge Function tidak tersedia.
  Future<void> saveScheduleBatch(List<Map<String, dynamic>> changes) async {
    if (changes.isEmpty) return;
    try {
      final res = await _db.functions.invoke(
        'send-push',
        body: {
          'action': 'hr_save_schedule_batch',
          'tenant_id': OfficeConfig.tenantId,
          'changes': changes,
        },
      );
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
      if (res.status >= 200 && res.status < 300 && data['ok'] != false) {
        return;
      }
    } catch (_) {}
    // Fallback langsung ke tabel `nf_hr_schedules`
    for (final ch in changes) {
      final op = '${ch['op'] ?? 'upsert'}';
      final id = '${ch['id'] ?? ''}';
      if (id.isEmpty) continue;
      if (op == 'delete') {
        await deleteSchedule(id);
      } else {
        await upsertSchedule(
          OfficeSchedule(
            id: id,
            branchId: '${ch['branchId'] ?? OfficeConfig.defaultBranchId}',
            schedDate: '${ch['schedDate'] ?? ch['date'] ?? ''}',
            employeeId: '${ch['employeeId'] ?? ''}',
            employeeName: '${ch['employeeName'] ?? ''}',
            shiftName: '${ch['shiftName'] ?? 'Shift 1'}',
            note: '${ch['note'] ?? ''}',
          ),
          branchLabel: '${ch['branch'] ?? ''}',
        );
      }
    }
  }

  Future<void> upsertAnnouncement(OfficeAnnouncement a, {String? branchId}) async {
    final effBranch = (branchId != null && branchId.isNotEmpty)
        ? branchId
        : (a.branchId.isNotEmpty ? a.branchId : OfficeConfig.defaultBranchId);
    final dataJson = {
      'id': a.id,
      'branchId': effBranch,
      'title': a.title,
      'body': a.body,
      'priority': a.priority,
      'active': a.active,
      'createdBy': a.createdBy,
      'createdAt': a.createdAt,
    };
    await _db.from('nf_hr_announcements').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': effBranch,
        'id': a.id,
        'title': a.title,
        'body': a.body,
        'priority': a.priority,
        'active': a.active,
        'created_by': a.createdBy,
        'created_at': a.createdAt.isEmpty ? DateTime.now().toUtc().toIso8601String() : a.createdAt,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> deleteAnnouncement(String id) async {
    await _db
        .from('nf_hr_announcements')
        .delete()
        .eq('tenant_id', OfficeConfig.tenantId)
        .eq('id', id);
  }

  Future<void> upsertLeaveQuota(OfficeLeaveQuota q, {String branchId = OfficeConfig.defaultBranchId}) async {
    final dataJson = {
      'id': q.id,
      'year': q.year,
      'employeeId': q.employeeId,
      'employeeName': q.employeeName,
      'annualQuota': q.annualQuota,
      'usedDays': q.usedDays,
    };
    await _db.from('nf_hr_leave_quotas').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': branchId,
        'id': q.id,
        'year': q.year,
        'employee_id': q.employeeId.isEmpty ? null : q.employeeId,
        'employee_name': q.employeeName,
        'annual_quota': q.annualQuota,
        'used_days': q.usedDays,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> upsertEmployee(OfficeEmployee e) async {
    final dataJson = {
      ...e.rawData,
      'id': e.id,
      'branchId': e.branchId,
      'name': e.name,
      'email': e.email.toLowerCase(),
      'phone': e.phone,
      'role': e.role,
      'roles': e.roles,
      'employmentType': e.employmentType,
      'branch': e.branch,
      'joinDate': e.joinDate,
      'status': e.status,
      'address': e.address,
      'emergencyContact': e.emergencyContact,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await _db.from('nf_employees').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': e.branchId,
        'id': e.id,
        'name': e.name,
        'email': e.email.toLowerCase(),
        'phone': e.phone,
        'role': e.role,
        'branch': e.branch,
        'status': e.status,
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> deleteEmployee(String empId) async {
    await _db
        .from('nf_employees')
        .delete()
        .eq('tenant_id', OfficeConfig.tenantId)
        .eq('id', empId);
  }

  Future<void> setEmployeePinRpc({required String employeeId, required String pin}) async {
    await _db.rpc(
      'nf_set_employee_pin',
      params: {
        'p_employee_id': employeeId,
        'p_pin': pin.trim(),
        'p_tenant_id': OfficeConfig.tenantId,
      },
    );
  }

  Future<void> saveOfficeConfig(OfficeConfigModel cfg) async {
    final dataJson = {
      ...cfg.rawData,
      'overtimeRate': cfg.overtimeRate,
      'lateDeductionRate': cfg.lateDeductionRate,
      'officeMenuAccess': cfg.menuAccess,
      'customRoles': cfg.customRoles.map((r) => r.toMap()).toList(),
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await _db.from('nf_office_config').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'id': 'main_config',
        'data': dataJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<OfficeStoreSettings> patchStoreSettings(
    OfficeStoreSettings current,
    Map<String, dynamic> patch,
  ) async {
    final nextData = Map<String, dynamic>.from(current.rawData)
      ..addAll(patch)
      ..['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    nextData.remove('ownerPinHash');
    await _db.from('nf_settings').upsert(
      {
        'tenant_id': OfficeConfig.tenantId,
        'id': 'store_settings',
        'data': nextData,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'tenant_id,id',
    );
    return OfficeStoreSettings.fromRow({'id': 'store_settings', 'data': nextData});
  }

  Future<void> setOwnerSecurityRpc({required String ownerEmail, String? newPin}) async {
    await _db.rpc(
      'nf_set_owner_security',
      params: {
        'p_owner_email': ownerEmail.trim().toLowerCase(),
        'p_new_pin': (newPin == null || newPin.trim().isEmpty) ? null : newPin.trim(),
        'p_tenant_id': OfficeConfig.tenantId,
      },
    );
  }

  Future<OfficeStorageStats> fetchStorageMaintenanceStats() async {
    final res = await _db.rpc(
      'nf_get_storage_maintenance_stats',
      params: {'p_tenant_id': OfficeConfig.tenantId},
    );
    if (res is Map) return OfficeStorageStats.fromMap(Map<String, dynamic>.from(res));
    return const OfficeStorageStats();
  }

  Future<({int cleanedRows, int deletedFiles})> cleanupOldPaymentProofs(int months) async {
    final cleanMonths = months.clamp(1, 60);
    final res = await _db.rpc(
      'nf_cleanup_old_payment_proofs',
      params: {
        'p_older_than_months': cleanMonths,
        'p_tenant_id': OfficeConfig.tenantId,
      },
    );
    final data = res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{};
    var cleanedRows = asInt(data['cleaned_rows']);
    var deletedFiles = 0;

    final rawUrls = data['removed_urls'] is List ? data['removed_urls'] as List : const [];
    const bucket = 'nutrifresh-media';
    const marker = '/storage/v1/object/public/$bucket/';
    final paths = <String>[];
    for (final u in rawUrls) {
      final s = '$u';
      final idx = s.indexOf(marker);
      if (idx > -1) {
        final rel = Uri.decodeComponent(s.substring(idx + marker.length).split('?').first);
        if (rel.isNotEmpty) paths.add(rel);
      }
    }
    for (var i = 0; i < paths.length; i += 50) {
      final chunk = paths.sublist(i, (i + 50).clamp(0, paths.length));
      try {
        await _db.storage.from(bucket).remove(chunk);
        deletedFiles += chunk.length;
      } catch (_) {}
    }

    // Juga bersihkan media pesanan lama via Edge Function / RPC
    try {
      final cleanDays = (cleanMonths * 30).clamp(7, 365);
      final edgeRes = await _db.functions.invoke(
        'send-push',
        body: {'action': 'cleanup_expired_media', 'days': cleanDays},
      );
      if (edgeRes.status == 401 || edgeRes.status == 403) {
        throw Exception('Akses pembersihan media ditolak (khusus Owner).');
      }
      if (edgeRes.data is Map) {
        final ed = Map<String, dynamic>.from(edgeRes.data as Map);
        cleanedRows += asInt(ed['cleanedOrders']);
        deletedFiles += asInt(ed['deletedFiles']);
      }
    } catch (e) {
      if ('$e'.contains('ditolak')) rethrow;
      try {
        final rpcRes = await _db.rpc(
          'nf_cleanup_old_order_media',
          params: {'p_days': (cleanMonths * 30).clamp(7, 365), 'p_tenant_id': OfficeConfig.tenantId},
        );
        if (rpcRes is Map) {
          final rm = Map<String, dynamic>.from(rpcRes);
          cleanedRows += asInt(rm['cleaned_orders'], asInt(rm['cleanedOrders']));
        }
      } catch (_) {}
    }
    return (cleanedRows: cleanedRows, deletedFiles: deletedFiles);
  }

  /// Rekam error client ke tabel `nf_error_logs` via RPC `nf_log_client_error` (1:1 Web `installGlobalErrorTracker`).
  Future<void> logClientError({
    required String context,
    required String message,
    String stack = '',
  }) async {
    try {
      await _db.rpc(
        'nf_log_client_error',
        params: {
          'p_page': kIsWeb ? 'office-flutter-web' : 'office-flutter',
          'p_context': context.length > 120 ? context.substring(0, 120) : context,
          'p_message': message.length > 600 ? message.substring(0, 600) : message,
          'p_stack': stack.length > 1800 ? stack.substring(0, 1800) : stack,
          'p_tenant_id': OfficeConfig.tenantId,
        },
      );
    } catch (_) {}
  }

  Future<List<OfficeErrorLog>> fetchErrorLogs({int limit = 50}) async {
    final rows = await _db
        .from('nf_error_logs')
        .select('*')
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List)
        .whereType<Map>()
        .map((r) => OfficeErrorLog.fromRow(Map<String, dynamic>.from(r)))
        .toList();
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
    String dedupeKey = '',
  }) async {
    try {
      final effDedupe = dedupeKey.trim().isNotEmpty
          ? dedupeKey.trim()
          : '$eventType:${refId.isNotEmpty ? refId : targetEmail.toLowerCase()}:${DateTime.now().millisecondsSinceEpoch}';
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
          if (refId.isNotEmpty) 'order_id': refId,
          'dedupe_key': effDedupe,
        },
      );
    } catch (_) {}
  }

  Future<({String jsonStr, int tableCount, int totalRows})> exportFullBackupJsonDetailed() async {
    final res = await _db.rpc('nf_export_full_backup');
    final map = res is Map ? Map<String, dynamic>.from(res) : const <String, dynamic>{};
    var tableCount = 0;
    var totalRows = 0;
    final tablesObj = map['tables'] is Map ? Map<String, dynamic>.from(map['tables'] as Map) : map;
    for (final e in tablesObj.entries) {
      if (e.value is List) {
        tableCount++;
        totalRows += (e.value as List).length;
      }
    }
    final jsonStr = const JsonEncoder.withIndent('  ').convert(map);
    return (jsonStr: jsonStr, tableCount: tableCount, totalRows: totalRows);
  }

  Future<String> exportFullBackupJson() async {
    final res = await exportFullBackupJsonDetailed();
    return res.jsonStr;
  }

  Future<void> registerPushToken({
    required String token,
    required String email,
    required String branchId,
  }) async {
    try {
      final platform = kIsWeb
          ? 'web'
          : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios_flutter' : 'android_flutter');
      await _db.rpc(
        'nf_register_push_device',
        params: {
          'p_token': token,
          'p_app_role': 'office',
          'p_user_email': email.toLowerCase(),
          'p_customer_phone': '',
          'p_platform': platform,
          'p_tenant_id': OfficeConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  // === VERIFIKASI KULAKAN STAF (`nf_purchases`) & KOREKSI TARE/HPP/HARGA JUAL ===

  Future<List<OfficePurchase>?> fetchPurchases({int limit = 200}) async {
    try {
      final rows = await _db
          .from('nf_purchases')
          .select()
          .eq('tenant_id', OfficeConfig.tenantId)
          .order('purchase_date', ascending: false)
          .limit(limit);
      return rows
          .map((r) => OfficePurchase.fromRow(Map<String, dynamic>.from(r)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> savePurchaseRecord(OfficePurchase rec) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = <String, dynamic>{
      ...rec.rawData,
      'id': rec.id,
      'date': rec.dateIso.isNotEmpty ? rec.dateIso : nowIso,
      'branchId': rec.branchId,
      'staffName': rec.staffName,
      'supplierName': rec.supplierName,
      'invoiceNo': rec.invoiceNo,
      'productId': rec.productId,
      'productName': rec.productName,
      'qty': rec.qty.round(),
      'unit': rec.unit,
      'unitCost': rec.unitCost.round(),
      'totalCost': rec.totalCost,
      'items': rec.items.map((e) => e.toJson()).toList(),
      'cashFromDrawer': rec.cashFromDrawer,
      'transferByOwner': rec.transferByOwner,
      'tempoAmount': rec.tempoAmount,
      'paymentStatus': rec.paymentStatus,
      'pricingStatus': rec.pricingStatus,
      if (rec.verifiedBy.isNotEmpty) 'verifiedBy': rec.verifiedBy,
      'verifiedAt': nowIso,
      'dueDate': rec.dueDate,
      'paidDate': (!rec.isPendingOwner && rec.tempoAmount == 0) ? nowIso : null,
      'invoicePhotoUrl': rec.invoicePhotoUrl,
      'paymentProofUrl': rec.paymentProofUrl,
      'rejectPhotoUrl': rec.rejectPhotoUrl,
      'rejectNote': rec.rejectNote,
      'status': rec.status,
      'updatedAt': nowIso,
    };
    await _db.from('nf_purchases').upsert(
      {
        'id': rec.id,
        'tenant_id': OfficeConfig.tenantId,
        'branch_id': rec.branchId,
        'purchase_date': rec.dateIso.isNotEmpty ? rec.dateIso : nowIso,
        'supplier_name': rec.supplierName,
        'product_id': rec.productId,
        'total_cost': rec.totalCost,
        'payment_status': rec.paymentStatus,
        'due_date': rec.dueDate == '-' ? null : rec.dueDate,
        'data': data,
        'updated_at': nowIso,
      },
      onConflict: 'tenant_id,id',
    );
  }

  Future<void> batchAdjustStockAtomicRpc({
    required List<Map<String, dynamic>> items,
    required String reason,
    required String refId,
    required String actor,
    required String branchId,
  }) async {
    if (items.isEmpty) return;
    for (final it in items) {
      await _db.rpc(
        'nf_adjust_stock_atomic',
        params: {
          'p_product_id': '${it['product_id'] ?? ''}',
          'p_delta_qty': (it['delta_qty'] as num).round(),
          'p_new_unit_cost': null,
          'p_reason': '${it['reason'] ?? reason}',
          'p_ref_id': refId,
          'p_actor': actor,
          'p_prevent_negative': false,
          'p_tenant_id': OfficeConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    }
  }

  Future<void> updateProductCostAndPrice({
    required String productId,
    required String branchId,
    required int newCost,
    required int newPrice,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final existing = await _db
        .from('nf_inventory')
        .select('data, price, cost')
        .eq('tenant_id', OfficeConfig.tenantId)
        .eq('id', productId)
        .maybeSingle();
    if (existing == null) return;
    final oldData = existing['data'] is Map
        ? Map<String, dynamic>.from(existing['data'] as Map)
        : <String, dynamic>{};
    final effCost = newCost > 0 ? newCost : asInt(existing['cost']);
    final effPrice = newPrice > 0 ? newPrice : asInt(existing['price']);
    oldData['cost'] = effCost;
    oldData['price'] = effPrice;
    oldData['updatedAt'] = nowIso;

    await _db
        .from('nf_inventory')
        .update({
          'cost': effCost,
          'price': effPrice,
          'data': oldData,
          'updated_at': nowIso,
        })
        .eq('tenant_id', OfficeConfig.tenantId)
        .eq('id', productId);

    try {
      await _db
          .from('nf_branch_inventory')
          .update({'cost': effCost, 'updated_at': nowIso})
          .eq('tenant_id', OfficeConfig.tenantId)
          .eq('branch_id', branchId)
          .eq('product_id', productId);
    } catch (_) {}
  }

  Future<void> bridgeTempoPurchaseToOfficeRpc({
    required String purchaseId,
    required String supplierName,
    required int amount,
    required String dueDate,
    required String note,
    required String staffName,
    required String branchId,
  }) async {
    await _db.rpc(
      'nf_bridge_tempo_purchase_to_office',
      params: {
        'p_purchase_id': purchaseId,
        'p_supplier_name': supplierName,
        'p_amount': amount,
        'p_due_date': dueDate,
        'p_note': note,
        'p_staff_name': staffName,
        'p_tenant_id': OfficeConfig.tenantId,
        'p_branch_id': branchId,
      },
    );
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
      'nf_hr_schedules',
      'nf_hr_announcements',
      'nf_hr_leave_quotas',
      'nf_hr_dzikir',
      'nf_employees',
      'nf_attendance',
      'nf_office_config',
      'nf_settings',
      'nf_transactions',
      'nf_waste_logs',
      'nf_expenses',
      'nf_inventory',
      'nf_branch_inventory',
      'nf_stock_transfers',
      'nf_purchases',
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
