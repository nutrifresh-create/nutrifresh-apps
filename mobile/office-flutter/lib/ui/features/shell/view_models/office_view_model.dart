import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/office_config.dart';
import '../../../../core/services/nf_file_share.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../data/services/office_native_bridges.dart';
import '../../../../data/services/office_storage_service.dart';
import '../../../../data/services/office_supabase_service.dart';
import '../../../../domain/models/office_models.dart';

/// State manager utama NutriFresh Office Flutter (Auth RBAC, Filter Bulan/Cabang,
/// Beranda Eksekutif, Keuangan Penuh, Antrean Bendahara, HR/Payroll & Realtime Sync).
class OfficeViewModel extends ChangeNotifier {
  final OfficeSupabaseService _supa = OfficeSupabaseService.instance;
  final OfficeStorageService _store = OfficeStorageService.instance;

  bool initializing = true;
  bool loadingData = false;
  bool isOffline = false;
  String? lastSyncError;
  DateTime? lastSyncedAt;
  String? authError;
  OfficeProfile? profile;

  /// Mode preview peran untuk Owner (`null` = peran asli; `'bendahara'` / `'hr'` = simulasi).
  String? ownerRolePreview;

  /// Filter global bulan (WIB `YYYY-MM`) & cabang (`ALL` atau id cabang).
  String activeMonth = currentYmWib();
  String branchFilter = 'ALL';

  /// Filter lokal Buku Kas.
  String cashbookScope = 'month'; // 'month' | 'all'
  String cashbookSearch = '';

  /// Draft papan jadwal shift disimpan di ViewModel agar TIDAK hilang saat pindah tab utama!
  final Map<String, ({OfficeSchedule? entry, String existingId, String branchLabel})> schedDrafts = {};

  DateTime? lastBackupAt;
  bool backupBannerDismissed = false;

  // Master & Live Collections
  OfficeStoreSettings settings = const OfficeStoreSettings();
  OfficeConfigModel config = const OfficeConfigModel();
  OfficeCashSummary serverCash = const OfficeCashSummary();
  List<OfficeCashbookEntry> cashbook = const [];
  List<OfficeDebt> debts = const [];
  List<OfficeAsset> assets = const [];
  List<OfficeHrRequest> hrRequests = const [];
  List<OfficePayrollEntry> payroll = const [];
  List<OfficeLoan> loans = const [];
  List<OfficeEmployee> employees = const [];
  List<OfficeAttendance> attendance = const [];
  List<OfficeSchedule> schedules = const [];
  List<OfficeAnnouncement> announcements = const [];
  List<OfficeLeaveQuota> leaveQuotas = const [];
  List<OfficeDzikir> dzikir = const [];

  // POS Live Feed
  List<OfficePosTx> posTransactions = const [];
  List<OfficePosWaste> posWasteLogs = const [];
  List<OfficePosExpense> posExpenses = const [];
  List<OfficePosProduct> posInventory = const [];
  List<OfficeBranchStock> branchInventory = const [];
  List<OfficeStockTransfer> stockTransfers = const [];
  List<OfficePurchase> posPurchases = const [];

  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _rtChannel;
  Timer? _rtDebounce;
  StreamSubscription<RemoteMessage>? _fcmSub;
  StreamSubscription<String>? _fcmTokenRefreshSub;
  bool _verifyingSession = false;
  bool _pendingRealtimeRefresh = false;
  int _loadGeneration = 0;
  final Set<String> _actionLocks = {};

  /// Cegah double-submit / klik berulang pada aksi mutasi sensitif (1:1 `runWithActionLock` Web).
  Future<T> runWithActionLock<T>(String key, Future<T> Function() fn) async {
    if (_actionLocks.contains(key)) {
      throw Exception('Sedang memproses aksi sebelumnya, mohon tunggu sebentar...');
    }
    _actionLocks.add(key);
    try {
      return await fn();
    } finally {
      _actionLocks.remove(key);
    }
  }

  void setSchedDraft(
    String key,
    ({OfficeSchedule? entry, String existingId, String branchLabel}) value,
  ) {
    schedDrafts[key] = value;
    notifyListeners();
  }

  void removeSchedDraft(String key) {
    if (schedDrafts.remove(key) != null) notifyListeners();
  }

  void clearSchedDrafts() {
    if (schedDrafts.isNotEmpty) {
      schedDrafts.clear();
      notifyListeners();
    }
  }

  bool get isAuthenticated => profile != null && profile!.isAuthorizedForOffice;

  /// Peran UI efektif (menghormati Role Preview Owner).
  String get effectiveRole {
    final p = profile;
    if (p == null) return 'none';
    if (p.isOwner && ownerRolePreview != null && ownerRolePreview!.isNotEmpty) {
      return ownerRolePreview!;
    }
    return p.primaryRole;
  }

  /// Strict Owner: Owner asli DAN tidak sedang dalam mode preview Bendahara/HR.
  bool get isStrictOwner =>
      profile != null && profile!.isOwner && effectiveRole == 'owner';

  /// Hak akses gabungan menu yang diizinkan untuk user saat ini.
  Set<String> get allowedMenuKeys {
    final p = profile;
    if (p == null) return const {};
    if (p.isOwner && ownerRolePreview != null && ownerRolePreview != 'owner') {
      return Set<String>.from(config.menuAccess[ownerRolePreview!] ?? const []);
    }
    if (p.isOwner || p.verifiedRoles.contains('owner')) {
      return Set<String>.from(kAllOfficeMenuKeys);
    }
    final out = <String>{};
    for (final r in p.verifiedRoles) {
      out.addAll(config.menuAccess[r] ?? const []);
    }
    return out;
  }

  bool canAccessMenu(String key) => allowedMenuKeys.contains(key);

  bool get canAccessBeranda => canAccessMenu('ringkasan');
  bool get canAccessKeuangan =>
      canAccessMenu('ringkasan') || canAccessMenu('kewajiban') || canAccessMenu('aset');
  bool get canAccessHr =>
      canAccessMenu('hrd') ||
      canAccessMenu('absensi_foto') ||
      canAccessMenu('jadwal_shift') ||
      canAccessMenu('cuti_pinjaman') ||
      canAccessMenu('pengumuman') ||
      canAccessMenu('karyawan');
  bool get canAccessPayroll => canAccessMenu('payroll');

  /// Daftar indeks pilar utama (0=Beranda, 1=Keuangan, 2=HR, 3=Gaji, 4=Atur) yang diizinkan RBAC.
  List<int> get allowedPillarIndices => [
        if (canAccessBeranda) 0,
        if (canAccessKeuangan) 1,
        if (canAccessHr) 2,
        if (canAccessPayroll) 3,
        4, // Atur selalu tersedia untuk Tema, Profil & Keluar
      ];

  /// Pilar awal sesuai peran (`HR -> HR & Tim`, `Owner/Bendahara -> Beranda`).
  int get defaultPillarIndex {
    final allowed = allowedPillarIndices;
    if (effectiveRole == 'hr' && allowed.contains(2)) return 2;
    return allowed.isNotEmpty ? allowed.first : 4;
  }

  bool get canManageFinance =>
      isStrictOwner ||
      ((effectiveRole == 'bendahara' || (profile?.hasBendahara == true && ownerRolePreview == null)) &&
          canAccessKeuangan);
  bool get canManageHr =>
      isStrictOwner ||
      ((effectiveRole == 'hr' || (profile?.hasHr == true && ownerRolePreview == null)) && canAccessHr);
  bool get canExportExcel => canAccessMenu('export_excel');
  bool get canExportFinanceExcel => canExportExcel && canAccessKeuangan;
  bool get canExportHrExcel =>
      canExportExcel &&
      (isStrictOwner ||
          effectiveRole == 'hr' ||
          (profile?.hasHr == true && ownerRolePreview == null)) &&
      (canAccessMenu('hrd') || canAccessMenu('karyawan'));

  /// Daftar seluruh cabang (dari `store_settings` + cabang yang muncul di cashbook/debts).
  List<OfficeBranch> get allBranches {
    final map = <String, OfficeBranch>{
      for (final b in settings.branches) b.id: b,
    };
    for (final c in cashbook) {
      if (c.branchId.isNotEmpty && !map.containsKey(c.branchId)) {
        map[c.branchId] = OfficeBranch(id: c.branchId, name: c.branchId);
      }
    }
    for (final d in debts) {
      if (d.branchId.isNotEmpty && !map.containsKey(d.branchId)) {
        map[d.branchId] = OfficeBranch(id: d.branchId, name: d.branchId);
      }
    }
    return map.values.toList();
  }

  String get activeWriteBranchId =>
      branchFilter != 'ALL' ? branchFilter : OfficeConfig.defaultBranchId;

  String branchNameOf(String id) {
    if (id == 'ALL') return 'Semua Cabang';
    for (final b in allBranches) {
      if (b.id == id) return b.name;
    }
    return id;
  }

  /// Pengingat backup 7 hari khusus Strict Owner.
  bool get shouldShowBackupReminder {
    if (!isStrictOwner || backupBannerDismissed) return false;
    if (lastBackupAt == null) return true;
    return DateTime.now().difference(lastBackupAt!).inDays >= 7;
  }

  /// Ringkasan finansial bulanan sesuai `activeMonth` & `branchFilter`.
  OfficeMonthlyFinancials get monthlyFinancials => OfficeMonthlyFinancials.compute(
        ym: activeMonth,
        branchFilter: branchFilter,
        transactions: posTransactions,
        wasteLogs: posWasteLogs,
        posExpenses: posExpenses,
        cashbook: cashbook,
        debts: debts,
        assets: assets,
        inventory: posInventory,
        branchInventory: branchInventory,
        serverCashSummary: serverCash,
      );

  /// Perbandingan performa cabang (Fix Bug Web #1: omset akurat + cabang baru tidak fallback ke SKU global!).
  List<({OfficeBranch branch, int activeSkuCount, int monthOmset, int monthNetProfit})>
      get branchComparisonRows {
    final out = <({OfficeBranch branch, int activeSkuCount, int monthOmset, int monthNetProfit})>[];
    final anyBranchInv = branchInventory.isNotEmpty;
    for (final b in allBranches) {
      final hasThisBranchRows = branchInventory.any((bi) => bi.branchId == b.id);
      final skuCount = branchInventory
          .where((bi) => bi.branchId == b.id && bi.active && bi.stock > 0)
          .length;
      final effectiveSku = hasThisBranchRows
          ? skuCount
          : (!anyBranchInv && b.id == OfficeConfig.defaultBranchId
              ? posInventory.where((p) => p.active && p.stock > 0).length
              : 0);
      final fin = OfficeMonthlyFinancials.compute(
        ym: activeMonth,
        branchFilter: b.id,
        transactions: posTransactions,
        wasteLogs: posWasteLogs,
        posExpenses: posExpenses,
        cashbook: cashbook,
        debts: debts,
        assets: assets,
        inventory: posInventory,
        branchInventory: branchInventory,
      );
      out.add((
        branch: b,
        activeSkuCount: effectiveSku,
        monthOmset: fin.posOmset,
        monthNetProfit: fin.netProfit,
      ));
    }
    return out;
  }

  /// Produk yang ditandai "Minta Kulakan" oleh staf POS.
  List<OfficePosProduct> get lowStockRequestedProducts =>
      posInventory.where((p) => p.lowStockRequested).toList();

  /// Antrean ACC & Transfer Bendahara (Payroll Diajukan + Kasbon Disetujui + Pinjaman Menunggu Pencairan).
  List<OfficeApprovalQueueItem> get bendaharaQueue {
    final items = <OfficeApprovalQueueItem>[];
    for (final p in payroll) {
      if (p.isPendingBendahara) {
        final empObj = _findEmployeeByIdentity(p.employeeId, p.empName);
        final liveCalc = empObj != null ? computePayrollForEmployee(empObj, p.ym) : null;
        final liveAmount = liveCalc != null
            ? liveCalc.netPay
            : (p.netPay > 0 ? p.netPay : (p.baseSalary + p.allowance - p.kasbonDeducted).clamp(0, 999999999));
        final liveKasbon = liveCalc?.kasbonRp ?? p.kasbonDeducted;
        final sub = 'Diajukan oleh ${p.submittedBy.isNotEmpty ? p.submittedBy : 'HR'}'
            '${liveKasbon > 0 ? ' • Pot. Kasbon ${formatRupiah(liveKasbon)}' : ''}';
        items.add(OfficeApprovalQueueItem(
          kind: 'payroll',
          refId: p.id,
          title: 'Gaji ${p.empName} (${formatYearMonthId(p.ym, short: true)})',
          subtitle: sub,
          amount: liveAmount,
          ym: p.ym,
          empName: p.empName,
        ));
      }
    }
    for (final r in hrRequests) {
      if (r.isPendingKasbonDisbursement) {
        items.add(OfficeApprovalQueueItem(
          kind: 'kasbon',
          refId: r.id,
          title: 'Kasbon ${r.empName}',
          subtitle: '${formatDateStrId(r.reqDate)}${r.note.isNotEmpty ? ' • ${r.note}' : ''}',
          amount: r.cashAmount,
          empName: r.empName,
        ));
      }
    }
    for (final l in loans) {
      if (l.isPendingDisbursement) {
        items.add(OfficeApprovalQueueItem(
          kind: 'loan',
          refId: l.id,
          title: 'Pinjaman ${l.employeeName}',
          subtitle: 'Cicilan ${formatRupiah(l.monthlyInstallment)}/bln${l.note.isNotEmpty ? ' • ${l.note}' : ''}',
          amount: l.totalAmount,
          empName: l.employeeName,
        ));
      }
    }
    return items;
  }

  /// Buku kas bulan aktif bersih (non-VOID, filter cabang saja, TIDAK terkontaminasi kotak cari UI!) untuk Ekspor Excel.
  List<OfficeCashbookEntry> get cashbookForActiveMonthExport => cashbook
      .where((e) =>
          !e.isVoided &&
          e.ym == activeMonth &&
          (branchFilter == 'ALL' || e.branchId == branchFilter))
      .toList();

  /// Hitung pemakaian Cuti tahunan dinamis dari `hrRequests` (1:1 `web/staff.html:4459-4468`).
  int computeUsedLeaveDays(OfficeEmployee emp, int year, {int storedUsedDays = 0}) {
    final prefix = '$year-';
    final eid = emp.id.trim();
    final enm = emp.name.trim().toLowerCase();
    var usedFromReq = 0;
    for (final r in hrRequests) {
      if (!r.isApproved || r.reqType != 'Cuti') continue;
      if (!r.reqDate.startsWith(prefix)) continue;
      final match = (eid.isNotEmpty && r.employeeId == eid) ||
          (enm.isNotEmpty && r.empName.trim().toLowerCase() == enm);
      if (match) usedFromReq += r.days.clamp(1, 31);
    }
    return usedFromReq > storedUsedDays ? usedFromReq : storedUsedDays;
  }

  int get pendingHrCount => hrRequests.where((r) => r.isPending).length;
  int get pendingPayrollCount => payroll.where((p) => p.isPendingBendahara).length;
  int get pendingTransferCount => stockTransfers.where((t) => t.isPending).length;

  List<OfficePurchase> get pendingOwnerPurchases {
    return posPurchases.where((p) {
      if (!p.isPendingOwner) return false;
      if (branchFilter != 'ALL' && p.branchId != branchFilter) return false;
      return true;
    }).toList();
  }

  int get pendingOwnerPurchasesCount => pendingOwnerPurchases.length;

  List<OfficePurchase> get filteredPurchases {
    return posPurchases.where((p) {
      if (branchFilter != 'ALL' && p.branchId != branchFilter) return false;
      return true;
    }).toList();
  }

  /// Buku kas terfilter (cabang + scope bulan/semua + pencarian teks).
  List<OfficeCashbookEntry> get filteredCashbook {
    final q = cashbookSearch.trim().toLowerCase();
    return cashbook.where((e) {
      if (branchFilter != 'ALL' && e.branchId != branchFilter) return false;
      if (cashbookScope == 'month' && e.ym != activeMonth) return false;
      if (q.isNotEmpty) {
        final hay = '${e.category} ${e.note} ${e.date} ${e.kind} ${e.entryGroup}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  int get otherMonthsActiveCashbookCount => cashbook
      .where((e) =>
          !e.isVoided &&
          (branchFilter == 'ALL' || e.branchId == branchFilter) &&
          e.ym != activeMonth)
      .length;

  List<OfficeDebt> get filteredDebts => debts
      .where((d) => branchFilter == 'ALL' || d.branchId == branchFilter)
      .toList();

  List<OfficeAsset> get filteredAssets => assets
      .where((a) => !a.isVoided && (branchFilter == 'ALL' || a.branchId == branchFilter))
      .toList();

  // =========================================================================
  // LIFECYCLE & AUTH
  // =========================================================================

  Future<void> bootstrap() async {
    initializing = true;
    authError = null;
    notifyListeners();

    branchFilter = await _store.loadBranchFilter();
    lastBackupAt = await _store.loadLastBackupAt();

    _authSub ??= Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn) {
        unawaited(_verifySessionAndLoad());
      } else if (data.event == AuthChangeEvent.signedOut) {
        _resetSessionInMemory();
        notifyListeners();
      }
    });

    if (_supa.currentUser != null) {
      await _verifySessionAndLoad();
    } else {
      initializing = false;
      notifyListeners();
    }
  }

  Future<void> signInWithGoogle() async {
    authError = null;
    notifyListeners();
    try {
      final completedNative = await _supa.signInWithGoogle();
      if (completedNative) {
        await _verifySessionAndLoad();
      }
    } catch (e) {
      authError = '$e'.replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  Future<void> _verifySessionAndLoad() async {
    if (_verifyingSession) return;
    _verifyingSession = true;
    initializing = true;
    authError = null;
    notifyListeners();

    try {
      final user = _supa.currentUser;
      if (user == null) {
        _resetSessionInMemory();
        initializing = false;
        notifyListeners();
        return;
      }

      final prof = await _supa.fetchMyStaffProfileRpc();
      final isAuth = prof['is_authenticated'] == true;
      final isStaffFlag = prof['is_staff'] == true;
      final ownerConfigured = prof['owner_configured'] != false;
      final isOwner = prof['is_owner'] == true || (!ownerConfigured && isAuth);
      final status = asStr(prof['status'], 'Aktif');
      final roleStr = asStr(prof['role'], asStr(prof['role_key'], isOwner ? 'Owner' : ''));
      final roles = resolveOfficeRolesFromText(roleStr, isOwnerFlag: isOwner);

      if (!isAuth ||
          status.toLowerCase() == 'non-aktif' ||
          (!isOwner && !isStaffFlag && roles.isEmpty) ||
          roles.isEmpty) {
        await _supa.signOut();
        _resetSessionInMemory();
        authError =
            'Akun ${user.email ?? ''} tidak memiliki akses Tim Inti Office (khusus Owner, Bendahara, atau HR). '
            'Untuk absensi & pengajuan karyawan, silakan gunakan aplikasi NutriFresh Staff.';
        initializing = false;
        notifyListeners();
        return;
      }

      profile = OfficeProfile(
        email: asStr(prof['email'], user.email ?? '').toLowerCase(),
        name: asStr(prof['name'], user.userMetadata?['full_name']?.toString() ?? 'Tim Office'),
        employeeId: asStr(prof['employee_id']),
        roleLabel: isOwner ? 'Owner' : roleStr,
        verifiedRoles: roles,
        branch: asStr(prof['branch'], OfficeConfig.defaultBranchId),
        isOwner: isOwner,
        ownerConfigured: ownerConfigured,
      );
      ownerRolePreview = null;

      await refreshAllData();
      _startRealtime();
      unawaited(_registerPushQuiet());
    } catch (e) {
      final raw = '$e'.replaceFirst('Exception: ', '');
      final low = raw.toLowerCase();
      if (low.contains('socketexception') || low.contains('failed host lookup') || low.contains('network')) {
        authError = 'Tidak ada koneksi internet. Periksa Wi-Fi/seluler Anda lalu coba masuk kembali.';
      } else {
        authError = 'Gagal verifikasi akun Office: $raw';
      }
    } finally {
      _verifyingSession = false;
      initializing = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await _supa.signOut();
    _resetSessionInMemory();
    notifyListeners();
  }

  void _resetSessionInMemory() {
    profile = null;
    ownerRolePreview = null;
    cashbook = const [];
    debts = const [];
    assets = const [];
    hrRequests = const [];
    payroll = const [];
    loans = const [];
    employees = const [];
    attendance = const [];
    schedules = const [];
    announcements = const [];
    leaveQuotas = const [];
    dzikir = const [];
    posTransactions = const [];
    posWasteLogs = const [];
    posExpenses = const [];
    posInventory = const [];
    posPurchases = const [];
    branchInventory = const [];
    stockTransfers = const [];
    serverCash = const OfficeCashSummary();
    schedDrafts.clear();
    isOffline = false;
    lastSyncError = null;
    lastSyncedAt = null;
    _rtChannel?.unsubscribe();
    _rtChannel = null;
  }

  Future<void> refreshAllData() async {
    if (profile == null) return;
    final gen = ++_loadGeneration;
    final reqMonth = activeMonth;
    final reqBranch = branchFilter;
    loadingData = true;
    notifyListeners();
    try {
      final results = await Future.wait<dynamic>([
        _supa.fetchStoreSettings(),
        _supa.fetchOfficeConfig(),
        _supa.fetchServerCashSummary(reqBranch),
        _supa.fetchCashbook(reqMonth, branchFilter: reqBranch),
        _supa.fetchDebts(),
        _supa.fetchAssets(),
        _supa.fetchHrRequests(),
        _supa.fetchPayroll(),
        _supa.fetchLoans(),
        _supa.fetchEmployees(),
        _supa.fetchAttendance(reqMonth),
        _supa.fetchSchedules(reqMonth),
        _supa.fetchAnnouncements(),
        _supa.fetchLeaveQuotas(),
        _supa.fetchDzikir(reqMonth),
        _supa.fetchPosTransactionsForMonth(reqMonth, branchFilter: reqBranch),
        _supa.fetchPosWasteForMonth(reqMonth, branchFilter: reqBranch),
        _supa.fetchPosExpensesForMonth(reqMonth, branchFilter: reqBranch),
        _supa.fetchPosInventory(),
        _supa.fetchBranchInventory(),
        _supa.fetchStockTransfers(),
        _supa.fetchPurchases(),
      ]);

      // Abaikan hasil lama bila user sudah berpindah bulan/cabang lebih baru
      if (gen != _loadGeneration) return;

      var failedCount = 0;
      void applyIfOk<T>(int idx, void Function(T val) assign) {
        final v = results[idx];
        if (v != null) {
          assign(v as T);
        } else {
          failedCount++;
        }
      }

      applyIfOk<OfficeStoreSettings>(0, (v) => settings = v);
      applyIfOk<OfficeConfigModel>(1, (v) => config = v);
      applyIfOk<OfficeCashSummary>(2, (v) => serverCash = v);
      applyIfOk<List<OfficeCashbookEntry>>(3, (v) => cashbook = v);
      applyIfOk<List<OfficeDebt>>(4, (v) => debts = v);
      applyIfOk<List<OfficeAsset>>(5, (v) => assets = v);
      applyIfOk<List<OfficeHrRequest>>(6, (v) => hrRequests = v);
      applyIfOk<List<OfficePayrollEntry>>(7, (v) => payroll = v);
      applyIfOk<List<OfficeLoan>>(8, (v) => loans = v);
      applyIfOk<List<OfficeEmployee>>(9, (v) => employees = v);
      applyIfOk<List<OfficeAttendance>>(10, (v) => attendance = v);
      applyIfOk<List<OfficeSchedule>>(11, (v) => schedules = v);
      applyIfOk<List<OfficeAnnouncement>>(12, (v) => announcements = v);
      applyIfOk<List<OfficeLeaveQuota>>(13, (v) => leaveQuotas = v);
      applyIfOk<List<OfficeDzikir>>(14, (v) => dzikir = v);
      applyIfOk<List<OfficePosTx>>(15, (v) => posTransactions = v);
      applyIfOk<List<OfficePosWaste>>(16, (v) => posWasteLogs = v);
      applyIfOk<List<OfficePosExpense>>(17, (v) => posExpenses = v);
      applyIfOk<List<OfficePosProduct>>(18, (v) => posInventory = v);
      applyIfOk<List<OfficeBranchStock>>(19, (v) => branchInventory = v);
      applyIfOk<List<OfficeStockTransfer>>(20, (v) => stockTransfers = v);
      applyIfOk<List<OfficePurchase>>(21, (v) => posPurchases = v);

      if (failedCount >= 6) {
        isOffline = true;
        lastSyncError = 'Koneksi ke server terganggu — menampilkan data terakhir tersimpan.';
      } else {
        isOffline = false;
        lastSyncError = null;
        lastSyncedAt = DateTime.now();
      }
    } finally {
      if (gen == _loadGeneration) {
        loadingData = false;
        notifyListeners();
        if (_pendingRealtimeRefresh && profile != null) {
          _pendingRealtimeRefresh = false;
          unawaited(refreshAllData());
        }
      }
    }
  }

  void _startRealtime() {
    _rtChannel?.unsubscribe();
    _rtChannel = _supa.subscribeOfficeChanges(() {
      _rtDebounce?.cancel();
      _rtDebounce = Timer(const Duration(milliseconds: 1200), () {
        if (profile == null) return;
        if (loadingData) {
          _pendingRealtimeRefresh = true;
        } else {
          unawaited(refreshAllData());
        }
      });
    });
  }

  Future<void> _registerPushQuiet() async {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile || profile == null) return;
    try {
      await OfficeNotifBridge.ensureChannel();
      OfficeNotifBridge.listenTaps((_) => unawaited(refreshAllData()));
      unawaited(OfficeNotifBridge.consumeInitialTap().then((tap) {
        if (tap != null) unawaited(refreshAllData());
      }));
      _fcmSub ??= FirebaseMessaging.onMessage.listen((msg) {
        unawaited(refreshAllData());
        final title = msg.notification?.title ?? asStr(msg.data['title']);
        final body = msg.notification?.body ?? asStr(msg.data['body']);
        if (title.isNotEmpty || body.isNotEmpty) {
          unawaited(OfficeNotifBridge.showLocal(
            title: title.isNotEmpty ? title : 'NutriFresh Office',
            body: body.isNotEmpty ? body : 'Ada pembaruan data Office.',
            refId: asStr(msg.data['ref_id'], asStr(msg.data['order_id'])),
            eventType: asStr(msg.data['event_type'], 'office'),
          ));
        }
      });
      _fcmTokenRefreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((newTok) {
        if (newTok.isNotEmpty && profile != null) {
          unawaited(_supa.registerPushToken(
            token: newTok,
            email: profile!.email,
            branchId: activeWriteBranchId,
          ));
        }
      });
      final tok = await FirebaseMessaging.instance.getToken();
      if (tok != null && tok.isNotEmpty) {
        await _supa.registerPushToken(
          token: tok,
          email: profile!.email,
          branchId: activeWriteBranchId,
        );
      }
    } catch (_) {}
  }

  // =========================================================================
  // GLOBAL FILTERS & ROLE PREVIEW
  // =========================================================================

  Future<void> setActiveMonth(String ym) async {
    if (ym == activeMonth) return;
    activeMonth = ym;
    notifyListeners();
    await refreshAllData();
  }

  Future<void> setBranchFilter(String branchId) async {
    if (branchId == branchFilter) return;
    branchFilter = branchId;
    await _store.saveBranchFilter(branchId);
    notifyListeners();
    await refreshAllData();
  }

  void setOwnerRolePreview(String? role) {
    if (profile?.isOwner != true) return;
    ownerRolePreview = (role == null || role == 'owner') ? null : role;
    notifyListeners();
  }

  void setCashbookScope(String scope) {
    cashbookScope = scope;
    notifyListeners();
  }

  void setCashbookSearch(String query) {
    cashbookSearch = query;
    notifyListeners();
  }

  void dismissBackupBanner() {
    backupBannerDismissed = true;
    notifyListeners();
  }

  // =========================================================================
  // GELOMBANG 2 — MUTASI KEUANGAN (BUKU KAS, HUTANG/PIUTANG, ASET, ACC)
  // =========================================================================

  Future<void> addQuickFinanceEntry({
    required String mode, // 'out' | 'in' | 'res'
    required int amount,
    required String date,
    required String categoryOrType,
    required String note,
  }) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat mencatat Buku Kas.');
    }
    if (amount <= 0) throw Exception('Nominal harus lebih dari Rp 0.');

    late String id;
    late String kind;
    late String category;
    late String entryGroup;
    final cleanDate = date.trim().isNotEmpty ? date.trim() : todayStrWib();

    if (mode == 'out') {
      id = generateOfficeId('CB');
      kind = 'BEBAN_PERUSAHAAN';
      category = categoryOrType.trim().isNotEmpty ? categoryOrType.trim() : 'Operasional & Perawatan';
      entryGroup = category.toLowerCase().contains('prive') ? 'PRIVE_OWNER' : 'OPERASIONAL';
    } else if (mode == 'in') {
      id = generateOfficeId('CB');
      kind = 'SETORAN_TOKO';
      final isModal = categoryOrType == 'MODAL';
      category = isModal ? 'Modal Awal / Suntik Owner' : 'Setoran Kas Toko';
      entryGroup = isModal ? 'MODAL_OWNER' : 'OPERASIONAL';
    } else {
      id = generateOfficeId('RES');
      kind = categoryOrType == 'DARI_CADANGAN' ? 'DARI_CADANGAN' : 'KE_CADANGAN';
      category = kind == 'DARI_CADANGAN' ? 'Tarik dari Kas Cadangan' : 'Sisihkan ke Kas Cadangan';
      entryGroup = 'OPERASIONAL';
    }

    final entry = OfficeCashbookEntry(
      id: id,
      branchId: activeWriteBranchId,
      date: cleanDate,
      kind: kind,
      category: category,
      note: note.trim().isNotEmpty ? note.trim() : category,
      amount: amount,
      entryGroup: entryGroup,
      status: 'active',
      updatedBy: profile?.name ?? 'Office',
    );
    await _supa.upsertCashbookEntry(entry);
    await refreshAllData();
  }

  Future<void> voidCashbookEntry(OfficeCashbookEntry entry, String reason) async {
    if (!isStrictOwner) {
      throw Exception('VOID Buku Kas hanya dapat dilakukan oleh Strict Owner.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) throw Exception('Alasan VOID wajib diisi.');

    final updated = OfficeCashbookEntry(
      id: entry.id,
      branchId: entry.branchId,
      date: entry.date,
      kind: entry.kind,
      category: entry.category,
      note: entry.note,
      amount: entry.amount,
      entryGroup: entry.entryGroup,
      status: 'voided',
      voidReason: cleanReason,
      voidedBy: profile?.name ?? 'Owner',
      assetId: entry.assetId,
      sourceType: entry.sourceType,
      updatedBy: profile?.name ?? 'Owner',
      rawData: {
        ...entry.rawData,
        'voidedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await _supa.upsertCashbookEntry(updated);
    await _supa.logAuditEvent(
      action: 'VOID_OFFICE_CASHBOOK',
      entityType: 'office_cashbook',
      entityId: entry.id,
      summary: 'VOID ${entry.category} (${formatRupiah(entry.amount)})',
      reason: cleanReason,
      actorName: profile?.name ?? 'Owner',
      actorRole: effectiveRole,
      branchId: entry.branchId,
    );
    await refreshAllData();
  }

  Future<void> addDebtReceivable({
    required String debtType, // HUTANG_SUPPLIER | PIUTANG_TAGIHAN
    required String party,
    required int amount,
    required String dueDate,
    required String note,
  }) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat mencatat Hutang/Piutang.');
    }
    if (party.trim().isEmpty || amount <= 0) {
      throw Exception('Lengkapi nama pihak dan nominal (> Rp 0).');
    }
    final debt = OfficeDebt(
      id: generateOfficeId('DBT'),
      branchId: activeWriteBranchId,
      debtType: debtType,
      party: party.trim(),
      dueDate: dueDate.trim().isNotEmpty ? dueDate.trim() : todayStrWib(),
      amount: amount,
      status: 'Belum Lunas',
      note: note.trim(),
    );
    await _supa.upsertDebt(debt);
    await refreshAllData();
  }

  /// Verifikasi & lengkapi Harga Beli, Koreksi Tare/Krat, Harga Jual & Pembayaran untuk Kulakan Staf.
  Future<void> verifyPendingPurchase({
    required OfficePurchase purchase,
    required List<OfficePurchaseItem> updatedItems,
    required Map<String, int> sellingPriceUpdates,
    required int transferByOwner,
    required String dueDate,
    bool recordCashbookForTransfer = true,
  }) async {
    if (!isStrictOwner) {
      throw Exception('Verifikasi harga kulakan khusus Pemilik Toko (Strict Owner).');
    }
    if (purchase.isVoided) {
      throw Exception('Faktur ini sudah di-VOID.');
    }
    if (!purchase.isPendingOwner) {
      throw Exception('Faktur ini sudah diverifikasi sebelumnya.');
    }
    if (updatedItems.isEmpty) {
      throw Exception('Daftar barang tidak boleh kosong.');
    }
    final grandTotal = updatedItems.fold<int>(0, (s, it) => s + it.subtotal);
    if (grandTotal <= 0) {
      throw Exception('Isi harga beli (> Rp 0) terlebih dahulu.');
    }
    final remaining = (grandTotal - purchase.cashFromDrawer).clamp(0, grandTotal);
    final effTransfer = transferByOwner.clamp(0, remaining);
    final tempoAmount = (remaining - effTransfer).clamp(0, remaining);
    if (tempoAmount > 0 && dueDate.trim().isEmpty) {
      throw Exception('Pilih Tanggal Jatuh Tempo untuk sisa pembayaran Tempo.');
    }

    final actor = profile?.name ?? 'Owner';
    await runWithActionLock('verify_purchase_${purchase.id}', () async {
      // 1. Koreksi stok selisih Tare/Krat secara atomik (0 log Waste!)
      final oldMap = <String, double>{};
      for (final oldIt in purchase.effectiveItems) {
        oldMap[oldIt.productId] = (oldMap[oldIt.productId] ?? 0) + oldIt.baseQty;
      }
      final newMap = <String, double>{};
      for (final newIt in updatedItems) {
        newMap[newIt.productId] = (newMap[newIt.productId] ?? 0) + newIt.baseQty;
      }
      final tareAdjusts = <Map<String, dynamic>>[];
      for (final entry in newMap.entries) {
        final delta = (entry.value - (oldMap[entry.key] ?? 0)).round();
        if (delta != 0) {
          tareAdjusts.add({
            'product_id': entry.key,
            'delta_qty': delta,
            'reason': 'Koreksi Tare/Krat Kulakan Office (${purchase.id})',
          });
        }
      }
      if (tareAdjusts.isNotEmpty) {
        await _supa.batchAdjustStockAtomicRpc(
          items: tareAdjusts,
          reason: 'Koreksi Tare/Krat Kulakan Office (${purchase.id})',
          refId: purchase.id,
          actor: actor,
          branchId: purchase.branchId,
        );
      }

      // 2. Hitung HPP Moving-Average + simpan HPP & Harga Jual baru ke `nf_inventory`
      final freshInv = await _supa.fetchPosInventory() ?? posInventory;
      final freshBranch = await _supa.fetchBranchInventory() ?? branchInventory;
      for (final it in updatedItems) {
        final prodHits = freshInv.where((p) => p.id == it.productId);
        if (prodHits.isEmpty) continue;
        final prod = prodHits.first;
        final bHits = freshBranch
            .where((b) => b.branchId == purchase.branchId && b.productId == it.productId);
        final bRow = bHits.isNotEmpty ? bHits.first : null;
        final curStock = bRow?.stock ?? prod.stock;
        final curCost = (bRow != null && bRow.cost > 0) ? bRow.cost.toDouble() : prod.cost.toDouble();
        final avgCost = OfficePurchase.computeMovingAverageCost(
          currentStockBase: curStock,
          oldUnitCost: curCost,
          incomingBaseQty: it.baseQty,
          incomingUnitCost: it.unitCost,
          unit: it.unit,
        );
        final newSell = sellingPriceUpdates[it.productId] ?? prod.price;
        await _supa.updateProductCostAndPrice(
          productId: it.productId,
          branchId: purchase.branchId,
          newCost: avgCost.round(),
          newPrice: newSell > 0 ? newSell : prod.price,
        );
      }

      // 3. Simpan faktur `nf_purchases` sebagai terverifikasi (Lunas / Tempo)
      final updatedRec = OfficePurchase(
        id: purchase.id,
        branchId: purchase.branchId,
        dateIso: purchase.dateIso,
        supplierName: purchase.supplierName,
        staffName: purchase.staffName,
        invoiceNo: purchase.invoiceNo,
        productId: updatedItems.first.productId,
        productName: purchase.productName,
        qty: updatedItems.first.baseQty,
        unit: updatedItems.first.unit,
        unitCost: updatedItems.first.unitCost,
        totalCost: grandTotal,
        paymentStatus: tempoAmount > 0 ? 'Tempo' : 'Lunas',
        pricingStatus: 'completed',
        cashFromDrawer: purchase.cashFromDrawer,
        transferByOwner: effTransfer,
        tempoAmount: tempoAmount,
        dueDate: tempoAmount > 0 ? dueDate.trim() : '-',
        invoicePhotoUrl: purchase.invoicePhotoUrl,
        paymentProofUrl: purchase.paymentProofUrl,
        rejectPhotoUrl: purchase.rejectPhotoUrl,
        rejectNote: purchase.rejectNote,
        status: purchase.status,
        verifiedBy: actor,
        items: updatedItems,
        rawData: purchase.rawData,
      );
      await _supa.savePurchaseRecord(updatedRec);

      // 4. Catat Buku Kas Perusahaan bila ada TF Owner (idempoten & jenis KULAKAN_STOK agar tidak double-count HPP di Beban Operasional)
      if (recordCashbookForTransfer && effTransfer > 0) {
        await _supa.upsertCashbookEntry(OfficeCashbookEntry(
          id: 'CB-PUR-${purchase.id}',
          branchId: purchase.branchId,
          date: todayStrWib(),
          kind: 'KULAKAN_STOK',
          category: 'Kulakan Buah (TF Owner)',
          note:
              'TF Kulakan ${purchase.supplierName}: ${purchase.productName} (${purchase.id})',
          amount: effTransfer,
          entryGroup: 'STOK',
          status: 'active',
          sourceType: 'pos_purchase',
          updatedBy: actor,
          rawData: {'sourceRef': purchase.id},
        ));
      }

      // 5. Kirim sisa Tempo ke Hutang Supplier Office secara otomatis
      if (tempoAmount > 0) {
        await _supa.bridgeTempoPurchaseToOfficeRpc(
          purchaseId: purchase.id,
          supplierName: purchase.supplierName,
          amount: tempoAmount,
          dueDate: dueDate.trim(),
          note: '${purchase.productName}${purchase.invoiceNo != '-' ? ' [${purchase.invoiceNo}]' : ''}',
          staffName: actor,
          branchId: purchase.branchId,
        );
      }

      unawaited(_supa.logAuditEvent(
        action: 'OFFICE_VERIFY_PURCHASE',
        entityType: 'purchase',
        entityId: purchase.id,
        summary:
            'Verifikasi Kulakan ${purchase.supplierName} (${formatRupiah(grandTotal)} • ${updatedRec.paymentStatus})',
        reason: 'Koreksi tare, isi HPP & harga jual dari NutriFresh Office',
        actorName: actor,
        actorRole: profile?.primaryRole ?? 'owner',
        branchId: purchase.branchId,
      ));
      await refreshAllData();
    });
  }

  Future<void> settleDebtReceivable(OfficeDebt debt) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat melunasi tagihan.');
    }
    if (!debt.isUnpaidActive) return;

    final actor = profile?.name ?? 'Office';
    if (debt.isFromPosPurchase) {
      await _supa.settlePosTempoPurchaseRpc(
        purchaseId: debt.sourceRef,
        actorName: actor,
        branchId: debt.branchId,
      );
    } else {
      final paidDebt = OfficeDebt(
        id: debt.id,
        branchId: debt.branchId,
        debtType: debt.debtType,
        party: debt.party,
        dueDate: debt.dueDate,
        amount: debt.amount,
        status: 'Lunas',
        note: debt.note,
        sourceType: debt.sourceType,
        sourceRef: debt.sourceRef,
        rawData: {
          ...debt.rawData,
          'paidAt': DateTime.now().toUtc().toIso8601String(),
          'paidBy': actor,
        },
      );
      await _supa.upsertDebt(paidDebt);

      final isRec = debt.isReceivable;
      final cb = OfficeCashbookEntry(
        id: 'STL-${debt.id}',
        branchId: debt.branchId,
        date: todayStrWib(),
        kind: isRec ? 'SETORAN_TOKO' : 'BEBAN_PERUSAHAAN',
        category: isRec ? 'Pelunasan Piutang' : 'Pelunasan Hutang Supplier',
        note: 'Pelunasan ${isRec ? 'Piutang' : 'Hutang'}: ${debt.party}${debt.note.isNotEmpty ? ' (${debt.note})' : ''}',
        amount: debt.amount,
        entryGroup: isRec ? 'PELUNASAN_PIUTANG' : 'PELUNASAN_HUTANG_SUPPLIER',
        status: 'active',
        updatedBy: actor,
      );
      await _supa.upsertCashbookEntry(cb);
      await _supa.logAuditEvent(
        action: 'SETTLE_OFFICE_DEBT',
        entityType: 'office_debts',
        entityId: debt.id,
        summary: 'Lunasi ${debt.party} (${formatRupiah(debt.amount)})',
        actorName: actor,
        actorRole: effectiveRole,
        branchId: debt.branchId,
      );
    }
    await refreshAllData();
  }

  Future<void> addAsset({
    required String name,
    required String purchaseDate,
    required int lifeMonths,
    required int cost,
    required int salvage,
    required bool autoCashbook,
  }) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat menambah Aset.');
    }
    if (name.trim().isEmpty || cost <= 0) {
      throw Exception('Nama aset dan harga beli (> Rp 0) wajib diisi.');
    }
    final safeDate = purchaseDate.trim().isNotEmpty ? purchaseDate.trim() : todayStrWib();
    final safeLife = lifeMonths.clamp(1, 600);
    final assetId = generateOfficeId('AST');
    final cbId = autoCashbook ? 'ASTCB-$assetId' : '';

    final asset = OfficeAsset(
      id: assetId,
      branchId: activeWriteBranchId,
      name: name.trim(),
      purchaseDate: safeDate,
      lifeMonths: safeLife,
      cost: cost,
      salvage: salvage.clamp(0, cost),
      status: 'active',
      cashbookId: cbId,
    );
    await _supa.upsertAsset(asset);

    if (autoCashbook) {
      final cb = OfficeCashbookEntry(
        id: cbId,
        branchId: activeWriteBranchId,
        date: safeDate,
        kind: 'BEBAN_PERUSAHAAN',
        category: 'Pembelian Aset',
        note: 'Beli Aset: ${asset.name} ($safeLife bln)',
        amount: cost,
        entryGroup: 'CAPEX_ASET',
        status: 'active',
        assetId: assetId,
        updatedBy: profile?.name ?? 'Office',
      );
      await _supa.upsertCashbookEntry(cb);
    }
    await refreshAllData();
  }

  Future<void> voidAsset(OfficeAsset asset, String reason) async {
    if (!isStrictOwner) {
      throw Exception('VOID Aset hanya dapat dilakukan oleh Strict Owner.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) throw Exception('Alasan VOID wajib diisi.');

    final voided = OfficeAsset(
      id: asset.id,
      branchId: asset.branchId,
      name: asset.name,
      purchaseDate: asset.purchaseDate,
      lifeMonths: asset.lifeMonths,
      cost: asset.cost,
      salvage: asset.salvage,
      status: 'voided',
      voidReason: cleanReason,
      cashbookId: asset.cashbookId,
      rawData: {
        ...asset.rawData,
        'voidedBy': profile?.name ?? 'Owner',
        'voidedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await _supa.upsertAsset(voided);

    // Auto-void entri Buku Kas pembelian aset terkait (termasuk fallback legacy ASTCB-!)
    final assetNameLow = asset.name.trim().toLowerCase();
    for (final cb in cashbook) {
      if (cb.isVoided) continue;
      final exactMatch =
          (asset.cashbookId.isNotEmpty && cb.id == asset.cashbookId) || cb.assetId == asset.id;
      final legacyMatch = cb.id.startsWith('ASTCB-') &&
          cb.date == asset.purchaseDate &&
          cb.amount == asset.cost &&
          assetNameLow.isNotEmpty &&
          cb.note.toLowerCase().contains(assetNameLow);
      if (exactMatch || legacyMatch) {
        final vCb = OfficeCashbookEntry(
          id: cb.id,
          branchId: cb.branchId,
          date: cb.date,
          kind: cb.kind,
          category: cb.category,
          note: cb.note,
          amount: cb.amount,
          entryGroup: cb.entryGroup,
          status: 'voided',
          voidReason: 'Otomatis VOID aset: $cleanReason',
          voidedBy: profile?.name ?? 'Owner',
          assetId: cb.assetId,
          sourceType: cb.sourceType,
          updatedBy: profile?.name ?? 'Owner',
          rawData: {
            ...cb.rawData,
            'voidedAt': DateTime.now().toUtc().toIso8601String(),
          },
        );
        await _supa.upsertCashbookEntry(vCb);
      }
    }

    await _supa.logAuditEvent(
      action: 'VOID_OFFICE_ASSET',
      entityType: 'office_assets',
      entityId: asset.id,
      summary: 'VOID Aset ${asset.name} (${formatRupiah(asset.cost)})',
      reason: cleanReason,
      actorName: profile?.name ?? 'Owner',
      actorRole: effectiveRole,
      branchId: asset.branchId,
    );
    await refreshAllData();
  }

  /// Eksekusi ACC & Transfer Bendahara (Payroll / Kasbon / Pinjaman) — 1 jalur aman dengan action-lock & guard privasi push!
  Future<void> approveAndDisburseQueueItem(
    OfficeApprovalQueueItem item, {
    String? transferRef,
  }) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat menyetujui pencairan dana.');
    }
    await runWithActionLock('disburse:${item.kind}:${item.refId}', () async {
      final actor = profile?.name ?? (effectiveRole == 'bendahara' ? 'Bendahara' : 'Owner');
      final ref = (transferRef != null && transferRef.trim().isNotEmpty)
          ? transferRef.trim()
          : 'Transfer Bank';

      if (item.kind == 'payroll') {
        final found = payroll.where((e) => e.id == item.refId).toList();
        if (found.isEmpty) return;
        final row = found.first;
        if (row.isPaid) return;
        final empObj = _findEmployeeByIdentity(row.employeeId, row.empName) ??
            OfficeEmployee(
              id: row.employeeId,
              branchId: row.branchId,
              name: row.empName,
              email: _findEmailByIdentity(row.employeeId, row.empName),
              phone: '-',
              role: '-',
              branch: branchNameOf(row.branchId),
              status: 'Aktif',
            );
        final calc = computePayrollForEmployee(empObj, row.ym);
        await paySalaryRow(calc, transferRef: ref);
        return;
      } else if (item.kind == 'kasbon') {
        final found = hrRequests.where((r) => r.id == item.refId).toList();
        if (found.isEmpty) return;
        final req = found.first;
        if (req.disbursementStatus == 'Sudah Ditransfer') return;
        if (req.cashAmount <= 0) throw Exception('Nominal kasbon tidak valid.');
        await _supa.upsertHrRequest(OfficeHrRequest(
          id: req.id,
          branchId: req.branchId,
          empName: req.empName,
          reqType: req.reqType,
          reqDate: req.reqDate,
          status: req.status,
          hours: req.hours,
          cashAmount: req.cashAmount,
          note: req.note,
          disbursementStatus: 'Sudah Ditransfer',
          disbursedBy: actor,
          transferRef: ref,
          employeeId: req.employeeId,
          days: req.days,
          swapWithEmpId: req.swapWithEmpId,
          swapWithEmpName: req.swapWithEmpName,
          rawData: {
            ...req.rawData,
            'disbursedAt': DateTime.now().toUtc().toIso8601String(),
          },
        ));
        final cleanId = req.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final ksbId = 'KSB-${cleanId.length > 44 ? cleanId.substring(0, 44) : cleanId}';
        await _supa.upsertCashbookEntry(OfficeCashbookEntry(
          id: ksbId,
          branchId: req.branchId,
          date: todayStrWib(),
          kind: 'PIUTANG_KARYAWAN',
          category: 'Kasbon Karyawan',
          note: 'Transfer Kasbon ${req.empName}${req.note.isNotEmpty ? ' (${req.note})' : ''} • $ref • ACC/TF: $actor',
          amount: req.cashAmount,
          entryGroup: 'PIUTANG_KARYAWAN',
          updatedBy: actor,
        ));
        final empEmail = _findEmailByIdentity(req.employeeId, req.empName);
        if (empEmail.isNotEmpty) {
          unawaited(_supa.sendStaffPushNotice(
            title: '💸 Kasbon Telah Ditransfer!',
            body: 'Kasbon sebesar ${formatRupiah(req.cashAmount)} ($ref) telah dicairkan oleh $actor.',
            targetEmail: empEmail,
            refId: req.id,
            dedupeKey: 'kasbon:${req.id}:tf',
          ));
        }
      } else if (item.kind == 'loan') {
        final found = loans.where((l) => l.id == item.refId).toList();
        if (found.isEmpty) return;
        final loan = found.first;
        if (!loan.isPendingDisbursement) return;
        if (loan.totalAmount <= 0) throw Exception('Nominal pinjaman tidak valid.');
        await _supa.upsertLoan(OfficeLoan(
          id: loan.id,
          branchId: loan.branchId,
          employeeId: loan.employeeId,
          employeeName: loan.employeeName,
          loanDate: loan.loanDate,
          totalAmount: loan.totalAmount,
          paidAmount: loan.paidAmount,
          monthlyInstallment: loan.monthlyInstallment,
          status: 'Aktif',
          note: loan.note,
          disbursedBy: actor,
          transferRef: ref,
          rawData: {
            ...loan.rawData,
            'disbursedAt': DateTime.now().toUtc().toIso8601String(),
          },
        ));
        final cleanId = loan.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final lndId = 'LND-${cleanId.length > 44 ? cleanId.substring(0, 44) : cleanId}';
        await _supa.upsertCashbookEntry(OfficeCashbookEntry(
          id: lndId,
          branchId: loan.branchId,
          date: todayStrWib(),
          kind: 'PIUTANG_KARYAWAN',
          category: 'Pinjaman Karyawan',
          note: 'Pencairan Pinjaman ${loan.employeeName}${loan.note.isNotEmpty && loan.note != '-' ? ' (${loan.note})' : ''} • $ref • ACC/TF: $actor',
          amount: loan.totalAmount,
          entryGroup: 'PIUTANG_KARYAWAN',
          updatedBy: actor,
        ));
        final empEmail = _findEmailByIdentity(loan.employeeId, loan.employeeName);
        if (empEmail.isNotEmpty) {
          unawaited(_supa.sendStaffPushNotice(
            title: '💸 Pinjaman Karyawan Dicairkan!',
            body: 'Pinjaman sebesar ${formatRupiah(loan.totalAmount)} ($ref) telah ditransfer oleh $actor.',
            targetEmail: empEmail,
            refId: loan.id,
            dedupeKey: 'loan:${loan.id}:tf',
          ));
        }
      }

      await refreshAllData();
    });
  }

  /// Backup penuh JSON database Supabase (khusus Strict Owner) -> simpan ke `Download/NutriFresh/`.
  Future<({NfDownloadedFile file, Uint8List bytes, int tableCount, int totalRows})> downloadFullBackupJson() async {
    if (!isStrictOwner) {
      throw Exception('Backup database penuh hanya dapat dilakukan oleh Strict Owner.');
    }
    final res = await _supa.exportFullBackupJsonDetailed();
    final bytes = Uint8List.fromList(utf8.encode(res.jsonStr));
    final file = await nfDownloadDocumentBytes(
      bytes,
      fileName: 'NutriFresh_FullBackup_${todayStrWib()}.json',
      mimeType: 'application/json',
    );
    lastBackupAt = DateTime.now();
    await _store.saveLastBackupAt(lastBackupAt!);
    notifyListeners();
    return (file: file, bytes: bytes, tableCount: res.tableCount, totalRows: res.totalRows);
  }

  // =========================================================================
  // PILAR 3: KARYAWAN & HR (PERSETUJUAN, ABSENSI, JADWAL, PINJAMAN, CUTI, PENGUMUMAN, MASTER)
  // =========================================================================

  static const Set<String> _workShiftNames = {
    'Shift 1',
    'Shift 2',
    'Magang Pagi',
    'Magang Siang',
    'Full Day',
  };

  bool _matchesBranchFilter(String empBranch, String bFilter) {
    if (bFilter == 'ALL' || bFilter.isEmpty) return true;
    final b = (empBranch.isEmpty ? 'Cabang 1 - Cilacap Tengah' : empBranch).toLowerCase();
    final f = bFilter.toLowerCase();
    if (b == f || b.contains(f)) return true;
    for (final br in allBranches) {
      if (br.id.toLowerCase() == f && br.name.isNotEmpty && b.contains(br.name.toLowerCase())) {
        return true;
      }
    }
    final m = RegExp(r'cabang[-\s]*(\d+)', caseSensitive: false).firstMatch(f);
    if (m != null && b.contains('cabang ${m.group(1)}')) return true;
    return false;
  }

  String _branchIdForEmployeeBranch(String empBranch) {
    final low = empBranch.toLowerCase();
    for (final br in allBranches) {
      if (low == br.id.toLowerCase() || low.contains(br.id.toLowerCase()) || low.contains(br.name.toLowerCase())) {
        return br.id;
      }
    }
    final m = RegExp(r'cabang[-\s]*(\d+)', caseSensitive: false).firstMatch(low);
    if (m != null) return 'cabang-${m.group(1)}';
    return branchFilter == 'ALL' ? OfficeConfig.defaultBranchId : branchFilter;
  }

  List<OfficeEmployee> get activeScheduleEmployees {
    final list = employees
        .where((e) => !e.isDeviceAccount && e.isActive && _matchesBranchFilter(e.branch, branchFilter))
        .toList();
    list.sort((a, b) {
      final bc = a.branch.compareTo(b.branch);
      return bc != 0 ? bc : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<OfficeEmployee> get realPayrollEmployees {
    final list = employees
        .where((e) => !e.isDeviceAccount && !e.isIntern && e.isActive && _matchesBranchFilter(e.branch, branchFilter))
        .toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  String scheduleCellKey(String employeeId, String employeeName, String dateStr) {
    final safe = (employeeId.isNotEmpty ? employeeId : employeeName).replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    return 'SCH-$dateStr-${safe.isEmpty ? 'STAFF' : safe}';
  }

  OfficeSchedule? findScheduleFor({
    String employeeId = '',
    required String employeeName,
    required String dateStr,
  }) {
    final dt = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
    if (dt.isEmpty) return null;
    final eid = employeeId.trim();
    final enm = employeeName.trim().toLowerCase();
    for (final s in schedules) {
      final sd = s.schedDate.length >= 10 ? s.schedDate.substring(0, 10) : s.schedDate;
      if (sd != dt) continue;
      if (eid.isNotEmpty && s.employeeId == eid) return s;
      if (enm.isNotEmpty && s.employeeName.trim().toLowerCase() == enm) return s;
    }
    return null;
  }

  OfficeAttendance? findAttendanceFor({
    String employeeId = '',
    required String employeeName,
    required String dateStr,
  }) {
    final dt = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
    if (dt.isEmpty) return null;
    final eid = employeeId.trim();
    final enm = employeeName.trim().toLowerCase();
    for (final a in attendance) {
      final ad = a.dateStr.length >= 10 ? a.dateStr.substring(0, 10) : a.dateStr;
      if (ad != dt) continue;
      if (eid.isNotEmpty && a.employeeId == eid) return a;
      if (enm.isNotEmpty && a.employeeName.trim().toLowerCase() == enm) return a;
    }
    return null;
  }

  OfficeDzikir? findDzikirFor({
    String employeeId = '',
    required String employeeName,
    required String dateStr,
  }) {
    final dt = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
    if (dt.isEmpty) return null;
    final eid = employeeId.trim();
    final enm = employeeName.trim().toLowerCase();
    for (final d in dzikir) {
      if (d.dateStr != dt) continue;
      if (eid.isNotEmpty && d.employeeId == eid) return d;
      if (enm.isNotEmpty && d.employeeName.trim().toLowerCase() == enm) return d;
    }
    return null;
  }

  bool isEmployeeOnApprovedLeave({
    String employeeId = '',
    required String employeeName,
    required String dateStr,
  }) {
    final dt = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
    final enm = employeeName.trim().toLowerCase();
    for (final r in hrRequests) {
      if (!r.isApproved || !const {'Cuti', 'Izin', 'Sakit'}.contains(r.reqType)) continue;
      final matchEmp = (employeeId.isNotEmpty && r.employeeId == employeeId) ||
          (enm.isNotEmpty && r.empName.trim().toLowerCase() == enm);
      if (!matchEmp) continue;
      final start = r.reqDate.length >= 10 ? r.reqDate.substring(0, 10) : r.reqDate;
      if (start.isEmpty) continue;
      final end = addDaysIso(start, (r.days - 1).clamp(0, 30));
      if (dt.compareTo(start) >= 0 && dt.compareTo(end) <= 0) return true;
    }
    return false;
  }

  ({int scheduledWork, int scheduledOff, int mangkir}) calcMonthlyScheduleStats(
    OfficeEmployee emp,
    String ym,
  ) {
    final today = todayStrWib();
    final eid = emp.id.trim();
    final enm = emp.name.trim().toLowerCase();
    var scheduledWork = 0;
    var scheduledOff = 0;
    var mangkir = 0;
    for (final s in schedules) {
      final sd = s.schedDate.length >= 10 ? s.schedDate.substring(0, 10) : s.schedDate;
      if (!sd.startsWith(ym)) continue;
      final match = (eid.isNotEmpty && s.employeeId == eid) ||
          (enm.isNotEmpty && s.employeeName.trim().toLowerCase() == enm);
      if (!match) continue;
      if (_workShiftNames.contains(s.shiftName)) {
        scheduledWork++;
        if (sd.compareTo(today) < 0) {
          final hasAtt = findAttendanceFor(employeeId: emp.id, employeeName: emp.name, dateStr: sd) != null;
          final hasLeave = isEmployeeOnApprovedLeave(employeeId: emp.id, employeeName: emp.name, dateStr: sd);
          if (!hasAtt && !hasLeave) mangkir++;
        }
      } else if (s.shiftName == 'Libur') {
        scheduledOff++;
      }
    }
    return (scheduledWork: scheduledWork, scheduledOff: scheduledOff, mangkir: mangkir);
  }

  List<({String name, String branch, String shift})> get unclockedTodayAlerts {
    final today = todayStrWib();
    final out = <({String name, String branch, String shift})>[];
    for (final emp in activeScheduleEmployees) {
      final sch = findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: today);
      if (sch != null && _workShiftNames.contains(sch.shiftName)) {
        final hasAtt = findAttendanceFor(employeeId: emp.id, employeeName: emp.name, dateStr: today) != null;
        final hasLeave = isEmployeeOnApprovedLeave(employeeId: emp.id, employeeName: emp.name, dateStr: today);
        if (!hasAtt && !hasLeave) {
          out.add((name: emp.name, branch: emp.branch, shift: sch.shiftName));
        }
      }
    }
    return out;
  }

  List<({String name, int count})> get mangkirMonthAlerts {
    final out = <({String name, int count})>[];
    for (final emp in activeScheduleEmployees) {
      final st = calcMonthlyScheduleStats(emp, activeMonth);
      if (st.mangkir > 0) out.add((name: emp.name, count: st.mangkir));
    }
    return out;
  }

  /// Proses ACC / Tolak Pengajuan HR (+ koreksi jam lembur, auto-jadwal Cuti/Izin/Sakit/Tukar Shift, antrean Kasbon & push Staff).
  Future<String> setHrRequestStatus(
    OfficeHrRequest req,
    String newStatus, {
    double? correctedHours,
  }) async {
    if (!canManageHr) throw Exception('Persetujuan pengajuan HR khusus untuk Owner atau HR.');
    final actor = profile?.name ?? 'HR / Owner';
    final actorRole = effectiveRole == 'owner' ? 'Owner' : 'HR / SDM';

    var finalHours = req.hours;
    final nextRaw = Map<String, dynamic>.from(req.rawData);
    if (req.reqType == 'Lembur' && newStatus == 'Disetujui' && correctedHours != null) {
      final rounded = (correctedHours * 2).round() / 2.0;
      if (rounded <= 0) throw Exception('Jam lembur disetujui harus lebih dari 0.');
      if (nextRaw['requestedHours'] == null && rounded != req.hours) {
        nextRaw['requestedHours'] = req.hours;
      }
      finalHours = rounded;
      final hStr = rounded == rounded.roundToDouble() ? '${rounded.toInt()}' : rounded.toStringAsFixed(1);
      nextRaw['durationLabel'] = '$hStr Jam';
    }

    var nextDisb = req.disbursementStatus;
    if (req.reqType == 'Kasbon') {
      if (newStatus == 'Disetujui' && nextDisb != 'Sudah Ditransfer') {
        nextDisb = 'Menunggu Transfer';
      } else if (newStatus == 'Ditolak') {
        nextDisb = '';
      }
    }

    nextRaw['approvedBy'] = actor;
    nextRaw['approvedByRole'] = actorRole;
    nextRaw['reviewedAt'] = DateTime.now().toUtc().toIso8601String();

    final updated = OfficeHrRequest(
      id: req.id,
      branchId: req.branchId,
      empName: req.empName,
      reqType: req.reqType,
      reqDate: req.reqDate,
      status: newStatus,
      hours: finalHours,
      cashAmount: req.cashAmount,
      note: req.note,
      disbursementStatus: nextDisb,
      disbursedBy: req.disbursedBy,
      transferRef: req.transferRef,
      employeeId: req.employeeId,
      days: req.days,
      swapWithEmpId: req.swapWithEmpId,
      swapWithEmpName: req.swapWithEmpName,
      rawData: nextRaw,
    );
    await _supa.upsertHrRequest(updated);

    // Auto-sinkron Jadwal Shift untuk Cuti/Izin/Sakit atau Tukar Shift
    if (newStatus == 'Disetujui' && req.reqDate.length >= 10) {
      final startDt = req.reqDate.substring(0, 10);
      if (const {'Cuti', 'Izin', 'Sakit'}.contains(req.reqType)) {
        final empObj = _findEmployeeByIdentity(req.employeeId, req.empName);
        final empId = req.employeeId.isNotEmpty ? req.employeeId : (empObj?.id ?? '');
        final brLabel = req.branch.isNotEmpty ? req.branch : (empObj?.branch ?? 'Cabang 1 - Cilacap Tengah');
        final effBranchId = _branchIdForEmployeeBranch(brLabel);
        final daysCount = req.days.clamp(1, 31);
        for (var i = 0; i < daysCount; i++) {
          final dt = addDaysIso(startDt, i);
          final sch = OfficeSchedule(
            id: scheduleCellKey(empId, req.empName, dt),
            branchId: effBranchId,
            schedDate: dt,
            employeeId: empId,
            employeeName: req.empName,
            shiftName: req.reqType,
            note: 'Otomatis ACC ${req.reqType} ($actorRole: $actor)',
          );
          await _supa.upsertSchedule(sch, branchLabel: brLabel, autoFromHrId: req.id);
        }
      } else if (req.reqType == 'Tukar Shift' && req.swapWithEmpName.isNotEmpty) {
        final empA = _findEmployeeByIdentity(req.employeeId, req.empName);
        final empB = _findEmployeeByIdentity(req.swapWithEmpId, req.swapWithEmpName);
        final idA = req.employeeId.isNotEmpty ? req.employeeId : (empA?.id ?? '');
        final idB = req.swapWithEmpId.isNotEmpty ? req.swapWithEmpId : (empB?.id ?? '');
        final schA = findScheduleFor(employeeId: idA, employeeName: req.empName, dateStr: startDt);
        final schB = findScheduleFor(employeeId: idB, employeeName: req.swapWithEmpName, dateStr: startDt);
        final shiftA = schA?.shiftName.isNotEmpty == true ? schA!.shiftName : 'Shift 1';
        final shiftB = schB?.shiftName.isNotEmpty == true
            ? schB!.shiftName
            : (shiftA == 'Shift 1' ? 'Shift 2' : 'Shift 1');
        final brA = empA?.branch ?? 'Cabang 1 - Cilacap Tengah';
        final brB = empB?.branch ?? 'Cabang 1 - Cilacap Tengah';
        await _supa.upsertSchedule(
          OfficeSchedule(
            id: schA?.id ?? scheduleCellKey(idA, req.empName, startDt),
            branchId: _branchIdForEmployeeBranch(brA),
            schedDate: startDt,
            employeeId: idA,
            employeeName: req.empName,
            shiftName: shiftB,
            note: 'Tukar shift dgn ${req.swapWithEmpName} (ACC $actor)',
          ),
          branchLabel: brA,
          autoFromHrId: req.id,
        );
        await _supa.upsertSchedule(
          OfficeSchedule(
            id: schB?.id ?? scheduleCellKey(idB, req.swapWithEmpName, startDt),
            branchId: _branchIdForEmployeeBranch(brB),
            schedDate: startDt,
            employeeId: idB,
            employeeName: req.swapWithEmpName,
            shiftName: shiftA,
            note: 'Tukar shift dgn ${req.empName} (ACC $actor)',
          ),
          branchLabel: brB,
          autoFromHrId: req.id,
        );
      }
    }

    final empEmail = _findEmailByIdentity(req.employeeId, req.empName);
    if (empEmail.isNotEmpty) {
      unawaited(_supa.sendStaffPushNotice(
        title: '${newStatus == 'Disetujui' ? '✅' : '❌'} Pengajuan ${req.reqType} $newStatus',
        body: '${req.reqDate} • ${updated.durationLabel} diproses oleh $actor.',
        targetEmail: empEmail,
        refId: req.id,
        dedupeKey: 'hr:${req.id}:$newStatus',
      ));
    }

    await refreshAllData();
    if (req.reqType == 'Kasbon' && newStatus == 'Disetujui') {
      return 'Kasbon ${req.empName} disetujui & masuk ke Antrean Transfer Bendahara!';
    }
    if (newStatus == 'Disetujui' && const {'Cuti', 'Izin', 'Sakit', 'Tukar Shift'}.contains(req.reqType)) {
      return 'Pengajuan ${req.reqType} disetujui & Jadwal Shift otomatis diperbarui!';
    }
    return 'Status pengajuan ${req.empName} diperbarui ke $newStatus.';
  }

  /// Simpan batch perubahan Papan Jadwal Shift 7 Hari + Push Notif ke tiap karyawan terdampak.
  Future<int> saveScheduleBatchChanges(
    Map<String, ({OfficeSchedule? entry, String existingId, String branchLabel})> drafts,
  ) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat menyimpan jadwal shift.');
    if (drafts.isEmpty) return 0;

    final changes = <Map<String, dynamic>>[];
    final affectedEmails = <String>{};
    for (final item in drafts.values) {
      if (item.entry == null || item.entry!.shiftName.isEmpty) {
        changes.add({'op': 'delete', 'id': item.existingId});
      } else {
        final e = item.entry!;
        changes.add({
          'op': 'upsert',
          'id': e.id,
          'branchId': e.branchId,
          'date': e.schedDate,
          'schedDate': e.schedDate,
          'employeeId': e.employeeId,
          'employeeName': e.employeeName,
          'branch': item.branchLabel,
          'shiftName': e.shiftName,
          'note': e.note,
        });
        final em = _findEmailByIdentity(e.employeeId, e.employeeName);
        if (em.isNotEmpty) affectedEmails.add(em);
      }
    }

    await _supa.saveScheduleBatch(changes);
    final actor = profile?.name ?? 'HR / Owner';
    final ts = DateTime.now().millisecondsSinceEpoch;
    for (final em in affectedEmails) {
      unawaited(_supa.sendStaffPushNotice(
        title: '📅 Jadwal Shift Diperbarui',
        body: 'Ada pembaruan jadwal shift oleh $actor. Buka NutriFresh Staff untuk detailnya.',
        eventType: 'schedule_update',
        targetEmail: em,
        dedupeKey: 'schbatch:$ts:$em',
      ));
    }
    schedDrafts.clear();
    await refreshAllData();
    return changes.length;
  }

  Future<void> saveSingleSchedule({
    required OfficeEmployee employee,
    required String dateStr,
    required String shiftName,
    String note = '',
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengatur jadwal shift.');
    final id = scheduleCellKey(employee.id, employee.name, dateStr);
    final entry = OfficeSchedule(
      id: id,
      branchId: _branchIdForEmployeeBranch(employee.branch),
      schedDate: dateStr,
      employeeId: employee.id,
      employeeName: employee.name,
      shiftName: shiftName,
      note: note.trim(),
    );
    await _supa.saveScheduleBatch([
      {
        'op': 'upsert',
        'id': entry.id,
        'branchId': entry.branchId,
        'date': entry.schedDate,
        'schedDate': entry.schedDate,
        'employeeId': entry.employeeId,
        'employeeName': entry.employeeName,
        'branch': employee.branch,
        'shiftName': entry.shiftName,
        'note': entry.note,
      },
    ]);
    schedDrafts.remove(id);
    if (employee.email.isNotEmpty) {
      unawaited(_supa.sendStaffPushNotice(
        title: '📅 Jadwal Shift $dateStr',
        body: 'Shift Anda diatur ke "$shiftName"${note.trim().isNotEmpty ? ' (${note.trim()})' : ''}.',
        eventType: 'schedule_update',
        targetEmail: employee.email,
        refId: id,
        dedupeKey: 'sch:$id:${DateTime.now().millisecondsSinceEpoch}',
      ));
    }
    await refreshAllData();
  }

  Future<void> deleteSingleSchedule({
    required OfficeEmployee employee,
    required String dateStr,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat menghapus jadwal shift.');
    final key = scheduleCellKey(employee.id, employee.name, dateStr);
    final existing = findScheduleFor(employeeId: employee.id, employeeName: employee.name, dateStr: dateStr);
    final targetId = existing?.id ?? key;
    schedDrafts.remove(key);
    if (existing != null) {
      await _supa.saveScheduleBatch([
        {'op': 'delete', 'id': targetId},
      ]);
      await refreshAllData();
    } else {
      notifyListeners();
    }
  }

  String buildWeekScheduleWaText(
    String weekStart,
    Map<String, ({OfficeSchedule? entry, String existingId, String branchLabel})> drafts,
  ) {
    final emps = activeScheduleEmployees;
    final startLbl = shortDayMonthId(weekStart).dm;
    final endLbl = shortDayMonthId(addDaysIso(weekStart, 6)).dm;
    final brTitle = branchNameOf(branchFilter);
    final lines = <String>[
      '*📅 JADWAL SHIFT NUTRIFRESH ($startLbl – $endLbl)*',
      'Cabang: $brTitle',
      '',
    ];
    for (var i = 0; i < 7; i++) {
      final dt = addDaysIso(weekStart, i);
      final info = shortDayMonthId(dt);
      final s1 = <String>[];
      final s2 = <String>[];
      final full = <String>[];
      final off = <String>[];
      for (final emp in emps) {
        final key = scheduleCellKey(emp.id, emp.name, dt);
        final sn = drafts.containsKey(key)
            ? (drafts[key]?.entry?.shiftName ?? '')
            : (findScheduleFor(employeeId: emp.id, employeeName: emp.name, dateStr: dt)?.shiftName ?? '');
        if (sn == 'Shift 1' || sn == 'Magang Pagi') {
          s1.add(emp.name);
        } else if (sn == 'Shift 2' || sn == 'Magang Siang') {
          s2.add(emp.name);
        } else if (sn == 'Full Day') {
          full.add(emp.name);
        } else if (sn.isNotEmpty) {
          off.add('${emp.name} ($sn)');
        }
      }
      lines.add('*${info.day}, ${info.dm}*');
      if (s1.isNotEmpty) lines.add('• Pagi (S1): ${s1.join(', ')}');
      if (s2.isNotEmpty) lines.add('• Sore (S2): ${s2.join(', ')}');
      if (full.isNotEmpty) lines.add('• Full Day: ${full.join(', ')}');
      if (off.isNotEmpty) lines.add('• Libur/Izin: ${off.join(', ')}');
      if (s1.isEmpty && s2.isEmpty && full.isEmpty && off.isEmpty) lines.add('• Belum diatur');
      lines.add('');
    }
    return lines.join('\n').trim();
  }

  /// Catat pinjaman karyawan baru (masuk status `Menunggu Pencairan` di Antrean Bendahara).
  Future<void> addLoanRecord({
    required OfficeEmployee employee,
    required int totalAmount,
    required int monthlyInstallment,
    required String note,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mencatat pinjaman karyawan.');
    if (totalAmount <= 0) throw Exception('Nominal pinjaman harus lebih dari 0.');
    final loan = OfficeLoan(
      id: generateOfficeId('LN'),
      branchId: _branchIdForEmployeeBranch(employee.branch),
      employeeId: employee.id,
      employeeName: employee.name,
      loanDate: todayStrWib(),
      totalAmount: totalAmount,
      paidAmount: 0,
      monthlyInstallment: monthlyInstallment,
      status: 'Menunggu Pencairan',
      note: note.trim().isEmpty ? '-' : note.trim(),
    );
    await _supa.upsertLoan(loan);
    await refreshAllData();
  }

  /// Catat cicilan pinjaman karyawan (+ opsional jurnal Pelunasan Piutang di Buku Kas).
  Future<void> payLoanInstallment(
    OfficeLoan loan, {
    required int amount,
    required bool recordInCashbook,
  }) async {
    if (!canManageFinance && !canManageHr) {
      throw Exception('Pencatatan cicilan memerlukan akses Owner, Bendahara, atau HR.');
    }
    if (loan.isPendingDisbursement) {
      throw Exception('Pinjaman ini belum dicairkan oleh Bendahara/Owner.');
    }
    final clamped = amount.clamp(0, loan.remaining);
    if (clamped <= 0) throw Exception('Nominal cicilan harus lebih dari 0.');

    final nextPaid = (loan.paidAmount + clamped).clamp(0, loan.totalAmount);
    final nextStatus = nextPaid >= loan.totalAmount ? 'Lunas' : 'Aktif';
    await _supa.upsertLoan(OfficeLoan(
      id: loan.id,
      branchId: loan.branchId,
      employeeId: loan.employeeId,
      employeeName: loan.employeeName,
      loanDate: loan.loanDate,
      totalAmount: loan.totalAmount,
      paidAmount: nextPaid,
      monthlyInstallment: loan.monthlyInstallment,
      status: nextStatus,
      note: loan.note,
      disbursedBy: loan.disbursedBy,
      transferRef: loan.transferRef,
      rawData: loan.rawData,
    ));

    if (recordInCashbook && canManageFinance) {
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: generateOfficeId('LNP'),
        branchId: loan.branchId,
        date: todayStrWib(),
        kind: 'PELUNASAN_PIUTANG',
        category: 'Cicilan Pinjaman Karyawan',
        note: 'Cicilan Pinjaman ${loan.employeeName} (${loan.note})',
        amount: clamped,
        entryGroup: 'PELUNASAN_PIUTANG',
        updatedBy: profile?.name ?? 'Office',
      ));
    }
    await refreshAllData();
  }

  /// Simpan jatah cuti tahunan per karyawan.
  Future<void> saveLeaveQuota({
    required OfficeEmployee employee,
    required int annualQuota,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengatur jatah cuti.');
    final year = nowWib().year;
    final safeKey = (employee.id.isNotEmpty ? employee.id : employee.name).replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final id = 'QTA-$year-$safeKey';
    final existing = leaveQuotas.where((q) => q.id == id).toList();
    final q = OfficeLeaveQuota(
      id: id,
      year: year,
      employeeId: employee.id,
      employeeName: employee.name,
      annualQuota: annualQuota.clamp(0, 60),
      usedDays: existing.isNotEmpty ? existing.first.usedDays : 0,
    );
    await _supa.upsertLeaveQuota(q, branchId: _branchIdForEmployeeBranch(employee.branch));
    await refreshAllData();
  }

  /// Buat pengumuman tim + broadcast Push Notif ke seluruh NutriFresh Staff.
  Future<void> addAnnouncement({
    required String title,
    required String body,
    required String priority,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat membuat pengumuman.');
    if (title.trim().isEmpty || body.trim().isEmpty) {
      throw Exception('Judul dan isi pengumuman wajib diisi.');
    }
    final effBranch = branchFilter == 'ALL' ? OfficeConfig.defaultBranchId : branchFilter;
    final entry = OfficeAnnouncement(
      id: generateOfficeId('ANN'),
      branchId: effBranch,
      title: title.trim(),
      body: body.trim(),
      priority: priority == 'urgent' ? 'urgent' : 'info',
      active: true,
      createdBy: profile?.name ?? 'Owner',
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _supa.upsertAnnouncement(entry, branchId: effBranch);
    unawaited(_supa.sendStaffPushNotice(
      title: '${entry.priority == 'urgent' ? '🚨 PENTING: ' : '📢 '}${entry.title}',
      body: entry.body,
      eventType: 'announcement',
      refId: entry.id,
      dedupeKey: 'ann:${entry.id}',
    ));
    await refreshAllData();
  }

  Future<void> toggleAnnouncement(OfficeAnnouncement a) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengubah pengumuman.');
    await runWithActionLock('ann:toggle:${a.id}', () async {
      await _supa.upsertAnnouncement(
        OfficeAnnouncement(
          id: a.id,
          branchId: a.branchId,
          title: a.title,
          body: a.body,
          priority: a.priority,
          active: !a.active,
          createdBy: a.createdBy,
          createdAt: a.createdAt,
        ),
        branchId: a.branchId,
      );
      await refreshAllData();
    });
  }

  Future<void> deleteAnnouncement(String id) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat menghapus pengumuman.');
    await _supa.deleteAnnouncement(id);
    await refreshAllData();
  }

  /// Tambah / edit Master Karyawan + multi-jabatan + set PIN terenkripsi server (`nf_set_employee_pin`).
  Future<void> saveMasterEmployee({
    String? editId,
    required String name,
    required String email,
    required String phone,
    required List<String> roles,
    required String employmentType,
    required String branch,
    required String joinDate,
    required String status,
    required String address,
    required String emergencyContact,
    String? pin,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengelola data karyawan.');
    final cleanName = name.trim();
    final cleanEmail = email.trim().toLowerCase();
    final cleanPin = (pin ?? '').trim();
    if (cleanName.isEmpty || cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      throw Exception('Nama lengkap dan alamat Gmail valid wajib diisi.');
    }
    if (roles.isEmpty) throw Exception('Pilih minimal 1 jabatan / role.');
    if (cleanPin.isNotEmpty && (cleanPin.length < 4 || cleanPin.length > 6)) {
      throw Exception('PIN perangkat toko harus 4 sampai 6 digit angka.');
    }
    final isNew = editId == null || editId.trim().isEmpty;
    if (isNew && cleanPin.isEmpty) {
      throw Exception('Untuk karyawan baru, wajib isi PIN 4 sampai 6 digit angka.');
    }
    final dup = employees.where((e) => e.email.toLowerCase() == cleanEmail && e.id != editId).toList();
    if (dup.isNotEmpty) {
      throw Exception('Email "$cleanEmail" sudah terdaftar atas nama ${dup.first.name}.');
    }

    final empId = isNew
        ? 'EMP-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}'
        : editId.trim();
    final prev = employees.where((e) => e.id == empId).toList();
    final emp = OfficeEmployee(
      id: empId,
      branchId: _branchIdForEmployeeBranch(branch),
      name: cleanName,
      email: cleanEmail,
      phone: phone.trim().isEmpty ? '-' : phone.trim(),
      role: roles.join(', '),
      roles: roles,
      employmentType: employmentType == 'magang' ? 'magang' : 'tetap',
      branch: branch.trim().isEmpty ? 'Cabang 1 - Cilacap Tengah' : branch.trim(),
      joinDate: joinDate.trim().isEmpty ? todayStrWib() : joinDate.trim(),
      status: status == 'Non-Aktif' ? 'Non-Aktif' : 'Aktif',
      address: address.trim().isEmpty ? '-' : address.trim(),
      emergencyContact: emergencyContact.trim().isEmpty ? '-' : emergencyContact.trim(),
      rawData: prev.isNotEmpty ? prev.first.rawData : const {},
    );

    await _supa.upsertEmployee(emp);
    if (cleanPin.isNotEmpty) {
      try {
        await _supa.setEmployeePinRpc(employeeId: empId, pin: cleanPin);
      } catch (pinErr) {
        await refreshAllData();
        throw Exception(
          'Data karyawan $cleanName sudah tersimpan, namun pengaturan PIN gagal: '
          '${'$pinErr'.replaceFirst('Exception: ', '')}. Buka Edit untuk mengatur ulang PIN.',
        );
      }
    }
    await refreshAllData();
  }

  Future<void> toggleEmployeeStatus(OfficeEmployee emp) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengubah status karyawan.');
    await runWithActionLock('emp:toggle:${emp.id}', () async {
      await _supa.upsertEmployee(OfficeEmployee(
        id: emp.id,
        branchId: emp.branchId,
        name: emp.name,
        email: emp.email,
        phone: emp.phone,
        role: emp.role,
        roles: emp.roles,
        employmentType: emp.employmentType,
        branch: emp.branch,
        joinDate: emp.joinDate,
        status: emp.isActive ? 'Non-Aktif' : 'Aktif',
        address: emp.address,
        emergencyContact: emp.emergencyContact,
        rawData: emp.rawData,
      ));
      await refreshAllData();
    });
  }

  Future<void> deleteMasterEmployee(OfficeEmployee emp) async {
    if (!isStrictOwner) throw Exception('Penghapusan permanen karyawan khusus untuk Strict Owner.');
    await _supa.deleteEmployee(emp.id);
    await refreshAllData();
  }

  // =========================================================================
  // PILAR 4: GAJI / PAYROLL + JURNAL GANDA KASBON + SLIP PDF
  // =========================================================================

  List<OfficePayrollCalc> get payrollRowsForActiveMonth {
    final ym = activeMonth;
    return realPayrollEmployees.map((emp) => computePayrollForEmployee(emp, ym)).toList();
  }

  OfficePayrollCalc computePayrollForEmployee(OfficeEmployee emp, String ym) {
    final attM = attendance.where((a) {
      if (a.ym != ym) return false;
      if (emp.id.isNotEmpty && a.employeeId == emp.id) return true;
      return a.employeeName.trim().toLowerCase() == emp.name.trim().toLowerCase();
    }).toList();
    final hadir = attM.length;
    final telat = attM.where((a) => a.isLate).length;
    final schStats = calcMonthlyScheduleStats(emp, ym);

    final approvedHr = hrRequests.where((r) {
      if (!r.isApproved || r.ym != ym) return false;
      if (emp.id.isNotEmpty && r.employeeId == emp.id) return true;
      return r.empName.trim().toLowerCase() == emp.name.trim().toLowerCase();
    }).toList();

    final lemburJam = approvedHr
        .where((r) => r.reqType == 'Lembur')
        .fold<double>(0, (s, r) => s + r.hours);
    final kasbonRp = approvedHr
        .where((r) => r.reqType == 'Kasbon' && r.disbursementStatus == 'Sudah Ditransfer')
        .fold<int>(0, (s, r) => s + r.cashAmount);

    final key = '$ym::${emp.name}';
    OfficePayrollEntry? entry;
    for (final p in payroll) {
      if (p.id == key || (p.ym == ym && p.empName.trim().toLowerCase() == emp.name.trim().toLowerCase())) {
        entry = p;
        break;
      }
    }

    final baseSalary = entry?.baseSalary ?? 1500000;
    final allowance = entry?.allowance ?? 0;
    final overtimeBonus = (lemburJam * config.overtimeRate).round();
    final lateCut = telat * config.lateDeductionRate;
    final netPay = (baseSalary + allowance + overtimeBonus - lateCut - kasbonRp).clamp(0, 999999999);
    final isPaid = entry?.isPaid == true || entry?.paymentStatus == 'Dibayar';
    final status = isPaid ? 'Dibayar' : (entry?.paymentStatus.isNotEmpty == true ? entry!.paymentStatus : 'Draft');

    return OfficePayrollCalc(
      employee: emp,
      ym: ym,
      hadir: hadir,
      telat: telat,
      mangkir: schStats.mangkir,
      scheduledWork: schStats.scheduledWork,
      scheduledOff: schStats.scheduledOff,
      lemburJam: lemburJam,
      kasbonRp: kasbonRp,
      baseSalary: baseSalary,
      allowance: allowance,
      overtimeRate: config.overtimeRate,
      lateDeductionRate: config.lateDeductionRate,
      overtimeBonus: overtimeBonus,
      lateCut: lateCut,
      netPay: netPay,
      isPaid: isPaid,
      paymentStatus: status,
      entry: entry,
    );
  }

  Future<void> savePayrollRates({
    required int overtimeRate,
    required int lateDeductionRate,
  }) async {
    if (!canManageHr && !isStrictOwner) {
      throw Exception('Hanya Owner atau HR yang dapat mengubah tarif lembur/telat.');
    }
    final nextCfg = OfficeConfigModel(
      overtimeRate: overtimeRate.clamp(0, 1000000),
      lateDeductionRate: lateDeductionRate.clamp(0, 1000000),
      menuAccess: config.menuAccess,
      customRoles: config.customRoles,
      rawData: config.rawData,
    );
    await _supa.saveOfficeConfig(nextCfg);
    config = nextCfg;
    notifyListeners();
  }

  Future<void> updateStaffSalaryConfig({
    required OfficePayrollCalc row,
    required int baseSalary,
    required int allowance,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengubah komponen gaji.');
    if (row.isPaid) throw Exception('Gaji ${row.employee.name} periode ${row.ym} sudah dibayar.');
    final nextEntry = OfficePayrollEntry(
      id: row.key,
      branchId: row.entry?.branchId ?? _branchIdForEmployeeBranch(row.employee.branch),
      ym: row.ym,
      empName: row.employee.name,
      baseSalary: baseSalary.clamp(0, 999999999),
      allowance: allowance.clamp(0, 999999999),
      isPaid: false,
      paymentStatus: row.paymentStatus,
      submittedBy: row.submittedBy,
      paidBy: row.paidBy,
      transferRef: row.transferRef,
      netPay: (baseSalary + allowance + row.overtimeBonus - row.lateCut - row.kasbonRp).clamp(0, 999999999),
      kasbonDeducted: row.kasbonRp,
      employeeId: row.employee.id,
      rawData: row.entry?.rawData ?? const {},
    );
    await _supa.upsertPayrollEntry(nextEntry);
    // Update cache lokal langsung agar tidak perlu 21-query storm saat HR mengedit banyak gaji!
    final nextList = List<OfficePayrollEntry>.from(payroll);
    final idx = nextList.indexWhere((p) => p.id == nextEntry.id);
    if (idx >= 0) {
      nextList[idx] = nextEntry;
    } else {
      nextList.insert(0, nextEntry);
    }
    payroll = nextList;
    notifyListeners();
  }

  Future<void> submitPayrollToFinance(OfficePayrollCalc row) async {
    if (!canManageHr) throw Exception('Pengajuan gaji ke Bendahara khusus untuk HR atau Owner.');
    if (row.isPaid) throw Exception('Gaji ${row.employee.name} periode ${row.ym} sudah DIBAYAR.');
    if (row.netPay <= 0) throw Exception('Nominal gaji bersih masih Rp 0.');
    final actor = profile?.name ?? 'HR';
    final nextEntry = OfficePayrollEntry(
      id: row.key,
      branchId: row.entry?.branchId ?? _branchIdForEmployeeBranch(row.employee.branch),
      ym: row.ym,
      empName: row.employee.name,
      baseSalary: row.baseSalary,
      allowance: row.allowance,
      isPaid: false,
      paymentStatus: 'Diajukan',
      submittedBy: actor,
      netPay: row.netPay,
      kasbonDeducted: row.kasbonRp,
      employeeId: row.employee.id,
      rawData: {
        ...(row.entry?.rawData ?? const {}),
        'submittedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await _supa.upsertPayrollEntry(nextEntry);
    // Update cache lokal langsung agar tidak perlu 21-query storm saat HR mengedit banyak gaji!
    final nextList = List<OfficePayrollEntry>.from(payroll);
    final idx = nextList.indexWhere((p) => p.id == nextEntry.id);
    if (idx >= 0) {
      nextList[idx] = nextEntry;
    } else {
      nextList.insert(0, nextEntry);
    }
    payroll = nextList;
    notifyListeners();
  }

  Future<void> paySalaryRow(OfficePayrollCalc row, {required String transferRef}) async {
    if (!canManageFinance) throw Exception('ACC & Transfer gaji khusus untuk Bendahara atau Owner.');
    if (row.isPaid) throw Exception('Gaji ${row.employee.name} periode ${row.ym} sudah tercatat DIBAYAR.');
    if (row.netPay <= 0) throw Exception('Nominal gaji bersih masih Rp 0.');
    final ref = transferRef.trim().isEmpty ? 'Transfer Bank' : transferRef.trim();
    final actor = profile?.name ?? (effectiveRole == 'bendahara' ? 'Bendahara' : 'Owner');
    final brId = row.entry?.branchId ?? _branchIdForEmployeeBranch(row.employee.branch);

    final nextEntry = OfficePayrollEntry(
      id: row.key,
      branchId: brId,
      ym: row.ym,
      empName: row.employee.name,
      baseSalary: row.baseSalary,
      allowance: row.allowance,
      isPaid: true,
      paymentStatus: 'Dibayar',
      submittedBy: row.submittedBy,
      paidBy: actor,
      transferRef: ref,
      netPay: row.netPay,
      kasbonDeducted: row.kasbonRp,
      employeeId: row.employee.id,
      rawData: {
        ...(row.entry?.rawData ?? const {}),
        'paidAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await _supa.upsertPayrollEntry(nextEntry);

    final safeKey = row.key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final keyPart = safeKey.length > 48 ? safeKey.substring(0, 48) : safeKey;
    final today = todayStrWib();
    await _supa.upsertCashbookEntry(OfficeCashbookEntry(
      id: 'PAY-$keyPart',
      branchId: brId,
      date: today,
      kind: 'BEBAN_PERUSAHAAN',
      category: 'Payroll & Gaji',
      note: 'Gaji ${row.employee.name} (${row.ym}) • $ref • ACC/TF: $actor'
          '${row.submittedBy.isNotEmpty ? ' (Ajuan HR: ${row.submittedBy})' : ''}',
      amount: row.netPay,
      entryGroup: 'OPERASIONAL',
      updatedBy: actor,
    ));

    if (row.kasbonRp > 0) {
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: 'PAYK-$keyPart-A',
        branchId: brId,
        date: today,
        kind: 'BEBAN_PERUSAHAAN',
        category: 'Payroll & Gaji (Potongan Kasbon)',
        note: 'Beban gaji kompensasi potong kasbon ${row.employee.name} (${row.ym})',
        amount: row.kasbonRp,
        entryGroup: 'OPERASIONAL',
        updatedBy: actor,
      ));
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: 'PAYK-$keyPart-B',
        branchId: brId,
        date: today,
        kind: 'PELUNASAN_PIUTANG',
        category: 'Pelunasan Kasbon via Gaji',
        note: 'Pelunasan kasbon ${row.employee.name} dari gaji ${row.ym}',
        amount: row.kasbonRp,
        entryGroup: 'PELUNASAN_PIUTANG',
        updatedBy: actor,
      ));
    }

    if (row.employee.email.isNotEmpty) {
      unawaited(_supa.sendStaffPushNotice(
        title: '💸 Gaji ${row.ym} Telah Ditransfer!',
        body: 'Sebesar ${formatRupiah(row.netPay)} ($ref) oleh $actor. Cek Slip Gaji Anda di Staff App.',
        targetEmail: row.employee.email,
        refId: row.key,
        dedupeKey: 'pay:${row.key}',
      ));
    }
    await refreshAllData();
  }

  // =========================================================================
  // PILAR 5: PENGATURAN PUSAT (TOKO, CABANG, GPS/SHIFT, ROLE POS, MATRIKS, KEAMANAN)
  // =========================================================================

  Future<void> saveStoreProfile({
    required String waNumber,
    required String shopHours,
    required String shopAddress,
    required String gmapsUrl,
    required String defaultDeliveryChannel,
    required int freeShippingMinOrder,
    required String bankTransferInfo,
  }) async {
    if (!isStrictOwner) throw Exception('Hanya Owner yang dapat mengubah profil toko.');
    final normChannel = OfficeStoreSettings.normalizeDeliveryChannel(defaultDeliveryChannel);
    settings = await _supa.patchStoreSettings(settings, {
      'waNumber': waNumber.trim(),
      'shopHours': shopHours.trim(),
      'shopAddress': shopAddress.trim(),
      'gmapsUrl': gmapsUrl.trim(),
      'defaultDeliveryChannel': normChannel,
      'freeShippingMinOrder': freeShippingMinOrder.clamp(0, 999999999),
      'bankTransferInfo': bankTransferInfo.trim(),
    });
    notifyListeners();
  }

  Future<void> addStoreBranch({required String code, required String name}) async {
    if (!isStrictOwner) throw Exception('Hanya Owner yang dapat menambah cabang baru.');
    await runWithActionLock('settings:addBranch', () async {
      final cleanCode = code.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '-');
      final cleanName = name.trim();
      if (cleanCode.length < 2 || cleanName.isEmpty) {
        throw Exception('Isi kode cabang (mis. cabang-2) dan nama cabang.');
      }
      if (settings.branches.any((b) => b.id == cleanCode)) {
        throw Exception('Kode cabang "$cleanCode" sudah terdaftar.');
      }
      final nextList = [
        ...settings.branches,
        OfficeBranch(id: cleanCode, name: cleanName),
      ];
      settings = await _supa.patchStoreSettings(settings, {
        'branches': nextList.map((b) => b.toMap()).toList(),
      });
      notifyListeners();
    });
  }

  Future<void> saveGpsAndShift({
    required double storeLat,
    required double storeLng,
    required int storeRadiusMeters,
    required String shift1Start,
    required String shift1End,
    required String shift2Start,
    required String shift2End,
    required int lateToleranceMinutes,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengubah GPS & Jam Shift.');
    settings = await _supa.patchStoreSettings(settings, {
      'storeLat': storeLat,
      'storeLng': storeLng,
      'storeRadiusMeters': storeRadiusMeters.clamp(15, 5000),
      'shift1Start': shift1Start.trim().isEmpty ? '07:00' : shift1Start.trim(),
      'shift1End': shift1End.trim().isEmpty ? '14:30' : shift1End.trim(),
      'shift2Start': shift2Start.trim().isEmpty ? '14:00' : shift2Start.trim(),
      'shift2End': shift2End.trim().isEmpty ? '21:30' : shift2End.trim(),
      'lateToleranceMinutes': lateToleranceMinutes.clamp(0, 120),
    });
    notifyListeners();
  }

  List<OfficeCustomRole> get effectiveCustomRoles {
    if (config.hasExplicitCustomRoles && config.customRoles.isNotEmpty) return config.customRoles;
    if (settings.hasExplicitCustomRoles && settings.customRoles.isNotEmpty) return settings.customRoles;
    return kDefaultPosRoles;
  }

  Future<void> saveCustomRole({
    int? editIndex,
    required String name,
    required List<String> tabs,
    List<String>? permissions,
  }) async {
    if (!canManageHr) throw Exception('Hanya Owner atau HR yang dapat mengubah jabatan/role.');
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw Exception('Nama bagian/role wajib diisi.');
    final cleanTabs = {'absensi', ...tabs}.toList();
    final cleanPerms = permissions != null
        ? permissions.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList()
        : defaultPosPermissionsForRoleName(cleanName);
    final updatedRole = OfficeCustomRole(
      name: cleanName,
      tabs: cleanTabs,
      permissions: cleanPerms,
    );
    final nextRoles = List<OfficeCustomRole>.from(effectiveCustomRoles);
    if (editIndex != null && editIndex >= 0 && editIndex < nextRoles.length) {
      nextRoles[editIndex] = updatedRole;
    } else {
      final dup = nextRoles.indexWhere((r) => r.name.toLowerCase() == cleanName.toLowerCase());
      if (dup >= 0) {
        nextRoles[dup] = updatedRole;
      } else {
        nextRoles.add(updatedRole);
      }
    }
    final nextCfg = OfficeConfigModel(
      overtimeRate: config.overtimeRate,
      lateDeductionRate: config.lateDeductionRate,
      menuAccess: config.menuAccess,
      customRoles: nextRoles,
      hasExplicitCustomRoles: true,
      rawData: config.rawData,
    );
    await _supa.saveOfficeConfig(nextCfg);
    // Dual-sync ke nf_settings/store_settings agar POS langsung membaca perubahan role!
    try {
      settings = await _supa.patchStoreSettings(settings, {
        'customRoles': nextRoles.map((r) => r.toMap()).toList(),
      });
    } catch (_) {}
    config = nextCfg;
    notifyListeners();
  }

  Future<void> deleteCustomRole(int index) async {
    if (!isStrictOwner) throw Exception('Hanya Owner yang dapat menghapus bagian/role.');
    if (index < 7) throw Exception('7 bagian bawaan utama tidak dapat dihapus.');
    final nextRoles = List<OfficeCustomRole>.from(effectiveCustomRoles);
    if (index >= nextRoles.length) return;
    nextRoles.removeAt(index);
    final nextCfg = OfficeConfigModel(
      overtimeRate: config.overtimeRate,
      lateDeductionRate: config.lateDeductionRate,
      menuAccess: config.menuAccess,
      customRoles: nextRoles,
      hasExplicitCustomRoles: true,
      rawData: config.rawData,
    );
    await _supa.saveOfficeConfig(nextCfg);
    // Dual-sync ke nf_settings/store_settings agar POS langsung membaca penghapusan role!
    try {
      settings = await _supa.patchStoreSettings(settings, {
        'customRoles': nextRoles.map((r) => r.toMap()).toList(),
      });
    } catch (_) {}
    config = nextCfg;
    notifyListeners();
  }

  Future<void> saveOfficeMenuAccess(Map<String, List<String>> nextMap) async {
    if (!isStrictOwner) throw Exception('Matriks hak akses menu Office khusus untuk Strict Owner.');
    final safeMap = <String, List<String>>{
      'owner': List<String>.from(kAllOfficeMenuKeys),
      'bendahara': List<String>.from(nextMap['bendahara'] ?? const []),
      'hr': List<String>.from(nextMap['hr'] ?? const []),
    };
    final nextCfg = OfficeConfigModel(
      overtimeRate: config.overtimeRate,
      lateDeductionRate: config.lateDeductionRate,
      menuAccess: safeMap,
      customRoles: config.customRoles,
      rawData: config.rawData,
    );
    await _supa.saveOfficeConfig(nextCfg);
    config = nextCfg;
    notifyListeners();
  }

  Future<void> saveOwnerSecurity({required String ownerEmail, String? newPin}) async {
    if (!isStrictOwner) throw Exception('Hanya Owner yang dapat mengubah Gmail Owner & PIN.');
    final em = ownerEmail.trim().toLowerCase();
    final pin = (newPin ?? '').trim();
    if (pin.isNotEmpty && (pin.length < 4 || pin.length > 8)) {
      throw Exception('PIN Owner harus 4 sampai 8 digit angka.');
    }
    await _supa.setOwnerSecurityRpc(ownerEmail: em, newPin: pin.isEmpty ? null : pin);
    if (em.isNotEmpty && em.contains('@')) {
      settings = await _supa.patchStoreSettings(settings, {'ownerEmail': em});
      notifyListeners();
    }
  }

  Future<void> saveGoogleMapsApiKey(String key) async {
    if (!isStrictOwner) throw Exception('Khusus Strict Owner.');
    settings = await _supa.patchStoreSettings(settings, {'googleMapsApiKey': key.trim()});
    notifyListeners();
  }

  Future<void> saveTomtomApiKey(String key) async {
    if (!isStrictOwner) throw Exception('Khusus Strict Owner.');
    settings = await _supa.patchStoreSettings(settings, {'tomtomApiKey': key.trim()});
    notifyListeners();
  }

  Future<OfficeStorageStats> fetchStorageStats() async {
    if (!isStrictOwner) throw Exception('Statistik kuota database khusus Strict Owner.');
    return _supa.fetchStorageMaintenanceStats();
  }

  Future<({int cleanedRows, int deletedFiles})> cleanupOldProofs(int months) async {
    if (!isStrictOwner) throw Exception('Pembersihan foto lama khusus Strict Owner.');
    return _supa.cleanupOldPaymentProofs(months);
  }

  Future<List<OfficeErrorLog>> fetchErrorLogs() async {
    if (!isStrictOwner) throw Exception('Log error sistem khusus Strict Owner.');
    return _supa.fetchErrorLogs(limit: 50);
  }

  OfficeEmployee? _findEmployeeByIdentity(String id, String name) {
    final eid = id.trim();
    final low = name.trim().toLowerCase();
    for (final e in employees) {
      if (eid.isNotEmpty && e.id == eid) return e;
      if (low.isNotEmpty && e.name.trim().toLowerCase() == low) return e;
    }
    return null;
  }

  String _findEmailByIdentity(String id, String name) {
    final found = _findEmployeeByIdentity(id, name);
    return found?.email ?? _findEmailByName(name);
  }

  String _findEmailByName(String name) {
    final low = name.trim().toLowerCase();
    for (final e in employees) {
      if (e.name.trim().toLowerCase() == low) return e.email;
    }
    return '';
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _fcmSub?.cancel();
    _fcmTokenRefreshSub?.cancel();
    _rtDebounce?.cancel();
    _rtChannel?.unsubscribe();
    super.dispose();
  }
}
