import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/pos_config.dart';
import '../../../../core/utils/escpos_builder.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../data/services/pos_native_bridges.dart';
import '../../../../data/services/pos_storage_service.dart';
import '../../../../data/services/pos_supabase_service.dart';
import '../../../../domain/models/pos_models.dart';

/// State utama & mesin bisnis NutriFresh POS Flutter Native:
/// - Auth Google + Mode Terminal PIN + Kunci Strict Owner
/// - RBAC 3 tingkat ketat (HPP/Modal 100% disembunyikan untuk Kasir & Kepala Toko!)
/// - Multi-cabang + Stok Minus + Durian Paket/Fleksibel/Kiloan
/// - Keranjang, Parkir Bill, 4 Mode Pembeli, Diskon, Poin, Voucher/Kode Promo
/// - 6 Metode Bayar + Antrean Offline Idempoten + Printer Thermal Bluetooth SPP
class PosViewModel extends ChangeNotifier {
  final _supa = PosSupabaseService.instance;
  final _store = PosStorageService.instance;

  // --- Auth & RBAC ---
  bool initializing = true;
  bool loading = false;
  String? authError;
  PosUserProfile? profile;
  bool isOwnerUnlocked = false;
  bool storeTerminalMode = false;
  bool isOfflineSession = false;

  // --- Data Master & Operasional ---
  String activeBranchId = PosConfig.defaultBranchId;
  PosStoreSettings settings = const PosStoreSettings();
  PosShiftState shift = const PosShiftState();
  List<PosProduct> products = const [];
  List<PosEmployee> employees = const [];
  List<PosMember> members = const [];
  List<PosReseller> resellers = const [];
  List<PosTransaction> transactions = const [];
  List<PosExpense> expenses = const [];
  int activeOnlineOrdersCount = 0;

  // --- Preferensi Kasir & Printer ---
  String viewMode = 'grid'; // 'grid' | 'list'
  String selectedCategory = 'Semua';
  String searchQuery = '';
  PosBluetoothPrinter? savedPrinter;
  bool printerConnected = false;
  bool autoPrint = true;
  bool alarmMuted = false;
  String thermalWidth = '58mm';

  // --- Keranjang & Pembeli ---
  List<PosCartItem> cart = [];
  List<PosHeldBill> heldBills = [];
  List<PosOfflineQueueEntry> offlineQueue = [];

  String buyerMode = 'reguler'; // 'reguler' | 'member' | 'karyawan' | 'reseller'
  String customerName = '';
  String customerPhone = '';
  PosMember? activeMember;
  PosEmployee? selectedBuyerEmployee;
  PosReseller? selectedBuyerReseller;
  String salesChannel = 'Offline / Toko';
  int platformFee = 0;

  String overallDiscType = 'nominal'; // 'nominal' | 'percent'
  double overallDiscInput = 0;
  int pointsToRedeem = 0;
  PosMemberVoucher? appliedVoucher;
  int prepaidDp = 0;

  // Idempotency key sesi transaksi aktif
  String _pendingTxId = '';
  String _pendingIdemSig = '';

  RealtimeChannel? _rtChannel;
  StreamSubscription<AuthState>? _authSub;
  Timer? _offlineFlushTimer;
  bool _flushingQueue = false;

  // === RBAC GETTERS (WAJIB KETAT!) ===
  bool get isAuthenticated => profile != null;
  bool get isStrictOwner => isOwnerUnlocked;
  bool get isKepalaToko => profile?.isKepalaToko == true;
  bool get canStoreMgmt => isStrictOwner || isKepalaToko;

  /// Aturan mutlak: HPP / Modal / Laba HANYA boleh dilihat oleh Strict Owner!
  bool get canSeeHpp => isStrictOwner;

  PosBranch get activeBranch => settings.branchById(activeBranchId);

  bool get hasDurianProducts =>
      products.any((p) => p.active && !p.isHiddenInternal && p.isDurian);

  // === RANKING TERLARIS ===
  Map<String, int> get productSalesRankCount {
    final map = <String, int>{};
    for (final tx in transactions) {
      if (tx.isCancelled) continue;
      for (final item in tx.items) {
        map[item.id] = (map[item.id] ?? 0) + 1;
      }
    }
    return map;
  }

  /// Daftar produk terfilter & diurutkan sesuai ranking terlaris + pencarian + kategori.
  List<PosProduct> get filteredCatalogProducts {
    final q = searchQuery.trim().toLowerCase();
    final rankMap = productSalesRankCount;

    final list = products.where((p) {
      if (!p.active || p.isHiddenInternal) return false;
      if (q.isNotEmpty) {
        final matchName = p.name.toLowerCase().contains(q);
        final matchCode = p.barcode.toLowerCase().contains(q);
        if (!matchName && !matchCode) return false;
      }
      switch (selectedCategory) {
        case 'Terlaris':
          return (rankMap[p.id] ?? 0) > 0;
        case 'Buah Lokal':
          return p.category == 'Buah Lokal';
        case 'Buah Impor':
          return p.category == 'Buah Impor';
        case 'Durian':
          return p.category == 'Durian' || p.isDurian;
        case 'Jus':
          return p.category.toLowerCase().contains('jus');
        case 'Potong':
          return p.category.toLowerCase().contains('potong');
        case 'Promo':
          return p.isObral ||
              p.name.startsWith('[OBRAL]') ||
              p.category.toLowerCase().contains('parsel');
        default:
          return true;
      }
    }).toList();

    list.sort((a, b) {
      final ca = rankMap[a.id] ?? 0;
      final cb = rankMap[b.id] ?? 0;
      if (cb != ca) return cb.compareTo(ca);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  /// Top 15 ID produk terlaris untuk badge emas `#1..#15`.
  Map<String, int> get top15Badges {
    final entries = productSalesRankCount.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <String, int>{};
    for (var i = 0; i < entries.length && i < 15; i++) {
      out[entries[i].key] = i + 1;
    }
    return out;
  }

  // === KALKULASI KERANJANG & DISKON ===
  int get cartItemCount => cart.length;
  int get cartSubtotal => cart.fold<int>(0, (s, it) => s + it.subtotal);

  int get memberDiscountAmount {
    if (buyerMode != 'member' || activeMember == null) return 0;
    if (settings.memberDiscountType == 'none' || settings.memberDiscountValue <= 0) {
      return 0;
    }
    if (settings.memberDiscountType == 'percent') {
      return roundToThousand(cartSubtotal * (settings.memberDiscountValue / 100.0));
    }
    return roundToThousand(settings.memberDiscountValue.clamp(0, cartSubtotal));
  }

  int get pointsRedeemDiscount {
    if (buyerMode != 'member' || activeMember == null || pointsToRedeem <= 0) return 0;
    final units = pointsToRedeem ~/ settings.pointsRedeemUnit;
    final raw = units * settings.pointsRedeemRp;
    final maxAllowed = (cartSubtotal * (settings.pointsMaxRedeemPercent / 100.0)).round();
    return roundToThousand(raw.clamp(0, maxAllowed).clamp(0, cartSubtotal));
  }

  int get maxRedeemablePoints {
    if (buyerMode != 'member' || activeMember == null || !settings.pointsEnabled) return 0;
    final maxRp = (cartSubtotal * (settings.pointsMaxRedeemPercent / 100.0)).floor();
    final maxUnitsByBill = settings.pointsRedeemRp > 0 ? maxRp ~/ settings.pointsRedeemRp : 0;
    final maxPtsByBill = maxUnitsByBill * settings.pointsRedeemUnit;
    final availUnits = activeMember!.points ~/ settings.pointsRedeemUnit;
    final availPts = availUnits * settings.pointsRedeemUnit;
    return availPts < maxPtsByBill ? availPts : maxPtsByBill;
  }

  int get voucherDiscountAmount {
    final v = appliedVoucher;
    if (v == null) return 0;
    if (cartSubtotal < v.minSpend) return 0;
    return roundToThousand(v.discountRp.clamp(0, cartSubtotal));
  }

  int get overallDiscountAmount {
    if (overallDiscInput <= 0 || cartSubtotal <= 0) return 0;
    if (overallDiscType == 'percent') {
      final pct = overallDiscInput.clamp(0, 100);
      return roundToThousand(cartSubtotal * (pct / 100.0));
    }
    return roundToThousand(overallDiscInput.clamp(0, cartSubtotal));
  }

  int get totalDiscountAmount =>
      memberDiscountAmount +
      pointsRedeemDiscount +
      voucherDiscountAmount +
      overallDiscountAmount;

  int get cartGrandTotal {
    final raw = (cartSubtotal - totalDiscountAmount).clamp(0, cartSubtotal);
    return roundToThousand(raw);
  }

  int get cartNetDue => (cartGrandTotal - prepaidDp).clamp(0, cartGrandTotal);

  int get estimatedPointsEarned {
    if (buyerMode != 'member' || !settings.pointsEnabled) return 0;
    final obralSum = settings.pointsExcludeObral
        ? cart.where((e) => e.isObral).fold<int>(0, (s, e) => s + e.subtotal)
        : 0;
    final eligible = (cartGrandTotal - obralSum).clamp(0, cartGrandTotal);
    return settings.pointsRpPerPoint > 0 ? eligible ~/ settings.pointsRpPerPoint : 0;
  }

  // === RINGKASAN SHIFT BERJALAN ===
  PosShiftState get liveShiftComputed {
    if (!shift.isOpen || shift.openedAt == null) return shift;
    final since = shift.openedAt!;
    var cashSales = 0;
    for (final tx in transactions) {
      if (tx.isCancelled) continue;
      if (!tx.date.isBefore(since)) {
        cashSales += tx.effectiveCashInShift;
      }
    }
    var cashExp = 0;
    var cashIn = 0;
    for (final e in expenses) {
      if (e.isVoided) continue;
      if (!e.date.isBefore(since)) {
        if (e.isCashIn) {
          cashIn += e.amount;
        } else {
          cashExp += e.amount;
        }
      }
    }
    return shift.copyWith(
      cashSales: cashSales,
      cashInManual: cashIn,
      cashExpenses: cashExp,
    );
  }

  int get liveShiftQrisSales {
    if (!shift.isOpen || shift.openedAt == null) return 0;
    return transactions
        .where((t) => !t.isCancelled && !t.date.isBefore(shift.openedAt!))
        .fold<int>(0, (s, t) => s + t.effectiveQris);
  }

  int get liveShiftTransferSales {
    if (!shift.isOpen || shift.openedAt == null) return 0;
    return transactions
        .where((t) => !t.isCancelled && !t.date.isBefore(shift.openedAt!))
        .fold<int>(0, (s, t) => s + t.effectiveTransfer);
  }

  PosDurianRecap get liveShiftDurianRecap =>
      PosDurianRecap.compute(transactions, since: shift.openedAt);

  PosDurianRecap get todayDurianRecap {
    final now = nowWib();
    final startWib = DateTime.utc(now.year, now.month, now.day)
        .subtract(const Duration(hours: 7));
    return PosDurianRecap.compute(transactions, since: startWib);
  }

  // === INISIALISASI BOOTSTRAP ===
  Future<void> bootstrap() async {
    initializing = true;
    notifyListeners();

    activeBranchId = await _store.loadActiveBranchId();
    storeTerminalMode = await _store.loadTerminalMode();
    viewMode = await _store.loadViewMode();
    savedPrinter = await _store.loadPrinter();
    printerConnected = false;
    autoPrint = await _store.loadAutoPrint();
    alarmMuted = await _store.loadAlarmMuted();
    thermalWidth = await _store.loadThermalWidth();
    cart = List<PosCartItem>.from(await _store.loadCartDraft());
    heldBills = List<PosHeldBill>.from(await _store.loadHeldBills());
    offlineQueue = List<PosOfflineQueueEntry>.from(await _store.loadOfflineQueue());
    employees = await _store.loadCachedEmployees();
    products = await _store.loadCachedInventory();
    final cachedShift = await _store.loadShiftCache();
    if (cachedShift != null) shift = cachedShift;

    await PosNotifBridge.ensureChannel();

    try {
      final user = _supa.currentUser;
      if (user != null) {
        if (storeTerminalMode) {
          final termSession = await _store.loadTerminalSession();
          if (termSession != null) {
            profile = termSession;
            isOwnerUnlocked = false;
            await refreshAllData();
          } else {
            // Muat daftar karyawan untuk layar PIN terminal
            employees = await _supa.fetchEmployees();
            await _store.saveCachedEmployees(employees);
          }
        } else {
          await _hydrateFromGoogleSession(user);
        }
      }
    } catch (_) {
      // Coba pulihkan cache offline 7 hari bila tidak ada internet
      final cached = await _store.loadCachedProfile();
      if (cached != null && products.isNotEmpty) {
        profile = PosUserProfile(
          name: cached.name,
          email: cached.email,
          role: cached.role,
          employeeId: cached.employeeId,
          isOwner: false,
          loginContext: 'offline_cache',
          branchId: activeBranchId,
        );
        isOfflineSession = true;
        isOwnerUnlocked = false;
      }
    }

    initializing = false;
    notifyListeners();
    _listenAuthChanges();
    _startOfflineQueueTimer();
  }

  void _listenAuthChanges() {
    _authSub?.cancel();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      if (data.event == AuthChangeEvent.signedIn && profile == null) {
        final user = data.session?.user ?? _supa.currentUser;
        if (user == null) return;
        loading = true;
        authError = null;
        notifyListeners();
        try {
          await _hydrateFromGoogleSession(user);
        } catch (e) {
          authError = '$e'.replaceFirst('Exception: ', '');
        } finally {
          loading = false;
          notifyListeners();
        }
      }
    });
  }

  Future<void> _hydrateFromGoogleSession(User user) async {
    final rpc = await _supa.fetchMyStaffProfileRpc();
    final isAuth = asBool(rpc['is_authenticated']);
    final isOwner = asBool(rpc['is_owner']);
    final isStaff = asBool(rpc['is_staff']);
    final empId = asStr(rpc['employee_id']);
    final status = asStr(rpc['status'], 'Aktif');
    final email = (user.email ?? '').toLowerCase();
    final avatar = asStr(user.userMetadata?['avatar_url']);

    if (!isAuth || (!isOwner && (!isStaff || status == 'Non-Aktif'))) {
      authError = 'Akun $email belum terdaftar sebagai Owner atau Staff aktif NutriFresh.';
      profile = null;
      isOwnerUnlocked = false;
      return;
    }

    final name = asStr(rpc['name'], asStr(user.userMetadata?['full_name'], email));
    final role = isOwner ? 'Owner' : asStr(rpc['role'], 'Kasir & Operasional');

    // Jika akun khusus "Perangkat Kasir" di mode terminal -> arahkan ke PIN karyawan
    if (!isOwner && name.toLowerCase().contains('perangkat kasir')) {
      storeTerminalMode = true;
      await _store.saveTerminalMode(true);
      employees = await _supa.fetchEmployees();
      await _store.saveCachedEmployees(employees);
      profile = null;
      isOwnerUnlocked = false;
      notifyListeners();
      return;
    }

    profile = PosUserProfile(
      name: name,
      email: email,
      role: role,
      employeeId: empId,
      isOwner: isOwner,
      loginContext: isOwner ? 'owner_google' : 'personal_phone',
      branchId: activeBranchId,
      avatarUrl: avatar,
    );
    isOwnerUnlocked = isOwner;
    isOfflineSession = false;
    authError = null;

    await _store.saveCachedProfile(profile!);
    await _supa.syncStaffRole(
      uid: user.id,
      email: email,
      employeeId: empId,
      role: role,
      isOwner: isOwner,
    );
    await refreshAllData();
    await _registerPushDeviceQuiet();
  }

  Future<bool> loginWithGoogle() async {
    loading = true;
    authError = null;
    notifyListeners();
    try {
      final completedNative = await _supa.signInWithGoogle();
      if (!completedNative) {
        loading = false;
        notifyListeners();
        return false;
      }
      final user = _supa.currentUser;
      if (user == null) {
        loading = false;
        notifyListeners();
        return false;
      }
      await _hydrateFromGoogleSession(user);
      loading = false;
      notifyListeners();
      return profile != null;
    } catch (e) {
      authError = '$e'.replaceFirst('Exception: ', '');
      loading = false;
      notifyListeners();
      return false;
    }
  }

  /// Login karyawan via PIN 4-6 digit (online RPC + fallback SHA-256 offline).
  Future<String?> loginWithTerminalPin({
    required PosEmployee employee,
    required String pin,
  }) async {
    if (pin.trim().length < 4) return 'PIN minimal 4 digit.';
    loading = true;
    authError = null;
    notifyListeners();
    try {
      var verified = false;
      String? failMsg;
      try {
        final res = await _supa.verifyEmployeePinRpc(
          employeeId: employee.id,
          pin: pin.trim(),
        );
        if (asBool(res['ok'])) {
          verified = true;
          await _store.saveOfflinePinHash(employee.id, pin.trim());
        } else {
          failMsg = asStr(res['reason'], asStr(res['error'], 'PIN salah.'));
        }
      } catch (_) {
        // Fallback offline hash jika koneksi terputus
        verified = await _store.verifyOfflinePinHash(employee.id, pin.trim());
        if (!verified) {
          failMsg = 'Koneksi internet tidak tersedia & PIN offline belum tersimpan.';
        }
      }

      if (!verified) {
        loading = false;
        notifyListeners();
        return failMsg ?? 'PIN tidak cocok.';
      }

      profile = PosUserProfile(
        name: employee.name,
        email: employee.email,
        role: employee.role,
        employeeId: employee.id,
        isOwner: false,
        loginContext: 'store_terminal',
        branchId: activeBranchId,
      );
      isOwnerUnlocked = false;
      storeTerminalMode = true;
      await _store.saveTerminalMode(true);
      await _store.saveTerminalSession(profile!);
      await refreshAllData();
      loading = false;
      notifyListeners();
      return null;
    } catch (e) {
      loading = false;
      notifyListeners();
      return '$e'.replaceFirst('Exception: ', '');
    }
  }

  /// Muat daftar karyawan untuk layar PIN Terminal.
  Future<void> refreshEmployeeDirectory() async {
    try {
      final list = await _supa.fetchEmployees();
      if (list.isNotEmpty) {
        employees = list;
        await _store.saveCachedEmployees(list);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Buka/kunci akses Strict Owner via PIN Owner (`nf_verify_owner_pin`).
  Future<String?> unlockOwnerWithPin(String pin) async {
    try {
      final res = await _supa.verifyOwnerPinRpc(pin);
      if (asBool(res['ok'])) {
        isOwnerUnlocked = true;
        notifyListeners();
        return null;
      }
      return asStr(res['reason'], asStr(res['error'], 'PIN Owner salah.'));
    } catch (e) {
      return 'Gagal verifikasi PIN Owner: $e';
    }
  }

  void lockOwnerAccess() {
    isOwnerUnlocked = false;
    notifyListeners();
  }

  Future<void> logout({bool fullSignOut = false}) async {
    _rtChannel?.unsubscribe();
    _rtChannel = null;
    if (storeTerminalMode && !fullSignOut) {
      await _store.clearTerminalSession();
      profile = null;
      isOwnerUnlocked = false;
      notifyListeners();
      return;
    }
    await _store.clearSensitiveSession();
    await _supa.signOut();
    profile = null;
    isOwnerUnlocked = false;
    notifyListeners();
  }

  /// Tarik semua data operasional cabang aktif dari Supabase.
  Future<void> refreshAllData({bool silent = false}) async {
    if (!silent) {
      loading = true;
      notifyListeners();
    }
    try {
      final res = await Future.wait([
        _supa.fetchStoreSettings(),
        _supa.fetchActiveShiftState(),
        _supa.fetchBranchInventory(activeBranchId),
        _supa.fetchEmployees(),
        _supa.fetchMembers(),
        _supa.fetchResellers(),
        _supa.fetchRecentTransactions(activeBranchId),
        _supa.fetchRecentExpenses(activeBranchId),
        _supa.fetchActiveOnlineOrdersCount(activeBranchId),
      ]);

      settings = res[0] as PosStoreSettings;
      shift = res[1] as PosShiftState;
      products = res[2] as List<PosProduct>;
      employees = res[3] as List<PosEmployee>;
      members = res[4] as List<PosMember>;
      resellers = res[5] as List<PosReseller>;
      transactions = res[6] as List<PosTransaction>;
      expenses = res[7] as List<PosExpense>;
      activeOnlineOrdersCount = res[8] as int;

      if (thermalWidth.isEmpty) thermalWidth = settings.thermalWidth;
      await _store.saveCachedInventory(products);
      await _store.saveCachedEmployees(employees);
      await _store.saveShiftCache(shift);

      _setupRealtimeIfNeeded();
      if (offlineQueue.isNotEmpty) {
        unawaited(flushOfflineQueue());
      }
    } catch (_) {
      // Tetap lanjut memakai data cache bila sedang offline
    }
    if (!silent) loading = false;
    notifyListeners();
  }

  void _setupRealtimeIfNeeded() {
    if (_rtChannel != null) return;
    try {
      _rtChannel = _supa.subscribePosRealtime(
        onOnlineOrderEvent: () async {
          final prev = activeOnlineOrdersCount;
          final next = await _supa.fetchActiveOnlineOrdersCount(activeBranchId);
          activeOnlineOrdersCount = next;
          if (next > prev && !alarmMuted) {
            unawaited(PosAudioBridge.playOrderChime());
          }
          notifyListeners();
        },
        onShiftOrTxEvent: () {
          unawaited(_refreshLiveShiftAndTx());
        },
      );
    } catch (_) {}
  }

  Future<void> _refreshLiveShiftAndTx() async {
    try {
      final res = await Future.wait([
        _supa.fetchActiveShiftState(),
        _supa.fetchRecentTransactions(activeBranchId, limit: 150),
        _supa.fetchRecentExpenses(activeBranchId, limit: 120),
      ]);
      shift = res[0] as PosShiftState;
      transactions = res[1] as List<PosTransaction>;
      expenses = res[2] as List<PosExpense>;
      await _store.saveShiftCache(shift);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _registerPushDeviceQuiet() async {
    if (kIsWeb || profile == null) return;
    try {
      final tok = await FirebaseMessaging.instance.getToken();
      if (tok != null && tok.isNotEmpty) {
        await _supa.registerPushToken(
          token: tok,
          email: profile!.email,
          branchId: activeBranchId,
        );
      }
    } catch (_) {}
  }

  // === GANTI CABANG AKTIF (STRICT OWNER ONLY) ===
  Future<bool> switchActiveBranch(String branchId) async {
    if (!isStrictOwner) return false;
    activeBranchId = branchId;
    await _store.saveActiveBranchId(branchId);
    await refreshAllData();
    await _registerPushDeviceQuiet();
    return true;
  }

  // === SHIFT KASIR & LACI KAS ===
  Future<void> openShift(int initialCash) async {
    final now = DateTime.now().toUtc();
    final opened = PosShiftState(
      status: 'open',
      openedAt: now,
      openedBy: profile?.name ?? 'Kasir',
      initialCash: initialCash,
      cashSales: 0,
      cashInManual: 0,
      cashExpenses: 0,
      lastClosedAt: shift.lastClosedAt,
    );
    await _supa.saveActiveShiftState(opened);
    shift = opened;
    await _store.saveShiftCache(opened);
    notifyListeners();
  }

  Future<void> addDrawerCashMovement({
    required String description,
    required int amount,
    required String category,
  }) async {
    final rec = await _supa.saveExpenseRecord(
      branchId: activeBranchId,
      cashier: profile?.name ?? 'Kasir',
      description: description,
      amount: amount,
      category: category,
    );
    expenses = [rec, ...expenses];
    notifyListeners();
  }

  Future<PosShiftLog> closeShift({
    required int actualCash,
    required int depositToOffice,
    required String note,
    required List<String> checkedChecklist,
  }) async {
    if (offlineQueue.isNotEmpty) {
      throw Exception(
        'Tutup Shift ditahan: masih ada ${offlineQueue.length} transaksi offline belum tersinkron ke server.',
      );
    }
    final live = liveShiftComputed;
    final now = DateTime.now().toUtc();
    final disc = actualCash - live.expectedCash;
    final statusStr = disc == 0 ? 'Klop' : (disc < 0 ? 'Kurang' : 'Lebih');

    final log = PosShiftLog(
      id: generatePosId('SHF'),
      openedAt: live.openedAt ?? now,
      closedAt: now,
      cashier: profile?.name ?? 'Kasir',
      initialCash: live.initialCash,
      cashSales: live.cashSales,
      cashInManual: live.cashInManual,
      cashExpenses: live.cashExpenses,
      expectedCash: live.expectedCash,
      actualCash: actualCash,
      discrepancy: disc,
      status: statusStr,
      qrisSales: liveShiftQrisSales,
      transferSales: liveShiftTransferSales,
      depositToOffice: depositToOffice,
      note: note,
      durianRecap: liveShiftDurianRecap,
      checklist: checkedChecklist,
    );

    await _supa.saveShiftClosingLog(log: log, branchId: activeBranchId);
    final closed = PosShiftState(
      status: 'closed',
      openedAt: null,
      openedBy: '',
      initialCash: live.initialCash,
      cashSales: 0,
      cashInManual: 0,
      cashExpenses: 0,
      lastClosedAt: now,
    );
    await _supa.saveActiveShiftState(closed);
    shift = closed;
    await _store.saveShiftCache(closed);
    notifyListeners();

    // Auto-cetak struk Tutup Shift bila printer BT terhubung & autoPrint aktif
    if (autoPrint && savedPrinter != null) {
      unawaited(printShiftReceipt(log).catchError((_) {}));
    }
    return log;
  }

  // === FILTER, MODE TAMPILAN & KERANJANG KASIR ===
  void setSelectedCategory(String cat) {
    selectedCategory = cat;
    notifyListeners();
  }

  void setSearchQuery(String q) {
    searchQuery = q;
    notifyListeners();
  }

  Future<void> toggleViewMode() async {
    viewMode = viewMode == 'grid' ? 'list' : 'grid';
    await _store.saveViewMode(viewMode);
    notifyListeners();
  }

  /// Cari produk berdasarkan barcode/PLU atau barcode timbangan EAN-13 (`02` / `20`-`29`).
  ({PosProduct? product, double? presetQty, int? presetNominal, String? memberQr})
      parseScanCode(String raw) {
    final code = raw.trim();
    if (code.toLowerCase().startsWith('mem-')) {
      return (product: null, presetQty: null, presetNominal: null, memberQr: code);
    }

    // Cek barcode timbangan EAN-13 (13 digit, awalan 02 atau 20..29)
    if (RegExp(r'^(02|2[0-9])\d{11}$').hasMatch(code)) {
      final plu = code.substring(2, 7);
      final val = int.tryParse(code.substring(7, 12)) ?? 0;
      final match = _findProductByBarcode(plu);
      if (match != null) {
        if (settings.scaleBarcodeMode == 'price10') {
          return (product: match, presetQty: null, presetNominal: val * 10, memberQr: null);
        }
        if (settings.scaleBarcodeMode == 'price100') {
          return (product: match, presetQty: null, presetNominal: val * 100, memberQr: null);
        }
        return (product: match, presetQty: val.toDouble(), presetNominal: null, memberQr: null);
      }
    }

    final exact = _findProductByBarcode(code);
    return (product: exact, presetQty: null, presetNominal: null, memberQr: null);
  }

  PosProduct? _findProductByBarcode(String code) {
    final clean = code.trim().toLowerCase();
    for (final p in products) {
      if (p.barcode.trim().toLowerCase() == clean && p.barcode.isNotEmpty) {
        return p;
      }
    }
    return null;
  }

  double defaultPriceForCurrentBuyer(PosProduct p) {
    if (buyerMode == 'reseller' && p.resellerPrice > 0) return p.resellerPrice;
    if (buyerMode == 'karyawan' && p.employeePrice > 0) return p.employeePrice;
    if (p.isDynamicPrice && p.price <= 0) return 50000;
    return p.price;
  }

  void upsertCartItem(PosCartItem item, {int? replaceIndex}) {
    final next = List<PosCartItem>.from(cart);
    if (replaceIndex != null && replaceIndex >= 0 && replaceIndex < next.length) {
      next[replaceIndex] = item;
    } else {
      final idx = next.indexWhere(
        (e) =>
            e.productId == item.productId &&
            !e.isCustomPrice &&
            !item.isCustomPrice &&
            e.itemNote == item.itemNote &&
            e.customNominal == 0 &&
            item.customNominal == 0,
      );
      if (idx >= 0) {
        next[idx] = next[idx].copyWith(qty: next[idx].qty + item.qty);
      } else {
        next.add(item);
      }
    }
    cart = next;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void stepCartItemQty(int index, double delta) {
    if (index < 0 || index >= cart.length) return;
    final next = List<PosCartItem>.from(cart);
    final curr = next[index];
    final nextQty = curr.qty + delta;
    if (nextQty <= 0) {
      next.removeAt(index);
    } else {
      next[index] = curr.copyWith(qty: nextQty, customNominal: 0);
    }
    cart = next;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void removeCartItem(int index) {
    if (index < 0 || index >= cart.length) return;
    final next = List<PosCartItem>.from(cart)..removeAt(index);
    cart = next;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void clearCart() {
    cart = [];
    buyerMode = 'reguler';
    customerName = '';
    customerPhone = '';
    activeMember = null;
    selectedBuyerEmployee = null;
    selectedBuyerReseller = null;
    salesChannel = 'Offline / Toko';
    platformFee = 0;
    overallDiscType = 'nominal';
    overallDiscInput = 0;
    pointsToRedeem = 0;
    appliedVoucher = null;
    prepaidDp = 0;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void _resetIdempotency() {
    _pendingTxId = '';
    _pendingIdemSig = '';
  }

  // === PARKIR / HOLD BILL ===
  Future<void> holdCurrentBill({String note = ''}) async {
    if (cart.isEmpty) return;
    final bill = PosHeldBill(
      id: generatePosId('HOLD'),
      createdAt: DateTime.now(),
      customerName: customerName.trim().isEmpty ? 'Pelanggan Umum' : customerName.trim(),
      customerPhone: customerPhone.trim(),
      buyerMode: buyerMode,
      salesChannel: salesChannel,
      items: List<PosCartItem>.from(cart),
      total: cartGrandTotal,
      note: note.trim(),
    );
    heldBills = [bill, ...heldBills];
    await _store.saveHeldBills(heldBills);
    clearCart();
  }

  Future<void> restoreHeldBill(PosHeldBill bill) async {
    cart = List<PosCartItem>.from(bill.items);
    customerName = bill.customerName == 'Pelanggan Umum' ? '' : bill.customerName;
    customerPhone = bill.customerPhone;
    buyerMode = bill.buyerMode;
    salesChannel = bill.salesChannel;
    heldBills = heldBills.where((b) => b.id != bill.id).toList();
    await _store.saveHeldBills(heldBills);
    await _store.saveCartDraft(cart);
    _resetIdempotency();
    notifyListeners();
  }

  Future<void> deleteHeldBill(String id) async {
    heldBills = heldBills.where((b) => b.id != id).toList();
    await _store.saveHeldBills(heldBills);
    notifyListeners();
  }

  // === MODE PEMBELI, DISKON, POIN & VOUCHER ===
  void setBuyerMode(String mode) {
    final prev = buyerMode;
    buyerMode = mode;
    if (mode != 'member') {
      activeMember = null;
      pointsToRedeem = 0;
      if (appliedVoucher?.source == 'member_voucher') appliedVoucher = null;
    }
    if ((prev == 'karyawan' || prev == 'reseller') &&
        mode != 'karyawan' &&
        mode != 'reseller') {
      // Kembalikan harga non-dinamis ke harga normal saat keluar dari mode Karyawan/Reseller
      cart = cart.map((item) {
        if (!item.isDynamicPrice && item.isCustomPrice) {
          return item.copyWith(price: item.normalPrice, isCustomPrice: false);
        }
        return item;
      }).toList();
      _store.saveCartDraft(cart);
    }
    notifyListeners();
  }

  void setCustomerInfo({String? name, String? phone}) {
    if (name != null) customerName = name;
    if (phone != null) customerPhone = phone;
    notifyListeners();
  }

  Future<PosMember?> lookupMember(String query) async {
    try {
      final found = await _supa.lookupPosMemberDirect(query);
      if (found != null) {
        buyerMode = 'member';
        activeMember = found;
        customerName = found.name;
        customerPhone = found.phone;
        notifyListeners();
      }
      return found;
    } catch (_) {
      // Fallback pencarian lokal di daftar member
      final clean = query.trim().toLowerCase();
      final norm = normalizePhoneId(query);
      for (final m in members) {
        if (m.phone == norm ||
            m.memberCode.toLowerCase() == clean ||
            m.name.toLowerCase().contains(clean)) {
          buyerMode = 'member';
          activeMember = m;
          customerName = m.name;
          customerPhone = m.phone;
          notifyListeners();
          return m;
        }
      }
      return null;
    }
  }

  void selectBuyerEmployee(PosEmployee? emp) {
    selectedBuyerEmployee = emp;
    if (emp != null) customerName = emp.name;
    notifyListeners();
  }

  void selectBuyerReseller(PosReseller? res) {
    selectedBuyerReseller = res;
    if (res != null) {
      customerName = res.displayLabel;
      customerPhone = res.phone;
    }
    notifyListeners();
  }

  void setSalesChannel(String ch) {
    salesChannel = ch;
    const feeChannels = {'GoFood', 'GrabFood', 'ShopeeFood', 'TikTok', 'Marketplace'};
    if (!feeChannels.contains(ch)) platformFee = 0;
    notifyListeners();
  }

  void setPlatformFee(int fee) {
    platformFee = fee.clamp(0, 100000000);
    notifyListeners();
  }

  void setOverallDiscount({required String type, required double value}) {
    overallDiscType = type;
    overallDiscInput = value
        .clamp(0.0, type == 'percent' ? 100.0 : cartSubtotal.toDouble())
        .toDouble();
    notifyListeners();
  }

  void setPointsToRedeem(int pts) {
    pointsToRedeem = pts.clamp(0, maxRedeemablePoints);
    notifyListeners();
  }

  void setAppliedVoucher(PosMemberVoucher? v) {
    appliedVoucher = v;
    notifyListeners();
  }

  Future<String?> applyPromoCode(String code) async {
    try {
      final res = await _supa.validateVoucherCode(
        code: code,
        subtotal: cartSubtotal,
        phone: customerPhone,
      );
      if (!asBool(res['ok'])) {
        return asStr(res['error'], 'Kode voucher tidak berlaku.');
      }
      appliedVoucher = PosMemberVoucher(
        id: asStr(res['id'], asStr(res['code'])),
        code: asStr(res['code']),
        title: asStr(res['title'], 'Promo Voucher'),
        discountRp: asInt(res['discount_rp']),
        minSpend: asInt(res['min_spend']),
        source: asStr(res['source'], 'promo_code'),
      );
      notifyListeners();
      return null;
    } catch (e) {
      return 'Gagal validasi voucher: $e';
    }
  }

  // === CHECKOUT ATOMIK + ANTREAN OFFLINE ===
  Future<PosTransaction> checkout({
    required String paymentMethod, // Tunai | QRIS | Split | Transfer | Debit | Piutang
    int cashReceived = 0,
    int splitCash = 0,
    int splitQris = 0,
    bool qrisVerified = false,
    String referenceNote = '',
    Uint8List? proofPhotoBytes,
    String piutangName = '',
    String piutangPhone = '',
    String piutangDueDate = '',
    String piutangNote = '',
  }) async {
    if (!shift.isOpen) {
      throw Exception('Shift kasir belum dibuka. Buka Shift Kasir terlebih dahulu!');
    }
    if (cart.isEmpty) {
      throw Exception('Keranjang belanja masih kosong.');
    }
    if (buyerMode == 'member' && normalizePhoneId(customerPhone).length < 10) {
      throw Exception('Mode Member wajib memilih/mengisi nomor WA Member minimal 10 digit.');
    }
    if (buyerMode == 'karyawan' && selectedBuyerEmployee == null) {
      throw Exception('Pilih nama Karyawan terlebih dahulu.');
    }
    if (buyerMode == 'reseller' && selectedBuyerReseller == null) {
      throw Exception('Pilih nama Reseller terlebih dahulu.');
    }

    final total = cartGrandTotal;
    final netDue = cartNetDue;

    if (paymentMethod == 'Tunai' && cashReceived < netDue) {
      throw Exception('Uang tunai kurang dari total tagihan (${formatRupiah(netDue)}).');
    }
    if (paymentMethod == 'Split' &&
        (splitCash <= 0 || splitQris <= 0 || (splitCash + splitQris) != netDue)) {
      throw Exception('Split QRIS + Tunai harus berjumlah tepat ${formatRupiah(netDue)}.');
    }
    if (paymentMethod == 'Piutang' && piutangName.trim().isEmpty) {
      throw Exception('Nama penanggung jawab Piutang wajib diisi.');
    }

    // Kunci idempotensi agar double-tap tidak menggandakan nota
    final sig = '$total|$paymentMethod|$cashReceived|$splitCash|$splitQris|${cart.map((e) => '${e.productId}:${e.qty}:${e.subtotal}').join(',')}';
    if (_pendingTxId.isEmpty || _pendingIdemSig != sig) {
      _pendingTxId = generatePosId('TRX');
      _pendingIdemSig = sig;
    }
    final txId = _pendingTxId;
    final now = DateTime.now().toUtc();
    final receiptToken = generateReceiptToken();

    // Upload foto bukti bayar jika ada
    var proofUrl = '';
    if (proofPhotoBytes != null && proofPhotoBytes.isNotEmpty) {
      try {
        proofUrl = await _supa.uploadPaymentProof(proofPhotoBytes, txId);
      } catch (_) {}
    }

    // Hitung pengurangan stok (termasuk bahan resep jus otomatis bila stok jus < qty!)
    final deductions = <Map<String, dynamic>>[];
    final txItemsJson = <Map<String, dynamic>>[];
    var totalCost = 0.0;

    for (final item in cart) {
      final prod = firstOrNullOf(products.where((p) => p.id == item.productId));
      final isFreshJuice = prod != null &&
          prod.isMadeToOrderJuice &&
          prod.stock < item.qty &&
          item.juiceRecipe.isNotEmpty;

      txItemsJson.add(item.toTxItemJson(skipStockDeduction: isFreshJuice));
      totalCost += item.totalLineCost;

      if (isFreshJuice) {
        for (final ing in item.juiceRecipe) {
          deductions.add({
            'product_id': ing.id,
            'delta_qty': -(ing.qty * item.qty).round(),
            'reason': 'Bahan Jus Otomatis ($txId)',
          });
        }
      } else {
        deductions.add({
          'product_id': item.productId,
          'delta_qty': -item.qty.round(),
          'reason': 'Penjualan Kasir ($txId)',
        });
      }
    }

    final finalCustName = paymentMethod == 'Piutang'
        ? piutangName.trim()
        : (customerName.trim().isEmpty ? 'Pelanggan Umum' : customerName.trim());
    final finalCustPhone = normalizePhoneId(
      paymentMethod == 'Piutang' && piutangPhone.trim().isNotEmpty
          ? piutangPhone
          : customerPhone,
    );
    final change = paymentMethod == 'Tunai' ? (cashReceived - netDue).clamp(0, 999999999) : 0;
    final earnedPts = estimatedPointsEarned;
    final ptsBefore = activeMember?.points ?? 0;
    final ptsAfter = (ptsBefore - pointsToRedeem + earnedPts).clamp(0, 999999999);
    final grossProfit = total - totalCost.round() - platformFee;

    final txPayload = <String, dynamic>{
      'id': txId,
      'date': now.toIso8601String(),
      'branchId': activeBranchId,
      'cashier': profile?.name ?? 'Kasir',
      'salesChannel': salesChannel,
      'platformFee': platformFee,
      'paymentMethod': paymentMethod,
      'buyerMode': buyerMode,
      if (buyerMode == 'karyawan' && selectedBuyerEmployee != null)
        'buyerRefId': selectedBuyerEmployee!.id,
      if (buyerMode == 'reseller' && selectedBuyerReseller != null)
        'buyerRefId': selectedBuyerReseller!.id,
      'customerName': finalCustName,
      'customerPhone': finalCustPhone,
      'receiptToken': receiptToken,
      'referenceNote': referenceNote.trim(),
      'paymentProofImg': proofUrl,
      'items': txItemsJson,
      'subtotalItems': cartSubtotal,
      'memberDiscount': memberDiscountAmount,
      'pointsRedeemed': pointsToRedeem,
      'pointsRedeemDiscount': pointsRedeemDiscount,
      'pointsEarned': earnedPts,
      'pointsBefore': ptsBefore,
      'pointsAfter': ptsAfter,
      if (appliedVoucher != null) ...{
        'voucherId': appliedVoucher!.id,
        'voucherCode': appliedVoucher!.code,
        'voucherTitle': appliedVoucher!.title,
        'voucherDiscount': voucherDiscountAmount,
      },
      'overallDiscount': overallDiscountAmount,
      'totalDiscount': totalDiscountAmount,
      'total': total,
      'totalCost': totalCost.round(),
      'grossProfit': grossProfit,
      'prepaidDp': prepaidDp,
      'remainingDue': netDue,
      'cash': paymentMethod == 'Tunai' ? cashReceived : (paymentMethod == 'Split' ? splitCash : 0),
      'change': change,
      if (paymentMethod == 'Split')
        'splitPayments': {'cash': splitCash, 'qris': splitQris, 'transfer': 0},
      'qrisVerified': (paymentMethod == 'QRIS' || paymentMethod == 'Split') ? qrisVerified : false,
      if (paymentMethod == 'Piutang') ...{
        'piutangStatus': 'belum_lunas',
        'piutangDueDate': piutangDueDate,
        'piutangNote': piutangNote.trim().isEmpty ? 'Bayar menyusul' : piutangNote.trim(),
      },
      'status': 'success',
    };

    final memberPayload = (buyerMode == 'member' && finalCustPhone.length >= 10)
        ? <String, dynamic>{
            'memberPhone': finalCustPhone,
            'memberName': finalCustName,
            'pointsRedeemed': pointsToRedeem,
            'voucherId': appliedVoucher?.source == 'member_voucher'
                ? appliedVoucher!.id
                : '',
            'pointsEarned': earnedPts,
          }
        : null;

    final resellerId = (buyerMode == 'reseller' && selectedBuyerReseller != null)
        ? selectedBuyerReseller!.id
        : '';

    final piutangBridge = paymentMethod == 'Piutang'
        ? <String, dynamic>{
            'txId': txId,
            'customerName': finalCustName,
            'customerPhone': finalCustPhone,
            'amount': netDue,
            'dueDate': piutangDueDate,
            'note': piutangNote.trim().isEmpty ? 'Bayar menyusul' : piutangNote.trim(),
            'staffName': profile?.name ?? 'Kasir',
          }
        : null;

    var offlineSaved = false;
    try {
      final res = await _supa.commitPosTransaction(
        txPayload: txPayload,
        deductions: deductions,
        branchId: activeBranchId,
        memberPayload: memberPayload,
        resellerId: resellerId,
      );
      final pts = res['points'];
      if (pts is Map) {
        txPayload['pointsBefore'] = asInt(pts['pointsBefore'], ptsBefore);
        txPayload['pointsAfter'] = asInt(pts['pointsAfter'], ptsAfter);
      }
      if (piutangBridge != null) {
        await _supa.bridgePiutangToOffice(
          txId: txId,
          customerName: finalCustName,
          customerPhone: finalCustPhone,
          amount: netDue,
          dueDate: piutangDueDate,
          note: asStr(piutangBridge['note']),
          staffName: profile?.name ?? 'Kasir',
          branchId: activeBranchId,
        );
      }
      if (buyerMode == 'reguler' && finalCustPhone.length >= 10) {
        unawaited(_supa.upsertRegularGuestContact(
          name: finalCustName,
          phone: finalCustPhone,
        ));
      }
    } catch (_) {
      // Fallback ke Antrean Offline agar kasir tetap lancar!
      offlineSaved = true;
      final entry = PosOfflineQueueEntry(
        txId: txId,
        branchId: activeBranchId,
        createdAt: now,
        txPayload: txPayload,
        deductions: deductions,
        memberPayload: memberPayload,
        resellerId: resellerId,
        piutangBridge: piutangBridge,
      );
      offlineQueue = [...offlineQueue, entry];
      await _store.saveOfflineQueue(offlineQueue);
    }

    // Potong stok lokal seketika (mempertahankan stok minus!)
    final dedMap = <String, double>{};
    for (final d in deductions) {
      final pid = asStr(d['product_id']);
      dedMap[pid] = (dedMap[pid] ?? 0) + asDouble(d['delta_qty']);
    }
    products = products.map((p) {
      final delta = dedMap[p.id];
      if (delta == null) return p;
      return p.copyWith(stock: p.stock + delta);
    }).toList();
    await _store.saveCachedInventory(products);

    final builtTx = PosTransaction.fromRow({
      ...txPayload,
      'id': txId,
    });
    final finalTx = offlineSaved
        ? PosTransaction(
            id: builtTx.id,
            date: builtTx.date,
            cashier: builtTx.cashier,
            salesChannel: builtTx.salesChannel,
            paymentMethod: builtTx.paymentMethod,
            customerName: builtTx.customerName,
            customerPhone: builtTx.customerPhone,
            buyerMode: builtTx.buyerMode,
            items: builtTx.items,
            subtotalItems: builtTx.subtotalItems,
            total: builtTx.total,
            totalCost: builtTx.totalCost,
            grossProfit: builtTx.grossProfit,
            status: builtTx.status,
            branchId: builtTx.branchId,
            receiptToken: builtTx.receiptToken,
            platformFee: builtTx.platformFee,
            memberDiscount: builtTx.memberDiscount,
            overallDiscount: builtTx.overallDiscount,
            voucherCode: builtTx.voucherCode,
            voucherTitle: builtTx.voucherTitle,
            voucherDiscount: builtTx.voucherDiscount,
            pointsRedeemed: builtTx.pointsRedeemed,
            pointsRedeemDiscount: builtTx.pointsRedeemDiscount,
            pointsEarned: builtTx.pointsEarned,
            pointsBefore: builtTx.pointsBefore,
            pointsAfter: builtTx.pointsAfter,
            prepaidDp: builtTx.prepaidDp,
            remainingDue: builtTx.remainingDue,
            cash: builtTx.cash,
            change: builtTx.change,
            splitCash: builtTx.splitCash,
            splitQris: builtTx.splitQris,
            splitTransfer: builtTx.splitTransfer,
            qrisVerified: builtTx.qrisVerified,
            piutangStatus: builtTx.piutangStatus,
            piutangDueDate: builtTx.piutangDueDate,
            referenceNote: builtTx.referenceNote,
            paymentProofImg: builtTx.paymentProofImg,
            isOfflinePending: true,
          )
        : builtTx;

    transactions = [finalTx, ...transactions];
    clearCart();
    if (!alarmMuted) unawaited(PosAudioBridge.playSuccessBeep());
    if (autoPrint && savedPrinter != null) {
      unawaited(printSalesReceipt(finalTx).catchError((_) {}));
    }
    notifyListeners();
    return finalTx;
  }

  /// Flush antrean transaksi offline ke server secara idempoten.
  Future<int> flushOfflineQueue() async {
    if (_flushingQueue || offlineQueue.isEmpty) return 0;
    _flushingQueue = true;
    var synced = 0;
    final remaining = <PosOfflineQueueEntry>[];
    try {
      for (final item in offlineQueue) {
        try {
          await _supa.commitPosTransaction(
            txPayload: item.txPayload,
            deductions: item.deductions,
            branchId: item.branchId,
            memberPayload: item.memberPayload,
            resellerId: item.resellerId,
          );
          if (item.piutangBridge != null) {
            final pb = item.piutangBridge!;
            await _supa.bridgePiutangToOffice(
              txId: asStr(pb['txId']),
              customerName: asStr(pb['customerName']),
              customerPhone: asStr(pb['customerPhone']),
              amount: asInt(pb['amount']),
              dueDate: asStr(pb['dueDate']),
              note: asStr(pb['note']),
              staffName: asStr(pb['staffName']),
              branchId: item.branchId,
            );
          }
          synced++;
        } catch (_) {
          remaining.add(item.incrementRetry());
        }
      }
      offlineQueue = remaining;
      await _store.saveOfflineQueue(offlineQueue);
      if (synced > 0) {
        unawaited(_refreshLiveShiftAndTx());
      }
      notifyListeners();
    } finally {
      _flushingQueue = false;
    }
    return synced;
  }

  void _startOfflineQueueTimer() {
    _offlineFlushTimer?.cancel();
    _offlineFlushTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (offlineQueue.isNotEmpty && profile != null) {
        unawaited(flushOfflineQueue());
      }
    });
  }

  // === PRINTER THERMAL BLUETOOTH SPP ===
  /// Uji koneksi Bluetooth RFCOMM sungguhan terlebih dahulu; hanya simpan & tandai Terhubung jika merespons.
  Future<void> connectAndSavePrinter(PosBluetoothPrinter dev) async {
    try {
      await PosPrinterBridge.testConnection(dev.address);
      savedPrinter = dev;
      printerConnected = true;
      await _store.savePrinter(dev);
      notifyListeners();
    } catch (_) {
      if (savedPrinter?.address == dev.address) {
        printerConnected = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> verifySavedPrinter() async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Belum ada printer Bluetooth yang tersimpan.');
    }
    try {
      await PosPrinterBridge.testConnection(p.address);
      printerConnected = true;
      notifyListeners();
    } catch (_) {
      printerConnected = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> selectPrinter(PosBluetoothPrinter? p) async {
    savedPrinter = p;
    printerConnected = false;
    await _store.savePrinter(p);
    notifyListeners();
  }

  Future<void> setAutoPrint(bool v) async {
    autoPrint = v;
    await _store.saveAutoPrint(v);
    notifyListeners();
  }

  Future<void> setAlarmMuted(bool v) async {
    alarmMuted = v;
    await _store.saveAlarmMuted(v);
    notifyListeners();
  }

  Future<void> setThermalWidth(String w) async {
    thermalWidth = w == '80mm' ? '80mm' : '58mm';
    await _store.saveThermalWidth(thermalWidth);
    notifyListeners();
  }

  PosStoreSettings get _effectivePrintSettings => PosStoreSettings(
        storeName: settings.storeName,
        storeAddress: settings.storeAddress,
        waNumber: settings.waNumber,
        receiptHeaderSub: settings.receiptHeaderSub,
        receiptFooterText: settings.receiptFooterText,
        thermalWidth: thermalWidth,
        scaleBarcodeMode: settings.scaleBarcodeMode,
        qrisActiveBank: settings.qrisActiveBank,
        qrisMandiriPayload: settings.qrisMandiriPayload,
        qrisBriPayload: settings.qrisBriPayload,
        bankTransferInfo: settings.bankTransferInfo,
        branches: settings.branches,
      );

  Future<void> printSalesReceipt(PosTransaction tx) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Printer Bluetooth belum dipilih. Ketuk ikon printer di atas.');
    }
    final br = activeBranch;
    final bytes = EscPosBuilder.buildSalesReceipt(
      tx: tx,
      settings: _effectivePrintSettings,
      branchName: br.name,
      branchAddress: br.address.isNotEmpty ? br.address : settings.storeAddress,
      branchWa: br.waNumber.isNotEmpty ? br.waNumber : settings.waNumber,
    );
    try {
      await PosPrinterBridge.printBytes(address: p.address, bytes: bytes);
      if (!printerConnected) {
        printerConnected = true;
        notifyListeners();
      }
    } catch (_) {
      if (printerConnected) {
        printerConnected = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> printShiftReceipt(PosShiftLog log) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Printer Bluetooth belum dipilih.');
    }
    final bytes = EscPosBuilder.buildShiftClosingReceipt(
      log: log,
      settings: _effectivePrintSettings,
      branchName: activeBranch.name,
    );
    try {
      await PosPrinterBridge.printBytes(address: p.address, bytes: bytes);
      if (!printerConnected) {
        printerConnected = true;
        notifyListeners();
      }
    } catch (_) {
      if (printerConnected) {
        printerConnected = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> printTestReceipt() async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Pilih printer Bluetooth terlebih dahulu.');
    }
    final bytes = EscPosBuilder.buildTestPrint(
      printerName: p.name,
      thermalWidth: thermalWidth,
      storeName: settings.storeName,
    );
    try {
      await PosPrinterBridge.printBytes(address: p.address, bytes: bytes);
      if (!printerConnected) {
        printerConnected = true;
        notifyListeners();
      }
    } catch (_) {
      if (printerConnected) {
        printerConnected = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _offlineFlushTimer?.cancel();
    _rtChannel?.unsubscribe();
    super.dispose();
  }
}
