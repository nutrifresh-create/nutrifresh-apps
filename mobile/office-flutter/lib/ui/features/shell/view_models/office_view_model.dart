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

  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _rtChannel;
  Timer? _rtDebounce;
  StreamSubscription<RemoteMessage>? _fcmSub;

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
  bool get canManageFinance =>
      isStrictOwner ||
      effectiveRole == 'bendahara' ||
      (profile?.hasBendahara == true && ownerRolePreview == null);
  bool get canManageHr =>
      isStrictOwner ||
      effectiveRole == 'hr' ||
      (profile?.hasHr == true && ownerRolePreview == null);
  bool get canExportExcel => canAccessMenu('export_excel');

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

  /// Perbandingan performa cabang (Fix Bug Web #1: menampilkan omset bulanan cabang yg akurat!).
  List<({OfficeBranch branch, int activeSkuCount, int monthOmset, int monthNetProfit})>
      get branchComparisonRows {
    final out = <({OfficeBranch branch, int activeSkuCount, int monthOmset, int monthNetProfit})>[];
    for (final b in allBranches) {
      final skuCount = branchInventory
          .where((bi) => bi.branchId == b.id && bi.active && bi.stock > 0)
          .length;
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
        activeSkuCount: skuCount > 0 ? skuCount : posInventory.where((p) => p.active && p.stock > 0).length,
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
        items.add(OfficeApprovalQueueItem(
          kind: 'payroll',
          refId: p.id,
          title: 'Gaji ${p.empName} (${formatYearMonthId(p.ym, short: true)})',
          subtitle: 'Diajukan oleh ${p.submittedBy.isNotEmpty ? p.submittedBy : 'HR'}',
          amount: p.netPay > 0 ? p.netPay : (p.baseSalary + p.allowance),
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

  int get pendingHrCount => hrRequests.where((r) => r.isPending).length;
  int get pendingPayrollCount => payroll.where((p) => p.isPendingBendahara).length;
  int get pendingTransferCount => stockTransfers.where((t) => t.isPending).length;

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
      final ownerConfigured = prof['owner_configured'] != false;
      final isOwner = prof['is_owner'] == true || (!ownerConfigured && isAuth);
      final status = asStr(prof['status'], 'Aktif');
      final roleStr = asStr(prof['role'], isOwner ? 'Owner' : '');
      final roles = resolveOfficeRolesFromText(roleStr, isOwnerFlag: isOwner);

      if (!isAuth || status.toLowerCase() == 'non-aktif' || roles.isEmpty) {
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
      authError = 'Gagal verifikasi akun Office: ${'$e'.replaceFirst('Exception: ', '')}';
    } finally {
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
    branchInventory = const [];
    stockTransfers = const [];
    serverCash = const OfficeCashSummary();
    _rtChannel?.unsubscribe();
    _rtChannel = null;
  }

  Future<void> refreshAllData() async {
    if (profile == null) return;
    loadingData = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        _supa.fetchStoreSettings(),
        _supa.fetchOfficeConfig(),
        _supa.fetchServerCashSummary(branchFilter),
        _supa.fetchCashbook(activeMonth),
        _supa.fetchDebts(),
        _supa.fetchAssets(),
        _supa.fetchHrRequests(),
        _supa.fetchPayroll(),
        _supa.fetchLoans(),
        _supa.fetchEmployees(),
        _supa.fetchAttendance(),
        _supa.fetchSchedules(),
        _supa.fetchAnnouncements(),
        _supa.fetchLeaveQuotas(),
        _supa.fetchDzikir(),
        _supa.fetchPosTransactionsForMonth(activeMonth),
        _supa.fetchPosWasteForMonth(activeMonth),
        _supa.fetchPosExpensesForMonth(activeMonth),
        _supa.fetchPosInventory(),
        _supa.fetchBranchInventory(),
        _supa.fetchStockTransfers(),
      ]);

      settings = results[0] as OfficeStoreSettings;
      config = results[1] as OfficeConfigModel;
      serverCash = results[2] as OfficeCashSummary;
      cashbook = results[3] as List<OfficeCashbookEntry>;
      debts = results[4] as List<OfficeDebt>;
      assets = results[5] as List<OfficeAsset>;
      hrRequests = results[6] as List<OfficeHrRequest>;
      payroll = results[7] as List<OfficePayrollEntry>;
      loans = results[8] as List<OfficeLoan>;
      employees = results[9] as List<OfficeEmployee>;
      attendance = results[10] as List<OfficeAttendance>;
      schedules = results[11] as List<OfficeSchedule>;
      announcements = results[12] as List<OfficeAnnouncement>;
      leaveQuotas = results[13] as List<OfficeLeaveQuota>;
      dzikir = results[14] as List<OfficeDzikir>;
      posTransactions = results[15] as List<OfficePosTx>;
      posWasteLogs = results[16] as List<OfficePosWaste>;
      posExpenses = results[17] as List<OfficePosExpense>;
      posInventory = results[18] as List<OfficePosProduct>;
      branchInventory = results[19] as List<OfficeBranchStock>;
      stockTransfers = results[20] as List<OfficeStockTransfer>;
    } finally {
      loadingData = false;
      notifyListeners();
    }
  }

  void _startRealtime() {
    _rtChannel?.unsubscribe();
    _rtChannel = _supa.subscribeOfficeChanges(() {
      _rtDebounce?.cancel();
      _rtDebounce = Timer(const Duration(milliseconds: 1200), () {
        if (profile != null && !loadingData) {
          unawaited(refreshAllData());
        }
      });
    });
  }

  Future<void> _registerPushQuiet() async {
    if (kIsWeb || profile == null) return;
    try {
      await OfficeNotifBridge.ensureChannel();
      _fcmSub ??= FirebaseMessaging.onMessage.listen((msg) {
        unawaited(refreshAllData());
        final title = msg.notification?.title ?? asStr(msg.data['title']);
        final body = msg.notification?.body ?? asStr(msg.data['body']);
        if (title.isNotEmpty || body.isNotEmpty) {
          unawaited(OfficeNotifBridge.showLocal(
            title: title.isNotEmpty ? title : 'NutriFresh Office',
            body: body.isNotEmpty ? body : 'Ada pembaruan data Office.',
            refId: asStr(msg.data['ref_id']),
            eventType: asStr(msg.data['event_type'], 'office'),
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
    serverCash = await _supa.fetchServerCashSummary(branchFilter);
    notifyListeners();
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

    // Auto-void entri Buku Kas pembelian aset terkait agar saldo kas utama kembali normal!
    for (final cb in cashbook) {
      if (!cb.isVoided &&
          ((asset.cashbookId.isNotEmpty && cb.id == asset.cashbookId) || cb.assetId == asset.id)) {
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
          updatedBy: profile?.name ?? 'Owner',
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

  /// Eksekusi 1-ketuk dari Antrean ACC & Transfer Bendahara (Payroll / Kasbon / Pinjaman).
  Future<void> approveAndDisburseQueueItem(OfficeApprovalQueueItem item) async {
    if (!canManageFinance) {
      throw Exception('Hanya Owner atau Bendahara yang dapat menyetujui pencairan dana.');
    }
    final actor = profile?.name ?? 'Bendahara';
    final ref = 'TF-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    final empEmail = _findEmailByName(item.empName);

    if (item.kind == 'payroll') {
      final p = payroll.where((e) => e.id == item.refId).toList();
      if (p.isEmpty) return;
      final row = p.first;
      final updated = OfficePayrollEntry(
        id: row.id,
        branchId: row.branchId,
        ym: row.ym,
        empName: row.empName,
        baseSalary: row.baseSalary,
        allowance: row.allowance,
        isPaid: true,
        paymentStatus: 'Dibayar',
        submittedBy: row.submittedBy,
        paidBy: actor,
        transferRef: ref,
        netPay: item.amount,
        kasbonDeducted: row.kasbonDeducted,
        employeeId: row.employeeId,
        rawData: {
          ...row.rawData,
          'paidAt': DateTime.now().toUtc().toIso8601String(),
        },
      );
      await _supa.upsertPayrollEntry(updated);

      final safeKey = '${row.ym}-${row.empName.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}';
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: 'PAY-$safeKey',
        branchId: row.branchId,
        date: todayStrWib(),
        kind: 'BEBAN_PERUSAHAAN',
        category: 'Payroll & Gaji',
        note: 'Transfer Gaji ${row.empName} (${row.ym}) • Ref $ref',
        amount: item.amount,
        entryGroup: 'OPERASIONAL',
        updatedBy: actor,
      ));
      if (row.kasbonDeducted > 0) {
        await _supa.upsertCashbookEntry(OfficeCashbookEntry(
          id: 'PAYK-$safeKey-A',
          branchId: row.branchId,
          date: todayStrWib(),
          kind: 'BEBAN_PERUSAHAAN',
          category: 'Payroll & Gaji (Potongan Kasbon)',
          note: 'Beban gaji kotor (potong kasbon) ${row.empName} (${row.ym})',
          amount: row.kasbonDeducted,
          entryGroup: 'OPERASIONAL',
          updatedBy: actor,
        ));
        await _supa.upsertCashbookEntry(OfficeCashbookEntry(
          id: 'PAYK-$safeKey-B',
          branchId: row.branchId,
          date: todayStrWib(),
          kind: 'PELUNASAN_PIUTANG',
          category: 'Pelunasan Kasbon via Gaji',
          note: 'Pelunasan kasbon ${row.empName} (${row.ym})',
          amount: row.kasbonDeducted,
          entryGroup: 'PELUNASAN_PIUTANG',
          updatedBy: actor,
        ));
      }
      unawaited(_supa.sendStaffPushNotice(
        title: '💸 Gaji ${formatYearMonthId(row.ym, short: true)} Telah Ditransfer!',
        body: 'Gaji bersih ${formatRupiah(item.amount)} telah dicairkan oleh $actor (Ref: $ref).',
        targetEmail: empEmail,
        refId: row.id,
      ));
    } else if (item.kind == 'kasbon') {
      final found = hrRequests.where((r) => r.id == item.refId).toList();
      if (found.isEmpty) return;
      final req = found.first;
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
        rawData: req.rawData,
      ));
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: 'KSB-${req.id}',
        branchId: req.branchId,
        date: todayStrWib(),
        kind: 'PIUTANG_KARYAWAN',
        category: 'Kasbon Karyawan',
        note: 'Transfer Kasbon ${req.empName} • Ref $ref',
        amount: req.cashAmount,
        entryGroup: 'PIUTANG_KARYAWAN',
        updatedBy: actor,
      ));
      unawaited(_supa.sendStaffPushNotice(
        title: '💸 Kasbon Telah Ditransfer!',
        body: 'Kasbon sebesar ${formatRupiah(req.cashAmount)} telah dicairkan oleh $actor.',
        targetEmail: empEmail,
        refId: req.id,
      ));
    } else if (item.kind == 'loan') {
      final found = loans.where((l) => l.id == item.refId).toList();
      if (found.isEmpty) return;
      final loan = found.first;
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
        rawData: loan.rawData,
      ));
      await _supa.upsertCashbookEntry(OfficeCashbookEntry(
        id: 'LND-${loan.id}',
        branchId: loan.branchId,
        date: todayStrWib(),
        kind: 'PIUTANG_KARYAWAN',
        category: 'Pinjaman Karyawan',
        note: 'Pencairan Pinjaman ${loan.employeeName} • Ref $ref',
        amount: loan.totalAmount,
        entryGroup: 'PIUTANG_KARYAWAN',
        updatedBy: actor,
      ));
      unawaited(_supa.sendStaffPushNotice(
        title: '💸 Pinjaman Karyawan Dicairkan!',
        body: 'Pinjaman sebesar ${formatRupiah(loan.totalAmount)} telah ditransfer oleh $actor.',
        targetEmail: empEmail,
        refId: loan.id,
      ));
    }

    await refreshAllData();
  }

  /// Backup penuh JSON database Supabase (khusus Strict Owner) -> simpan ke `Download/NutriFresh/`.
  Future<({NfDownloadedFile file, Uint8List bytes})> downloadFullBackupJson() async {
    if (!isStrictOwner) {
      throw Exception('Backup database penuh hanya dapat dilakukan oleh Strict Owner.');
    }
    final jsonStr = await _supa.exportFullBackupJson();
    final bytes = Uint8List.fromList(utf8.encode(jsonStr));
    final file = await nfDownloadDocumentBytes(
      bytes,
      fileName: 'NutriFresh_FullBackup_${todayStrWib()}.json',
      mimeType: 'application/json',
    );
    lastBackupAt = DateTime.now();
    await _store.saveLastBackupAt(lastBackupAt!);
    notifyListeners();
    return (file: file, bytes: bytes);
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
    _rtDebounce?.cancel();
    _rtChannel?.unsubscribe();
    super.dispose();
  }
}
