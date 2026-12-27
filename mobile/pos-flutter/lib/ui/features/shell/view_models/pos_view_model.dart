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

part 'pos_view_model_ops.dart';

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
  DateTime? lastBackupAt;

  /// Pengingat Backup 7 Hari untuk Owner (selaras Web POS).
  bool get needsBackupReminder =>
      isStrictOwner &&
      (lastBackupAt == null || DateTime.now().difference(lastBackupAt!).inDays >= 7);

  int get daysSinceLastBackup =>
      lastBackupAt == null ? -1 : DateTime.now().difference(lastBackupAt!).inDays;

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
  List<PosOnlineOrder> onlineOrders = [];
  List<PosParcelOrder> parcelOrders = [];
  int activeOnlineOrdersCount = 0;

  // --- Data Operasional & Laporan Gelombang 4 ---
  List<PosPurchase> purchases = const [];
  List<PosPurchase> get pendingOwnerPurchases =>
      purchases.where((p) => p.isPendingOwner).toList();
  int get pendingOwnerPurchasesCount => pendingOwnerPurchases.length;
  List<PosWasteLog> wasteLogs = const [];
  List<PosSupplyUsage> supplyUsages = const [];
  List<PosShiftLog> shiftLogs = const [];
  List<PosStockTransfer> stockTransfers = const [];
  List<PosSupplier> suppliers = const [];
  List<PosCfdSession> cfdSessions = const [];
  List<PosDurianHold> durianHolds = const [];
  List<PosAuditLog> auditLogs = const [];

  // --- Data Kelola Gelombang 5 ---
  List<PosPromoCode> promoCodes = const [];
  List<PosPointReward> pointRewards = const [];
  List<PosWaBroadcastItem> waQueue = const [];

  // --- Link Order Online / PO Parsel yang sedang ditimbang atau dilunasi di Kasir ---
  PosOnlineOrder? activeLinkedOnlineOrder;
  PosParcelOrder? activeLinkedParcelOrder;
  bool isSettlingLinkedOrder = false;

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
  List<PosPendingParcelTask> pendingUnrecordedParcels = [];

  Future<void> dismissPendingParcelTask(String taskId) async {
    pendingUnrecordedParcels =
        pendingUnrecordedParcels.where((t) => t.id != taskId).toList();
    await _store.savePendingParcels(pendingUnrecordedParcels);
    notifyListeners();
  }

  // Snapshot Undo Keranjang Kasir (agar kasir bisa batal hapus 1-ketuk!)
  List<PosCartItem>? _lastDeletedCartSnapshot;
  String _lastDeletedCartLabel = '';
  Timer? _undoCartTimer;

  bool get canUndoCart =>
      _lastDeletedCartSnapshot != null && _lastDeletedCartSnapshot!.isNotEmpty;
  String get undoCartLabel => _lastDeletedCartLabel;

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

  // Idempotency key & anti double-submit lock sesi transaksi aktif
  String _pendingTxId = '';
  String _pendingIdemSig = '';
  bool _checkoutInFlight = false;

  RealtimeChannel? _rtChannel;
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<RemoteMessage>? _fcmMsgSub;
  StreamSubscription<String>? _fcmTokenSub;
  Timer? _offlineFlushTimer;
  bool _flushingQueue = false;

  void _notify() => notifyListeners();

  List<PosCustomRole> customRoles = const [];

  // === RBAC GETTERS (MATRIKS 11 IZIN GRANULAR + MODE HP TANPA KASIR) ===
  bool get isAuthenticated => profile != null;
  bool get isStrictOwner => isOwnerUnlocked;
  bool get isKepalaToko => profile?.isKepalaToko == true;

  PosCustomRole? get activeCustomRole {
    final rawRole = (profile?.role ?? '').trim().toLowerCase();
    if (rawRole.isEmpty || customRoles.isEmpty) return null;
    for (final r in customRoles) {
      if (r.name.trim().toLowerCase() == rawRole) return r;
    }
    for (final r in customRoles) {
      final rn = r.name.trim().toLowerCase();
      if (rn.contains(rawRole) || rawRole.contains(rn)) return r;
    }
    return null;
  }

  /// Apakah jabatan saat ini diizinkan membuka tab utama POS (`kasir` | `pesanan` | `stok` | `laporan` | `pengaturan`).
  bool canAccessTab(String tabKey) {
    if (isStrictOwner) return true;
    final role = activeCustomRole;
    if (role == null || role.tabs.isEmpty) return true;
    return role.allowsTab(tabKey);
  }

  /// Apakah jabatan saat ini memiliki izin aksi rinci tertentu (diatur dari Office -> Pengaturan -> Jabatan & Akses).
  bool hasPosPermission(String permKey) {
    if (isStrictOwner) return true;
    final role = activeCustomRole;
    if (role != null) return role.allowsPermission(permKey);
    final fallback = defaultPosPermissionsForRoleName(profile?.role ?? '');
    return fallback.contains(permKey);
  }

  /// Apakah jabatan ini boleh membuka Tab Kasir & Shift saat login di layar HP (Mobile).
  /// Di PC/Desktop/Tablet tetap normal; di HP default MATI untuk staf Kasir agar tidak mengganggu PC Kasir!
  bool get canUseKasirOnPhone => hasPosPermission('kasir_on_phone');
  bool get canEditPrice => hasPosPermission('edit_price');
  bool get canManageObral => hasPosPermission('manage_obral');
  bool get canManageProducts => hasPosPermission('manage_products');
  bool get canInputOpeningStock => hasPosPermission('opening_stock');
  bool get canStockOpnameWaste => hasPosPermission('stock_opname_waste');
  bool get canVoidReturn => hasPosPermission('void_return');
  bool get canManualDiscountCart => hasPosPermission('manual_discount_cart');
  bool get canManageCrm => hasPosPermission('manage_crm');
  bool get canManageStoreSettings => hasPosPermission('manage_store_settings');
  bool get canExportReports => hasPosPermission('export_reports');

  /// Kompatibilitas mundur bagi layar pengelola umum (`PosKelolaTabView`, dsb.).
  bool get canStoreMgmt =>
      isStrictOwner ||
      canManageProducts ||
      canManageStoreSettings ||
      canManageCrm;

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

    final parentKeysPresent = <String>{
      for (final x in products)
        if (x.active && x.isParcel && !x.isParcelTierVariant && x.parcelParentKey.isNotEmpty)
          x.parcelParentKey,
    };

    // Hanya tampilkan langsung SKU varian harga parsel (mis. 50rb, 200rb) bila kasir mengetik angka harga atau barcode spesifik.
    // Saat kosong atau mengetik teks umum ("par", "parcel", "piring", "keranjang", "box"), tetap lipat rapi di balik 3 kartu induk!
    final isSpecificTierQuery = q.isNotEmpty &&
        (RegExp(r'\d').hasMatch(q) ||
            products.any(
              (x) => x.active && x.isParcelTierVariant && x.barcode.toLowerCase() == q,
            ));

    final list = products.where((p) {
      if (!p.active || p.isHiddenInternal) return false;
      if (!isSpecificTierQuery &&
          p.isParcelTierVariant &&
          p.parcelParentKey.isNotEmpty &&
          parentKeysPresent.contains(p.parcelParentKey)) {
        return false;
      }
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

  /// Daftar SKU varian kelas harga untuk kartu induk Parsel (`Parcel Piringan` / `Keranjang` / `Box`).
  List<PosProduct> parcelTierVariantsFor(PosProduct parent) {
    if (!parent.isParcel || parent.isParcelTierVariant) return const [];
    final key = parent.parcelParentKey;
    if (key.isEmpty) return const [];
    final variants = products
        .where((x) => x.active && x.isParcelTierVariant && x.parcelParentKey == key)
        .toList()
      ..sort((a, b) => a.price.compareTo(b.price));
    return variants;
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

  // === KALKULASI KERANJANG, ONGKIR MAXIM & DISKON ===
  bool cartShippingPaidFromDrawer = false;

  int get cartItemCount => cart.length;
  int get cartGoodsCount => cart.where((it) => !it.isShippingItem).length;
  PosCartItem? get cartShippingItem =>
      firstOrNullOf(cart.where((it) => it.isShippingItem));
  int get cartShippingFee =>
      cart.where((it) => it.isShippingItem).fold<int>(0, (s, it) => s + it.subtotal);
  int get cartItemsSubtotal =>
      cart.where((it) => !it.isShippingItem).fold<int>(0, (s, it) => s + it.subtotal);
  int get cartSubtotal => cart.fold<int>(0, (s, it) => s + it.subtotal);

  void setCartShippingFee({
    required int amount,
    required String courierLabel, // 'Maxim' | 'Kurir Toko' | 'GoSend / Grab' | 'Ongkir Lainnya'
    String note = '',
    bool paidFromDrawer = false,
  }) {
    final cleanAmt = roundToThousand(amount);
    final next = cart.where((it) => !it.isShippingItem).toList();
    if (cleanAmt > 0) {
      final cleanCourier = courierLabel.trim().isEmpty ? 'Maxim' : courierLabel.trim();
      final isThirdParty = !cleanCourier.toLowerCase().contains('toko');
      final pid = cleanCourier.toLowerCase().contains('maxim')
          ? 'ONGKIR-MAXIM'
          : (isThirdParty ? 'ONGKIR-OJOL' : 'ONGKIR-TOKO');
      next.add(PosCartItem(
        productId: pid,
        name: cleanCourier.toLowerCase().startsWith('ongkir')
            ? cleanCourier
            : 'Ongkir $cleanCourier',
        category: 'Layanan',
        unit: 'Paket',
        price: cleanAmt.toDouble(),
        normalPrice: cleanAmt.toDouble(),
        // Kurir pihak ketiga (Maxim/GoSend/Grab) dibayar ke driver -> cost = fee agar tidak jadi laba palsu!
        cost: isThirdParty ? cleanAmt.toDouble() : 0,
        qty: 1,
        isCustomPrice: true,
        customNominal: cleanAmt,
        itemNote: note.trim(),
      ));
      cartShippingPaidFromDrawer = paidFromDrawer;
    } else {
      cartShippingPaidFromDrawer = false;
    }
    cart = next;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void clearCartShippingFee() {
    cartShippingPaidFromDrawer = false;
    cart = cart.where((it) => !it.isShippingItem).toList();
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  /// Validasi sebelum modal pembayaran dibuka agar kasir tidak perlu isi nominal dulu baru ditolak.
  String? validatePreCheckout() {
    if (!shift.isOpen) {
      return 'Shift kasir belum dibuka! Ketuk "Buka Kasir" di bagian atas terlebih dahulu.';
    }
    if (cart.isEmpty) {
      return 'Keranjang masih kosong.';
    }
    if (buyerMode == 'member' && normalizePhoneId(customerPhone).length < 10) {
      return 'Mode Member wajib memilih atau mengisi nomor WA Member minimal 10 digit.';
    }
    if (buyerMode == 'karyawan' && selectedBuyerEmployee == null) {
      return 'Pilih nama Karyawan pembeli terlebih dahulu di atas keranjang.';
    }
    if (buyerMode == 'reseller' && selectedBuyerReseller == null) {
      return 'Pilih nama Reseller terlebih dahulu di atas keranjang.';
    }
    final po = activeLinkedParcelOrder;
    if (isSettlingLinkedOrder && po != null && !po.isAssembledReady) {
      return 'PO Parsel #${po.orderCode} belum ditandai Selesai Dirakit.';
    }
    return null;
  }

  /// Generate PLU 5-digit terstruktur selaras Web POS (`pos.html:12566-12576`).
  String autoGenerateBarcode(String category) {
    final c = category.toLowerCase();
    final String prefix;
    if (c.contains('impor')) {
      prefix = '2';
    } else if (c.contains('potong')) {
      prefix = '3';
    } else if (c.contains('durian')) {
      prefix = '4';
    } else if (c.contains('jus')) {
      prefix = '5';
    } else if (c.contains('parsel') || c.contains('gift') || c.contains('hamper')) {
      prefix = '60';
    } else if (c.contains('bahan') || c.contains('perlengkapan')) {
      prefix = '7';
    } else {
      prefix = '1';
    }
    final existing = products.map((p) => p.barcode.trim()).toSet();
    final padLen = 5 - prefix.length;
    final maxNum = padLen == 3 ? 999 : 9999;
    for (var n = 1; n <= maxNum; n++) {
      final candidate = '$prefix${n.toString().padLeft(padLen, '0')}';
      if (!existing.contains(candidate)) return candidate;
    }
    return '$prefix${(DateTime.now().millisecondsSinceEpoch % 10000).toString().padLeft(4, '0')}';
  }

  bool isBarcodeDuplicate(String code, {String? excludeProductId}) {
    final clean = code.trim().toLowerCase();
    if (clean.isEmpty) return false;
    return products.any(
      (p) =>
          p.id != excludeProductId &&
          p.barcode.trim().toLowerCase() == clean,
    );
  }

  /// Tandai PO Parsel "Diambil di Toko" menjadi "Siap Diambil" (fix bug PO ambil di toko stuck!).
  Future<void> markParcelPoReadyPickup(PosParcelOrder po) async {
    await _supa.persistParcelOrder(
      po,
      patch: {
        'orderStatus': 'Siap Diambil',
        'readyPickupAt': DateTime.now().toUtc().toIso8601String(),
        'readyPickupBy': profile?.name ?? 'Kasir',
      },
    );
    await refreshOrdersOnly();
  }

  int get memberDiscountAmount {
    if (buyerMode != 'member' || activeMember == null) return 0;
    if (settings.memberDiscountType == 'none' || settings.memberDiscountValue <= 0) {
      return 0;
    }
    final base = cartItemsSubtotal;
    if (settings.memberDiscountType == 'percent') {
      return roundToThousand(base * (settings.memberDiscountValue / 100.0));
    }
    return roundToThousand(settings.memberDiscountValue.clamp(0, base));
  }

  int get pointsRedeemDiscount {
    if (buyerMode != 'member' || activeMember == null || pointsToRedeem <= 0) return 0;
    final base = cartItemsSubtotal;
    final units = pointsToRedeem ~/ settings.pointsRedeemUnit;
    final raw = units * settings.pointsRedeemRp;
    final maxAllowed = (base * (settings.pointsMaxRedeemPercent / 100.0)).round();
    return roundToThousand(raw.clamp(0, maxAllowed).clamp(0, base));
  }

  int get maxRedeemablePoints {
    if (buyerMode != 'member' || activeMember == null || !settings.pointsEnabled) return 0;
    final base = cartItemsSubtotal;
    final maxRp = (base * (settings.pointsMaxRedeemPercent / 100.0)).floor();
    final maxUnitsByBill = settings.pointsRedeemRp > 0 ? maxRp ~/ settings.pointsRedeemRp : 0;
    final maxPtsByBill = maxUnitsByBill * settings.pointsRedeemUnit;
    final availUnits = activeMember!.points ~/ settings.pointsRedeemUnit;
    final availPts = availUnits * settings.pointsRedeemUnit;
    return availPts < maxPtsByBill ? availPts : maxPtsByBill;
  }

  int get voucherDiscountAmount {
    final v = appliedVoucher;
    if (v == null) return 0;
    final base = cartItemsSubtotal;
    if (base < v.minSpend) return 0;
    return roundToThousand(v.discountRp.clamp(0, base));
  }

  int get overallDiscountAmount {
    final base = cartItemsSubtotal;
    if (overallDiscInput <= 0 || base <= 0) return 0;
    if (overallDiscType == 'percent') {
      final pct = overallDiscInput.clamp(0, 100);
      return roundToThousand(base * (pct / 100.0));
    }
    return roundToThousand(overallDiscInput.clamp(0, base));
  }

  int get totalDiscountAmount =>
      memberDiscountAmount +
      pointsRedeemDiscount +
      voucherDiscountAmount +
      overallDiscountAmount;

  int get cartGrandTotal {
    final goodsNet = (cartItemsSubtotal - totalDiscountAmount).clamp(0, cartItemsSubtotal);
    return roundToThousand(goodsNet) + cartShippingFee;
  }

  int get cartNetDue => (cartGrandTotal - prepaidDp).clamp(0, cartGrandTotal);

  int get estimatedPointsEarned {
    if (buyerMode != 'member' || !settings.pointsEnabled) return 0;
    final obralSum = settings.pointsExcludeObral
        ? cart.where((e) => e.isObral && !e.isShippingItem).fold<int>(0, (s, e) => s + e.subtotal)
        : 0;
    final goodsGrand = (cartGrandTotal - cartShippingFee).clamp(0, cartGrandTotal);
    final eligible = (goodsGrand - obralSum).clamp(0, goodsGrand);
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
      } else if (tx.paymentMethod == 'Piutang' &&
          tx.piutangStatus.toLowerCase() == 'lunas' &&
          tx.piutangPaidMethod == 'Tunai') {
        final paidAt = DateTime.tryParse(asStr(tx.rawData['piutangPaidAt']));
        if (paidAt != null && !paidAt.isBefore(since)) {
          cashSales += tx.netDue;
        }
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
    lastBackupAt = await _store.loadLastBackupAt();
    viewMode = await _store.loadViewMode();
    savedPrinter = await _store.loadPrinter();
    printerConnected = false;
    autoPrint = await _store.loadAutoPrint();
    alarmMuted = await _store.loadAlarmMuted();
    thermalWidth = await _store.loadThermalWidth();
    cart = List<PosCartItem>.from(await _store.loadCartDraft());
    heldBills = List<PosHeldBill>.from(await _store.loadHeldBills());
    offlineQueue = List<PosOfflineQueueEntry>.from(await _store.loadOfflineQueue());
    pendingUnrecordedParcels =
        List<PosPendingParcelTask>.from(await _store.loadPendingParcels());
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
            await _registerPushDeviceQuiet();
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
      await _registerPushDeviceQuiet();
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
        _supa.fetchActiveShiftState(activeBranchId),
        _supa.fetchBranchInventory(activeBranchId),
        _supa.fetchEmployees(),
        _supa.fetchMembers(),
        _supa.fetchResellers(),
        _supa.fetchRecentTransactions(activeBranchId),
        _supa.fetchRecentExpenses(activeBranchId),
        _supa.fetchOnlineOrders(activeBranchId),
        _supa.fetchParcelOrders(activeBranchId),
        _supa.fetchCustomRoles(),
      ]);

      settings = res[0] as PosStoreSettings;
      shift = res[1] as PosShiftState;
      products = res[2] as List<PosProduct>;
      employees = res[3] as List<PosEmployee>;
      members = res[4] as List<PosMember>;
      resellers = res[5] as List<PosReseller>;
      transactions = res[6] as List<PosTransaction>;
      expenses = res[7] as List<PosExpense>;
      onlineOrders = List<PosOnlineOrder>.from(res[8] as List<PosOnlineOrder>);
      parcelOrders = List<PosParcelOrder>.from(res[9] as List<PosParcelOrder>);
      final fetchedRoles = res[10] as List<PosCustomRole>;
      if (fetchedRoles.isNotEmpty) customRoles = fetchedRoles;
      activeOnlineOrdersCount = _computeActiveOrdersBadge();

      if (thermalWidth.isEmpty) thermalWidth = settings.thermalWidth;
      await _store.saveCachedInventory(products);
      await _store.saveCachedEmployees(employees);
      await _store.saveShiftCache(shift);

      _setupRealtimeIfNeeded();
      if (offlineQueue.isNotEmpty) {
        unawaited(flushOfflineQueue());
      }
      // Muat data stok & laporan Gelombang 4 secara paralel non-blokir
      unawaited(refreshWave4Data());
    } catch (_) {
      // Tetap lanjut memakai data cache bila sedang offline
    }
    if (!silent) loading = false;
    notifyListeners();
  }

  int _computeActiveOrdersBadge() {
    final activeIds = <String>{};
    for (final o in onlineOrders) {
      if (!o.isClosed) activeIds.add(o.id);
    }
    for (final p in parcelOrders) {
      if (!p.isClosed) activeIds.add(p.id);
    }
    return activeIds.length;
  }

  Future<void> refreshOrdersOnly({bool playChimeIfIncreased = false}) async {
    try {
      final prev = activeOnlineOrdersCount;
      final res = await Future.wait([
        _supa.fetchOnlineOrders(activeBranchId),
        _supa.fetchParcelOrders(activeBranchId),
      ]);
      onlineOrders = List<PosOnlineOrder>.from(res[0] as List<PosOnlineOrder>);
      parcelOrders = List<PosParcelOrder>.from(res[1] as List<PosParcelOrder>);
      activeOnlineOrdersCount = _computeActiveOrdersBadge();
      if (playChimeIfIncreased && activeOnlineOrdersCount > prev && !alarmMuted) {
        unawaited(PosAudioBridge.playOrderChime());
      }
      notifyListeners();
    } catch (_) {}
  }

  void _setupRealtimeIfNeeded() {
    if (_rtChannel != null) return;
    try {
      _rtChannel = _supa.subscribePosRealtime(
        onOnlineOrderEvent: () {
          unawaited(refreshOrdersOnly(playChimeIfIncreased: true));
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
        _supa.fetchActiveShiftState(activeBranchId),
        _supa.fetchRecentTransactions(activeBranchId, limit: 250),
        _supa.fetchRecentExpenses(activeBranchId, limit: 200),
        _supa.fetchPurchases(activeBranchId, limit: 250),
        _supa.fetchCustomRoles(),
      ]);
      shift = res[0] as PosShiftState;
      transactions = res[1] as List<PosTransaction>;
      expenses = res[2] as List<PosExpense>;
      purchases = res[3] as List<PosPurchase>;
      final liveRoles = res[4] as List<PosCustomRole>;
      if (liveRoles.isNotEmpty) customRoles = liveRoles;
      await _store.saveShiftCache(shift);
      notifyListeners();
    } catch (_) {}
  }

  /// Ambil data Laporan lengkap langsung dari server Supabase untuk rentang tanggal tertentu
  /// agar laporan Hari Ini, 7 Hari, Bulan Ini, Semua, Custom & Ekspor Excel 14 Sheet 100% akurat.
  Future<({
    List<PosTransaction> txs,
    List<PosExpense> expenses,
    List<PosWasteLog> wasteLogs,
    List<PosSupplyUsage> supplyUsages,
    List<PosPurchase> purchases,
    List<PosShiftLog> shiftLogs,
  })> fetchServerReportRange(PosReportPeriod period) async {
    try {
      final res = await Future.wait([
        _supa.fetchTransactionsInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
        _supa.fetchExpensesInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
        _supa.fetchWasteLogsInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
        _supa.fetchSupplyUsagesInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
        _supa.fetchPurchasesInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
        _supa.fetchShiftLogsInRange(
          branchId: activeBranchId,
          startUtc: period.startUtc,
          endUtc: period.endUtc,
        ),
      ]);
      return (
        txs: res[0] as List<PosTransaction>,
        expenses: res[1] as List<PosExpense>,
        wasteLogs: res[2] as List<PosWasteLog>,
        supplyUsages: res[3] as List<PosSupplyUsage>,
        purchases: res[4] as List<PosPurchase>,
        shiftLogs: res[5] as List<PosShiftLog>,
      );
    } catch (_) {
      // Fallback aman ke cache lokal jika sedang offline
      return (
        txs: transactions.where((t) => period.contains(t.date)).toList(),
        expenses: expenses.where((e) => period.contains(e.date)).toList(),
        wasteLogs: wasteLogs.where((w) => period.contains(w.date)).toList(),
        supplyUsages: supplyUsages.where((u) => period.contains(u.date)).toList(),
        purchases: purchases.where((p) => period.contains(p.date)).toList(),
        shiftLogs: shiftLogs.where((s) => period.contains(s.closedAt)).toList(),
      );
    }
  }

  /// Aktifkan / nonaktifkan Mode Perangkat Toko (Kiosk PIN Kasir untuk tablet kasir bersama).
  Future<void> setStoreTerminalMode(bool enabled) async {
    storeTerminalMode = enabled;
    await _store.saveTerminalMode(enabled);
    if (!enabled) {
      await _store.clearTerminalSession();
    }
    notifyListeners();
  }

  /// Catat tanggal terakhir Owner melakukan unduh backup database penuh.
  Future<void> markBackupCompleted() async {
    lastBackupAt = DateTime.now();
    await _store.saveLastBackupAt(lastBackupAt!);
    notifyListeners();
  }

  Future<void> _registerPushDeviceQuiet() async {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile || profile == null) return;
    _setupFcmForegroundListeners();
    try {
      final tok = await FirebaseMessaging.instance.getToken();
      if (tok != null && tok.isNotEmpty) {
        final identity = profile!.email.isNotEmpty
            ? profile!.email
            : 'terminal-${profile!.employeeId.isNotEmpty ? profile!.employeeId : activeBranchId}@pos.nutrifresh.local';
        await _supa.registerPushToken(
          token: tok,
          email: identity,
          branchId: activeBranchId,
        );
      }
    } catch (_) {}
  }

  void _setupFcmForegroundListeners() {
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile) return;
    _fcmMsgSub ??= FirebaseMessaging.onMessage.listen((msg) {
      unawaited(refreshOrdersOnly(playChimeIfIncreased: true));
      final title = msg.notification?.title ?? asStr(msg.data['title']);
      final body = msg.notification?.body ?? asStr(msg.data['body']);
      if (title.isNotEmpty || body.isNotEmpty) {
        if (!alarmMuted) unawaited(PosAudioBridge.playOrderChime());
        unawaited(PosNotifBridge.showLocal(
          title: title.isNotEmpty ? title : 'Notifikasi POS NutriFresh',
          body: body.isNotEmpty ? body : 'Ada pembaruan pesanan masuk.',
          refId: asStr(msg.data['order_id'], asStr(msg.data['orderId'], 'pesanan')),
        ));
      }
    });
    _fcmTokenSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((newTok) {
      if (newTok.isEmpty || profile == null) return;
      final identity = profile!.email.isNotEmpty
          ? profile!.email
          : 'terminal-${profile!.employeeId.isNotEmpty ? profile!.employeeId : activeBranchId}@pos.nutrifresh.local';
      unawaited(_supa.registerPushToken(
        token: newTok,
        email: identity,
        branchId: activeBranchId,
      ));
    });
  }

  // === GANTI CABANG AKTIF (STRICT OWNER ONLY) ===
  Future<bool> switchActiveBranch(String branchId) async {
    if (!isStrictOwner) return false;
    if (activeBranchId != branchId && cart.isNotEmpty) {
      clearCart();
    }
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
    await _supa.saveActiveShiftState(opened, activeBranchId);
    shift = opened;
    await _store.saveShiftCache(opened);
    notifyListeners();
  }

  Future<void> addDrawerCashMovement({
    required String description,
    required int amount,
    required String category,
  }) async {
    if (category == 'prive' && !isStrictOwner) {
      throw Exception('Catat Prive Owner hanya diperbolehkan dengan akses Strict Owner.');
    }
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
    List<String> checkedChecklist = const [],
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
    await _supa.saveActiveShiftState(closed, activeBranchId);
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
            e.unit.toLowerCase() == item.unit.toLowerCase() &&
            !e.isCustomPrice &&
            !item.isCustomPrice &&
            !e.isDynamicPrice &&
            !item.isDynamicPrice &&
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

  void _saveCartUndoSnapshot(String label) {
    if (cart.isEmpty) return;
    _lastDeletedCartSnapshot = List<PosCartItem>.from(cart);
    _lastDeletedCartLabel = label;
    _undoCartTimer?.cancel();
    _undoCartTimer = Timer(const Duration(seconds: 7), () {
      _lastDeletedCartSnapshot = null;
      _lastDeletedCartLabel = '';
      notifyListeners();
    });
  }

  void undoLastCartRemoval() {
    final snap = _lastDeletedCartSnapshot;
    if (snap == null || snap.isEmpty) return;
    cart = List<PosCartItem>.from(snap);
    _lastDeletedCartSnapshot = null;
    _lastDeletedCartLabel = '';
    _undoCartTimer?.cancel();
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void dismissCartUndo() {
    if (_lastDeletedCartSnapshot == null) return;
    _lastDeletedCartSnapshot = null;
    _lastDeletedCartLabel = '';
    _undoCartTimer?.cancel();
    notifyListeners();
  }

  void stepCartItemQty(int index, double delta) {
    if (index < 0 || index >= cart.length) return;
    final next = List<PosCartItem>.from(cart);
    final curr = next[index];
    final nextQty = curr.qty + delta;
    if (nextQty <= 0) {
      _saveCartUndoSnapshot('${curr.name} dihapus');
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
    final removed = cart[index];
    _saveCartUndoSnapshot('${removed.name} dihapus');
    final next = List<PosCartItem>.from(cart)..removeAt(index);
    cart = next;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  void clearCart({bool allowUndo = false}) {
    if (allowUndo && cart.isNotEmpty) {
      _saveCartUndoSnapshot('${cart.length} item keranjang dikosongkan');
    } else {
      _lastDeletedCartSnapshot = null;
      _lastDeletedCartLabel = '';
      _undoCartTimer?.cancel();
    }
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
    cartShippingPaidFromDrawer = false;
    activeLinkedOnlineOrder = null;
    activeLinkedParcelOrder = null;
    isSettlingLinkedOrder = false;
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
    if (value > 0 && !canManualDiscountCart) {
      throw Exception('Jabatan Anda tidak memiliki izin Diskon Manual Kasir (aktifkan di Office -> Jabatan & Akses).');
    }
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
    int splitTransfer = 0,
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

    if (_checkoutInFlight) {
      throw Exception('Transaksi sedang diproses, mohon tunggu sebentar...');
    }
    _checkoutInFlight = true;
    try {
    final total = cartGrandTotal;
    final netDue = cartNetDue;

    if (paymentMethod == 'Tunai' && cashReceived < netDue) {
      throw Exception('Uang tunai kurang dari total tagihan (${formatRupiah(netDue)}).');
    }
    if (paymentMethod == 'Split') {
      final nonZeroParts = (splitCash > 0 ? 1 : 0) +
          (splitQris > 0 ? 1 : 0) +
          (splitTransfer > 0 ? 1 : 0);
      if (splitCash < 0 ||
          splitQris < 0 ||
          splitTransfer < 0 ||
          nonZeroParts < 2 ||
          (splitCash + splitQris + splitTransfer) != netDue) {
        throw Exception(
          'Split Payment wajib minimal 2 metode > Rp 0 dan total pas ${formatRupiah(netDue)}.',
        );
      }
    }
    if (paymentMethod == 'Piutang' && piutangName.trim().isEmpty) {
      throw Exception('Nama penanggung jawab Piutang wajib diisi.');
    }

    // Kunci idempotensi agar double-tap tidak menggandakan nota
    final sig = '$total|$paymentMethod|$cashReceived|$splitCash|$splitQris|$splitTransfer|${cart.map((e) => '${e.productId}:${e.qty}:${e.subtotal}').join(',')}';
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

    // Hitung pengurangan stok (termasuk bahan resep Jus & Buah Potong otomatis bila stok jadi < qty,
    // dengan prioritas potong Wadah Olahan dulu -> baru Rak Display! Serta catat pengingat Parsel Dadakan.)
    final deductions = <Map<String, dynamic>>[];
    final txItemsJson = <Map<String, dynamic>>[];
    final newPendingParcels = <PosPendingParcelTask>[];
    var totalCost = 0.0;

    for (final item in cart) {
      final prod = firstOrNullOf(products.where((p) => p.id == item.productId));
      final isAutoRecipe = prod != null &&
          (prod.isMadeToOrderJuice || prod.isCutFruit) &&
          prod.stock < item.qty &&
          item.juiceRecipe.isNotEmpty;
      // Item ongkir / layanan / item sintetis PO Parsel tidak mengurangi stok inventori
      final isShip = item.isShippingItem;
      final isSyntheticPo = item.productId.startsWith('PO-') ||
          item.productId.startsWith('POITEM-') ||
          item.productId == 'PO-ITEM';
      // Parsel dadakan terjual saat stok ready = 0: biarkan bayar cepat dulu, tapi WAJIB catat isinya!
      final isAdhocUnassembledParcel = prod != null &&
          prod.isParcel &&
          !isSyntheticPo &&
          item.linkedPoId.isEmpty &&
          prod.stock < item.qty;
      // Durian fleksibel Berat/Butir: bila kasir menjual dengan satuan berbeda dari master
      final isDurianCrossUnit = prod != null &&
          item.isDurian &&
          (item.unit.toLowerCase() == 'gram') != (prod.unit.toLowerCase() == 'gram');

      txItemsJson.add(
        item.toTxItemJson(
          skipStockDeduction: isAutoRecipe ||
              isAdhocUnassembledParcel ||
              isDurianCrossUnit ||
              isShip ||
              isSyntheticPo,
        ),
      );
      totalCost += item.totalLineCost;

      if (isAutoRecipe) {
        for (final ing in item.juiceRecipe) {
          final ingProd = firstOrNullOf(products.where((p) => p.id == ing.id));
          final useOlahanFirst = ingProd != null && !ingProd.isSupply;
          final rawNeed = ing.qty * item.qty;
          final effUnit = (ing.unit.isNotEmpty ? ing.unit : (ingProd?.unit ?? 'Gram')).toLowerCase();
          final isWeightOrVol = effUnit == 'gram' || effUnit == 'ml';
          final num deltaVal = isWeightOrVol
              ? -rawNeed.round()
              : -double.parse(rawNeed.toStringAsFixed(3));
          deductions.add({
            'product_id': ing.id,
            'delta_qty': deltaVal,
            'reason': prod.isCutFruit
                ? 'Bahan Buah Potong Otomatis ($txId)'
                : 'Bahan Jus Otomatis ($txId)',
            if (useOlahanFirst) 'source_mode': 'olahan_first',
          });
        }
      } else if (isAdhocUnassembledParcel) {
        newPendingParcels.add(PosPendingParcelTask(
          id: generatePosId('PPR'),
          txId: txId,
          productId: prod.id,
          productName: prod.name,
          qty: item.qty.round().clamp(1, 99),
          createdAtIso: now.toIso8601String(),
        ));
      } else if (!isDurianCrossUnit && !isShip && !isSyntheticPo) {
        deductions.add({
          'product_id': item.productId,
          'delta_qty': -item.qty.round(),
          'reason': 'Penjualan Kasir ($txId)',
        });
      }
    }

    if (newPendingParcels.isNotEmpty) {
      pendingUnrecordedParcels = [
        ...newPendingParcels,
        ...pendingUnrecordedParcels,
      ];
      unawaited(_store.savePendingParcels(pendingUnrecordedParcels));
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
      if (cartShippingFee > 0) ...{
        'shippingFee': cartShippingFee,
        'shippingLabel': cartShippingItem?.name ?? 'Ongkir',
      },
      'total': total,
      'totalCost': totalCost.round(),
      'grossProfit': grossProfit,
      'prepaidDp': prepaidDp,
      'remainingDue': netDue,
      'cash': paymentMethod == 'Tunai' ? cashReceived : (paymentMethod == 'Split' ? splitCash : 0),
      'change': change,
      if (paymentMethod == 'Split')
        'splitPayments': {
          'cash': splitCash,
          'qris': splitQris,
          'transfer': splitTransfer,
        },
      'qrisVerified': (paymentMethod == 'QRIS' || (paymentMethod == 'Split' && splitQris > 0))
          ? qrisVerified
          : false,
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

    final linkedOrdRef = isSettlingLinkedOrder ? activeLinkedOnlineOrder : null;
    final linkedPoRef = isSettlingLinkedOrder ? activeLinkedParcelOrder : null;
    if (linkedOrdRef != null) {
      txPayload['linkedOnlineOrderId'] = linkedOrdRef.id;
    }
    if (linkedPoRef != null) {
      txPayload['linkedPoId'] = linkedPoRef.id;
    }

    var offlineSaved = false;
    try {
      final res = await _supa.commitPosTransaction(
        txPayload: txPayload,
        deductions: deductions,
        branchId: activeBranchId,
        memberPayload: memberPayload,
        resellerId: resellerId,
        linkedOnlineId: linkedOrdRef?.id,
        linkedPoIds: linkedPoRef != null ? [linkedPoRef.id] : const [],
      );
      if (res['ok'] == false) {
        throw Exception(asStr(res['error'], 'Gagal menyimpan transaksi di server.'));
      }
      final pts = res['points'];
      if (pts is Map) {
        txPayload['pointsBefore'] = asInt(pts['pointsBefore'], ptsBefore);
        txPayload['pointsAfter'] = asInt(pts['pointsAfter'], ptsAfter);
      }
      if (linkedOrdRef != null) {
        unawaited(_finalizeLinkedOrderAfterCheckout(
          ord: linkedOrdRef,
          po: linkedPoRef,
          txId: txId,
          finalTotal: (total - cartShippingFee).clamp(0, total),
          receiptToken: receiptToken,
        ));
      } else if (linkedPoRef != null) {
        unawaited(_finalizeLinkedPoOnly(
          po: linkedPoRef,
          txId: txId,
          receiptToken: receiptToken,
        ));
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
      // Jika kasir mencentang "Talangi ongkir Maxim dari laci kas" -> otomatis catat Kas Keluar Ongkir
      if (cartShippingPaidFromDrawer && cartShippingFee > 0) {
        try {
          final shipName = cartShippingItem?.name ?? 'Ongkir Maxim';
          final exp = await _supa.saveExpenseRecord(
            branchId: activeBranchId,
            cashier: profile?.name ?? 'Kasir',
            description: '$shipName ($txId • $finalCustName)',
            amount: cartShippingFee,
            category: 'ongkir_maxim',
          );
          expenses = [exp, ...expenses];
        } catch (_) {}
      }
    } catch (err) {
      final errStr = '$err'.toLowerCase();
      final isBusinessSqlError = errStr.contains('akses_ditolak') ||
          errStr.contains('stok_tidak_cukup') ||
          errStr.contains('not_found') ||
          errStr.contains('invalid_') ||
          errStr.contains('postgrestexception');
      final isNetworkError = !isBusinessSqlError &&
          (errStr.contains('socketexception') ||
              errStr.contains('timeoutexception') ||
              errStr.contains('clientexception') ||
              errStr.contains('failed host lookup') ||
              errStr.contains('network') ||
              errStr.contains('connection'));
      if (!isNetworkError) {
        rethrow;
      }
      // Fallback ke Antrean Offline HANYA saat error jaringan/koneksi!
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
        linkedOnlineId: linkedOrdRef?.id,
        linkedPoIds: linkedPoRef != null ? [linkedPoRef.id] : const [],
        lastError: '$err'.replaceFirst('Exception: ', ''),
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
    } finally {
      _checkoutInFlight = false;
    }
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
            linkedOnlineId: item.linkedOnlineId,
            linkedPoIds: item.linkedPoIds,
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
        } catch (err) {
          remaining.add(item.incrementRetry('$err'.replaceFirst('Exception: ', '')));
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

  /// Hapus 1 entri antrean offline yang gagal permanen agar tidak memblokir Tutup Shift (Owner/Kepala Toko).
  Future<void> discardOfflineQueueEntry(String txId) async {
    if (!canStoreMgmt) {
      throw Exception('Hapus antrean offline hanya untuk Owner atau Kepala Toko.');
    }
    offlineQueue = offlineQueue.where((e) => e.txId != txId).toList();
    await _store.saveOfflineQueue(offlineQueue);
    notifyListeners();
  }

  void _startOfflineQueueTimer() {
    _offlineFlushTimer?.cancel();
    _offlineFlushTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (offlineQueue.isNotEmpty && profile != null) {
        unawaited(flushOfflineQueue());
      }
    });
  }

  // =========================================================================
  // GELOMBANG 3: PESANAN ONLINE, PO PARSEL, KURIR, COD & LIVE CHAT PELANGGAN
  // =========================================================================

  void detachLinkedOrder() {
    activeLinkedOnlineOrder = null;
    activeLinkedParcelOrder = null;
    isSettlingLinkedOrder = false;
    prepaidDp = 0;
    notifyListeners();
  }

  /// Muat item Pesanan Online ke Keranjang Kasir untuk penimbangan riil.
  List<String> loadOnlineOrderForWeighing(PosOnlineOrder ord) {
    if (!shift.isOpen) {
      throw Exception('Shift kasir masih TUTUP! Buka Shift Kasir terlebih dahulu sebelum menimbang.');
    }
    final nextCart = <PosCartItem>[];
    final missing = <String>[];
    for (final it in ord.effectiveItems) {
      final prod = firstOrNullOf(products.where((p) => p.id == it.id)) ??
          firstOrNullOf(
            products.where((p) => p.name.toLowerCase() == it.name.toLowerCase()),
          );
      if (prod == null) {
        missing.add(it.name);
        continue;
      }
      final noteParts = [
        if (it.weightPref.isNotEmpty) it.weightPref,
        if (it.itemNote.isNotEmpty) it.itemNote,
      ].join(' • ');
      nextCart.add(PosCartItem(
        productId: prod.id,
        name: prod.name,
        category: prod.category,
        unit: prod.unit,
        price: prod.price,
        normalPrice: prod.price,
        cost: prod.cost,
        qty: it.qty > 0 ? it.qty : prod.defaultNewCartQty,
        imgUrl: prod.imgUrl,
        isDynamicPrice: prod.isDynamicPrice,
        bundleQty: prod.bundleQty,
        bundlePrice: prod.bundlePrice,
        isObral: prod.isObral,
        itemNote: noteParts,
        juiceRecipe: prod.juiceRecipe,
      ));
    }
    cart = nextCart;
    buyerMode = ord.memberId.isNotEmpty ? 'member' : 'reguler';
    customerName = ord.customerName;
    customerPhone = ord.customerPhone;
    salesChannel = 'WhatsApp';
    activeLinkedOnlineOrder = ord;
    activeLinkedParcelOrder = null;
    isSettlingLinkedOrder = false;
    prepaidDp = 0;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
    return missing;
  }

  /// Simpan hasil timbangan riil ke server, unggah foto timbang (opsional) & kabari pelanggan via Push!
  Future<PosOnlineOrder> saveWeighingAndNotify({
    Uint8List? weighPhotoBytes,
    String cashierNote = '',
    int? shippingFeeOverride,
  }) async {
    final ord = activeLinkedOnlineOrder;
    if (ord == null) throw Exception('Tidak ada pesanan online yang sedang ditimbang.');
    if (cart.isEmpty) throw Exception('Keranjang timbang kosong.');

    var photoUrl = ord.weighPhotoUrl;
    if (weighPhotoBytes != null && weighPhotoBytes.isNotEmpty) {
      photoUrl = await _supa.uploadOrderMedia(weighPhotoBytes, '${ord.id}_weigh');
    }

    final weighedItems = cart
        .map((c) => {
              'id': c.productId,
              'name': c.name,
              'unit': c.unit,
              'qty': c.qty,
              'requestedQty': c.qty,
              'price': c.price,
              'subtotal': c.subtotal,
              'itemNote': c.itemNote,
            })
        .toList();

    final shipFee = shippingFeeOverride ?? ord.shippingFee;
    final finalSub = cartGrandTotal;
    final grand = finalSub + shipFee;
    final nextStatus = ord.isCodUnpaid
        ? (ord.isPickup ? 'Siap Diambil' : 'Diproses')
        : 'Menunggu Pembayaran';

    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {
        'weighedItems': weighedItems,
        'finalTotal': finalSub,
        'shippingFee': shipFee,
        'orderStatus': nextStatus,
        if (photoUrl.isNotEmpty) 'weighPhotoUrl': photoUrl,
        if (cashierNote.trim().isNotEmpty) 'cashierNote': cashierNote.trim(),
        'weighedBy': profile?.name ?? 'Kasir',
        'weighedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );

    _replaceOnlineOrderLocal(updated);
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '⚖️ Buah Sudah Ditimbang! #${updated.orderCode}',
      'body': updated.isCodUnpaid
          ? 'Total akhir ${formatRupiah(grand)} (COD/Tunai). Pesanan segera kami siapkan!'
          : 'Total akhir ${formatRupiah(grand)}. Silakan buka menu Pesanan untuk pembayaran QRIS/Transfer.',
    }));

    clearCart();
    return updated;
  }

  /// Unggah Foto Timbang atau Foto Parsel langsung dari kartu Pesanan / PO.
  Future<void> uploadOrderPhoto(
    PosOnlineOrder ord,
    Uint8List bytes, {
    bool isParcel = false,
  }) async {
    final url = await _supa.uploadOrderMedia(
      bytes,
      '${ord.id}_${isParcel ? 'parcel' : 'weigh'}',
    );
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {
        'weighPhotoUrl': url,
        if (isParcel) 'parcelPhotoUrl': url,
      },
    );
    _replaceOnlineOrderLocal(updated);
    final coPo = firstOrNullOf(parcelOrders.where((p) => p.id == ord.id));
    if (coPo != null) {
      final savedPo = await _supa.persistParcelOrder(
        coPo,
        patch: {'parcelPhotoUrl': url},
        mirrorExtraPatch: {'parcelPhotoUrl': url, 'weighPhotoUrl': url},
      );
      _replaceParcelOrderLocal(savedPo);
    }
    unawaited(_supa.dispatchOrderPush({
      'order_id': ord.id,
      'order_code': ord.orderCode,
      'receipt_token': ord.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': ord.customerPhone,
      'event_type': 'order_status',
      'title': isParcel
          ? '📸 Foto Parsel Anda Siap! #${ord.orderCode}'
          : '📸 Foto Timbangan Buah #${ord.orderCode}',
      'body': 'Kasir baru saja mengunggah foto pesanan Anda. Ketuk untuk melihat.',
    }));
  }

  /// Verifikasi bukti pembayaran pelanggan (Terbayar -> siap ambil / siap kirim).
  Future<PosOnlineOrder> verifyPaymentProof(PosOnlineOrder ord) async {
    final nextStatus = ord.isPickup ? 'Siap Diambil' : 'Terbayar';
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {
        'orderStatus': nextStatus,
        'paymentStatus': 'Lunas',
        'paymentVerifiedBy': profile?.name ?? 'Kasir',
        'paymentVerifiedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    _replaceOnlineOrderLocal(updated);
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '✅ Pembayaran Diverifikasi! #${updated.orderCode}',
      'body': updated.isPickup
          ? 'Pembayaran lunas! Pesanan Anda sudah siap diambil di ${activeBranch.name}.'
          : 'Pembayaran lunas! Pesanan Anda sedang disiapkan untuk pengiriman.',
    }));
    return updated;
  }

  /// Bonus UX Gelombang 3: Tolak Bukti Bayar -> kembalikan ke `Menunggu Pembayaran` + alasan ke chat!
  Future<PosOnlineOrder> rejectPaymentProof(PosOnlineOrder ord, String reason) async {
    final cleanReason = reason.trim().isEmpty
        ? 'Nominal atau bukti transfer belum terbaca, mohon unggah ulang bukti yang jelas.'
        : reason.trim();
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {
        'orderStatus': 'Menunggu Pembayaran',
        'paymentProofUrl': '',
        'paymentRejectedReason': cleanReason,
      },
    );
    _replaceOnlineOrderLocal(updated);
    try {
      await _supa.sendOrderChatRpc(
        orderId: ord.id,
        senderName: profile?.name ?? 'Kasir NutriFresh',
        message: '⚠️ Bukti bayar perlu diunggah ulang: $cleanReason',
      );
    } catch (_) {}
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '⚠️ Mohon Unggah Ulang Bukti Bayar #${updated.orderCode}',
      'body': cleanReason,
    }));
    unawaited(refreshOrdersOnly());
    return updated;
  }

  /// Tandai pesanan Ambil di Toko sudah Siap Diambil.
  Future<PosOnlineOrder> markPickupOrderReady(PosOnlineOrder ord) async {
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {'orderStatus': 'Siap Diambil'},
    );
    _replaceOnlineOrderLocal(updated);
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '🛍️ Pesanan Siap Diambil! #${updated.orderCode}',
      'body': 'Buah segar Anda sudah siap diambil di ${activeBranch.name}.',
    }));
    return updated;
  }

  /// Lepas atau Ganti Kurir (Internal Staff / Ojol Maxim, GrabExpress, GoSend, Lalamove).
  Future<void> dispatchOrderToDelivery({
    required PosOnlineOrder ord,
    PosParcelOrder? po,
    required String channel, // 'staff' | 'ojol'
    String courierName = '',
    String courierEmail = '',
    String ojolProvider = 'Maxim',
    String driverNote = '',
    String trackingUrl = '',
  }) async {
    final isOjol = channel == 'ojol';
    final displayCourier = isOjol
        ? (driverNote.trim().isNotEmpty ? '$ojolProvider (${driverNote.trim()})' : ojolProvider)
        : (courierName.trim().isNotEmpty ? courierName.trim() : 'Kurir NutriFresh');
    final nextStatus = isOjol ? 'Diantar Ojol' : 'Siap Diambil Kurir';

    final patch = <String, dynamic>{
      'orderStatus': nextStatus,
      'deliveryChannel': channel,
      'courierName': displayCourier,
      if (isOjol) 'ojolProvider': ojolProvider,
      if (isOjol) 'trackingUrl': trackingUrl.trim(),
      if (!isOjol && courierEmail.trim().isNotEmpty) 'assignedCourierEmail': courierEmail.trim(),
      'dispatchedAt': DateTime.now().toUtc().toIso8601String(),
      'dispatchedBy': profile?.name ?? 'Kasir',
    };

    if (po != null) {
      if (!po.isAssembledReady) {
        throw Exception('DITOLAK: PO Parsel belum selesai dirakit! Tandai Selesai Dirakit terlebih dahulu.');
      }
      final savedPo = await _supa.persistParcelOrder(
        po,
        patch: patch,
        mirrorOnlineStatus: nextStatus,
        mirrorExtraPatch: patch,
      );
      _replaceParcelOrderLocal(savedPo);
    }

    final updated = await _supa.persistOnlineOrder(ord, patch: patch);
    _replaceOnlineOrderLocal(updated);

    if (isOjol) {
      unawaited(_supa.dispatchOrderPush({
        'order_id': updated.id,
        'order_code': updated.orderCode,
        'receipt_token': updated.receiptToken,
        'branch_id': activeBranchId,
        'target_roles': ['customer'],
        'target_phone': updated.customerPhone,
        'event_type': 'order_status',
        'title': '🛵 Pesanan Dikirim via $ojolProvider! #${updated.orderCode}',
        'body': driverNote.trim().isNotEmpty
            ? 'Driver: ${driverNote.trim()}. Pantau status di aplikasi NutriFresh.'
            : 'Paket Anda sedang dalam perjalanan via $ojolProvider.',
      }));
    } else {
      unawaited(_supa.dispatchOrderPush({
        'order_id': updated.id,
        'order_code': updated.orderCode,
        'receipt_token': updated.receiptToken,
        'branch_id': activeBranchId,
        'target_roles': ['staff'],
        if (courierEmail.trim().isNotEmpty) 'assigned_email': courierEmail.trim(),
        'staff_routing_mode': courierEmail.trim().isNotEmpty ? 'manual' : 'auto',
        'event_type': 'delivery',
        'dedupe_key': 'staff-ready:${updated.id}:${DateTime.now().millisecondsSinceEpoch}',
        'title': '🛵 Order Siap Diambil Kurir! #${updated.orderCode}',
        'body': 'Penerima: ${updated.customerName} (${formatRupiah(updated.grandTotal)}). Buka tab Antaran di NutriFresh Staff.',
      }));
    }
  }

  /// Konfirmasi paket Ojol sudah sampai di tangan pelanggan -> membuka tombol Selesaikan & Resi!
  Future<PosOnlineOrder> confirmOjolDelivered(
    PosOnlineOrder ord, {
    PosParcelOrder? po,
  }) async {
    final nextStatus = ord.isCodUnpaid ? 'Terkirim • Tunggu Setor COD' : 'Terkirim • Lunas';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {'orderStatus': nextStatus, 'deliveredAt': nowIso},
    );
    _replaceOnlineOrderLocal(updated);
    if (po != null) {
      final savedPo = await _supa.persistParcelOrder(
        po,
        patch: {'orderStatus': nextStatus, 'deliveredAt': nowIso},
        mirrorOnlineStatus: nextStatus,
      );
      _replaceParcelOrderLocal(savedPo);
    }
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '📦 Pesanan Telah Sampai! #${updated.orderCode}',
      'body': 'Terima kasih telah berbelanja di NutriFresh. Semoga buahnya segar & manis!',
    }));
    return updated;
  }

  /// Muat Pesanan Online / PO Parsel ke Kasir untuk pelunasan & penerbitan Resi Resmi
  /// (mematuhi kunci keamanan pengantaran & konfirmasi setoran COD kurir!).
  void prepareOrderSettlementInKasir(
    PosOnlineOrder ord, {
    PosParcelOrder? po,
    bool codConfirmed = false,
  }) {
    if (!shift.isOpen) {
      throw Exception('Shift kasir masih TUTUP! Buka Shift Kasir terlebih dahulu.');
    }
    if (!ord.canSettleNow) {
      throw Exception(
        ord.isPickup
            ? 'Tandai pesanan sebagai "Siap Diambil" terlebih dahulu sebelum menyelesaikan pembayaran.'
            : 'Transaksi dikunci: tunggu Kurir/Ojol menyelesaikan pengantaran terlebih dahulu.',
      );
    }
    if (ord.isWaitingCodDeposit && !codConfirmed) {
      throw Exception('Konfirmasi setoran uang COD dari kurir diperlukan terlebih dahulu.');
    }

    final nextCart = <PosCartItem>[];
    if (po != null && po.items.isNotEmpty) {
      for (final pi in po.items) {
        nextCart.add(PosCartItem(
          productId: 'PO-${po.id}',
          name: pi.title,
          category: 'Parsel Buah',
          unit: 'Paket',
          price: pi.unitPrice.toDouble(),
          normalPrice: pi.unitPrice.toDouble(),
          cost: 0,
          qty: pi.qty.toDouble(),
          itemNote: pi.cardMessage.isNotEmpty ? 'Ucapan: ${pi.cardMessage}' : pi.notes,
          linkedPoId: po.id,
        ));
      }
    } else {
      for (final it in ord.effectiveItems) {
        final prod = firstOrNullOf(products.where((p) => p.id == it.id)) ??
            firstOrNullOf(products.where((p) => p.name.toLowerCase() == it.name.toLowerCase()));
        nextCart.add(PosCartItem(
          productId: prod?.id ?? it.id,
          name: it.name,
          category: prod?.category ?? 'Buah Lokal',
          unit: it.unit,
          price: it.price > 0 ? it.price : (prod?.price ?? 0),
          normalPrice: prod?.price ?? it.price,
          cost: prod?.cost ?? 0,
          qty: it.qty > 0 ? it.qty : 1,
          imgUrl: prod?.imgUrl ?? '',
          itemNote: it.itemNote,
        ));
      }
    }

    if (ord.shippingFee > 0) {
      final isOjol = ord.deliveryChannel.toLowerCase() == 'ojol';
      nextCart.add(PosCartItem(
        productId: 'ONGKIR-ONLINE',
        name: 'Ongkos Kirim (${ord.deliveryMode})',
        category: 'Layanan',
        unit: 'Paket',
        price: ord.shippingFee.toDouble(),
        normalPrice: ord.shippingFee.toDouble(),
        cost: isOjol ? ord.shippingFee.toDouble() : 0,
        qty: 1,
      ));
    }

    cart = nextCart;
    buyerMode = ord.memberId.isNotEmpty ? 'member' : 'reguler';
    if (ord.memberId.isNotEmpty) {
      final normOrdPhone = normalizePhoneId(ord.customerPhone);
      activeMember = firstOrNullOf(members.where((m) =>
          m.id == ord.memberId || normalizePhoneId(m.phone) == normOrdPhone));
    }
    customerName = ord.customerName;
    customerPhone = ord.customerPhone;
    salesChannel = 'WhatsApp';
    if (ord.voucherCode.isNotEmpty && ord.voucherDiscount > 0) {
      appliedVoucher = PosMemberVoucher(
        id: asStr(ord.rawData['voucherId'], ord.voucherCode),
        code: ord.voucherCode,
        title: ord.voucherTitle.isNotEmpty ? ord.voucherTitle : 'Voucher Online',
        discountRp: ord.voucherDiscount,
        minSpend: 0,
        source: asStr(ord.rawData['voucherSource'], 'member_voucher'),
      );
    }
    prepaidDp = po != null ? po.paidSoFar : 0;
    activeLinkedOnlineOrder = ord;
    activeLinkedParcelOrder = po;
    isSettlingLinkedOrder = true;
    _resetIdempotency();
    _store.saveCartDraft(cart);
    notifyListeners();
  }

  Future<void> _finalizeLinkedOrderAfterCheckout({
    required PosOnlineOrder ord,
    PosParcelOrder? po,
    required String txId,
    required int finalTotal,
    required String receiptToken,
  }) async {
    try {
      final updated = await _supa.persistOnlineOrder(
        ord,
        patch: {
          'orderStatus': 'Selesai',
          'paymentStatus': 'Lunas',
          'linkedTxId': txId,
          'finalTotal': finalTotal,
          if (ord.receiptToken.isEmpty) 'receiptToken': receiptToken,
        },
      );
      _replaceOnlineOrderLocal(updated);
      if (po != null) {
        final savedPo = await _supa.persistParcelOrder(
          po,
          patch: {
            'orderStatus': 'Selesai',
            'paymentStatus': 'Lunas',
            'dpAmount': po.totalAmount,
            'linkedTxId': txId,
          },
          mirrorOnlineStatus: 'Selesai',
        );
        _replaceParcelOrderLocal(savedPo);
      }
      unawaited(_supa.dispatchOrderPush({
        'order_id': updated.id,
        'order_code': updated.orderCode,
        'receipt_token': updated.receiptToken.isNotEmpty ? updated.receiptToken : receiptToken,
        'branch_id': activeBranchId,
        'target_roles': ['customer'],
        'target_phone': updated.customerPhone,
        'event_type': 'order_status',
        'title': '🧾 Transaksi Selesai & Resi Terbit! #${updated.orderCode}',
        'body': 'Resi digital resmi NutriFresh sudah tersedia di menu Pesanan Saya.',
      }));
    } catch (_) {}
  }

  Future<void> _finalizeLinkedPoOnly({
    required PosParcelOrder po,
    required String txId,
    required String receiptToken,
  }) async {
    try {
      final savedPo = await _supa.persistParcelOrder(
        po,
        patch: {
          'orderStatus': 'Selesai',
          'paymentStatus': 'Lunas',
          'dpAmount': po.totalAmount,
          'linkedTxId': txId,
          if (po.receiptToken.isEmpty) 'receiptToken': receiptToken,
        },
        mirrorOnlineStatus: 'Selesai',
      );
      _replaceParcelOrderLocal(savedPo);
    } catch (_) {}
  }

  /// Batalkan pesanan online (+ cermin PO bila ada) & kirim notifikasi.
  Future<void> cancelOnlineOrder(PosOnlineOrder ord, String reason) async {
    final cleanReason = reason.trim().isEmpty ? 'Dibatalkan oleh toko' : reason.trim();
    final updated = await _supa.persistOnlineOrder(
      ord,
      patch: {
        'previousStatus': ord.orderStatus,
        'orderStatus': 'Dibatalkan',
        'cancelledBy': profile?.name ?? 'Kasir',
        'cancelledAt': DateTime.now().toUtc().toIso8601String(),
        'cancelReason': cleanReason,
      },
    );
    _replaceOnlineOrderLocal(updated);
    final coPo = firstOrNullOf(parcelOrders.where((p) => p.id == ord.id));
    if (coPo != null) {
      final savedPo = await _supa.persistParcelOrder(
        coPo,
        patch: {'orderStatus': 'Dibatalkan', 'cancelReason': cleanReason},
        mirrorOnlineStatus: 'Dibatalkan',
      );
      _replaceParcelOrderLocal(savedPo);
    }
    final notifyStaff = !ord.isPickup &&
        (ord.courierName.isNotEmpty ||
            ord.isWaitingCourierOrInTransit ||
            ord.isWaitingCodDeposit);
    unawaited(_supa.dispatchOrderPush({
      'order_id': updated.id,
      'order_code': updated.orderCode,
      'receipt_token': updated.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': notifyStaff ? ['customer', 'staff'] : ['customer'],
      'target_phone': updated.customerPhone,
      'event_type': 'order_status',
      'title': '❌ Pesanan Dibatalkan • #${updated.orderCode}',
      'body': cleanReason,
    }));
  }

  /// Kirim pesan teks / foto di Live Chat Pesanan Online & PO Parsel.
  Future<void> sendOrderChat(
    PosOnlineOrder ord, {
    String message = '',
    Uint8List? photoBytes,
  }) async {
    var imgUrl = '';
    if (photoBytes != null && photoBytes.isNotEmpty) {
      imgUrl = await _supa.uploadOrderMedia(photoBytes, '${ord.id}_chat');
    }
    final cleanMsg = message.trim();
    if (cleanMsg.isEmpty && imgUrl.isEmpty) return;

    final sender = profile?.name ?? 'Kasir NutriFresh';
    await _supa.sendOrderChatRpc(
      orderId: ord.id,
      senderName: sender,
      message: cleanMsg.isNotEmpty ? cleanMsg : '📷 Mengirim foto',
      imageUrl: imgUrl,
    );
    unawaited(_supa.dispatchOrderPush({
      'order_id': ord.id,
      'order_code': ord.orderCode,
      'receipt_token': ord.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': ord.customerPhone,
      'event_type': 'chat',
      'sender_name': sender,
      'chat_text': cleanMsg.isNotEmpty ? cleanMsg : '📷 Foto baru dari kasir',
      'title': '💬 Pesan dari $sender (#${ord.orderCode})',
      'body': cleanMsg.isNotEmpty ? cleanMsg : 'Mengirim foto baru. Ketuk untuk melihat.',
    }));
    await refreshOrdersOnly();
  }

  /// Buat PO Parsel baru langsung dari POS Flutter.
  Future<PosParcelOrder> createParcelPo({
    required String customerName,
    required String customerPhone,
    String institution = '',
    required String deliveryDate,
    required String deliveryTime,
    required String parcelTitle,
    required int qty,
    required int unitPrice,
    required String deliveryMode,
    String recipientName = '',
    String address = '',
    String cardMessage = '',
    String notes = '',
    required String paymentStatus,
    int dpAmount = 0,
  }) async {
    final id = generatePosId('PO');
    final total = qty * unitPrice;
    final cleanDp = paymentStatus == 'Lunas'
        ? total
        : (paymentStatus == 'DP' ? dpAmount.clamp(0, total) : 0);
    final item = PosParcelOrderItem(
      title: parcelTitle.trim(),
      qty: qty,
      unitPrice: unitPrice,
      subtotal: total,
      deliveryMode: deliveryMode,
      cardMessage: cardMessage.trim(),
      notes: notes.trim(),
      destinations: [
        PosParcelDestination(
          recipientName: recipientName.trim().isEmpty ? customerName.trim() : recipientName.trim(),
          recipientPhone: normalizePhoneId(customerPhone),
          address: deliveryMode == 'Diambil' ? 'DIAMBIL DI TOKO' : address.trim(),
          qty: qty,
          cardMessage: cardMessage.trim(),
        ),
      ],
    );
    final po = PosParcelOrder(
      id: id,
      branchId: activeBranchId,
      orderCode: id,
      receiptToken: generateReceiptToken(),
      customerName: customerName.trim(),
      customerPhone: normalizePhoneId(customerPhone),
      institution: institution.trim(),
      source: 'pos',
      deliveryDate: deliveryDate,
      deliveryTime: deliveryTime,
      totalAmount: total,
      dpAmount: cleanDp,
      paymentStatus: paymentStatus,
      orderStatus: 'Dikonfirmasi',
      createdAt: DateTime.now().toUtc(),
      items: [item],
    );
    final saved = await _supa.persistParcelOrder(po, mirrorOnlineStatus: 'PO Dikonfirmasi');
    _replaceParcelOrderLocal(saved);
    unawaited(refreshOrdersOnly());
    return saved;
  }

  /// Buat PO Parsel Lanjutan: mendukung Multi-Item, Multi-Tujuan & Repeat Multi-Hari (`repeatDays`).
  Future<List<PosParcelOrder>> createParcelPoAdvanced({
    required String customerName,
    required String customerPhone,
    String institution = '',
    required DateTime firstDeliveryDate,
    required String deliveryTime,
    required List<PosParcelOrderItem> items,
    required String paymentStatus,
    int dpAmount = 0,
    int repeatDays = 1,
  }) async {
    if (items.isEmpty) {
      throw Exception('Tambahkan minimal 1 item paket parsel.');
    }
    final days = repeatDays.clamp(1, 7);
    final total = items.fold<int>(0, (s, e) => s + e.subtotal);
    final cleanDp = paymentStatus == 'Lunas'
        ? total
        : (paymentStatus == 'DP' ? dpAmount.clamp(0, total) : 0);
    final created = <PosParcelOrder>[];

    for (var d = 0; d < days; d++) {
      final delivDt = firstDeliveryDate.add(Duration(days: d));
      final id = generatePosId('PO');
      final po = PosParcelOrder(
        id: id,
        branchId: activeBranchId,
        orderCode: id,
        receiptToken: generateReceiptToken(),
        customerName: customerName.trim(),
        customerPhone: normalizePhoneId(customerPhone),
        institution: institution.trim(),
        source: 'pos',
        deliveryDate: todayStrWib(delivDt),
        deliveryTime: deliveryTime,
        totalAmount: total,
        dpAmount: cleanDp,
        paymentStatus: paymentStatus,
        orderStatus: 'Dikonfirmasi',
        createdAt: DateTime.now().toUtc(),
        items: items,
      );
      final saved = await _supa.persistParcelOrder(po, mirrorOnlineStatus: 'PO Dikonfirmasi');
      _replaceParcelOrderLocal(saved);
      created.add(saved);
    }
    unawaited(refreshOrdersOnly());
    return created;
  }

  /// Ubah PO Parsel existing (jadwal, pemesan, daftar paket, multi-tujuan & DP) + sinkron ke online order!
  Future<PosParcelOrder> updateParcelPo({
    required PosParcelOrder existing,
    required String customerName,
    required String customerPhone,
    String institution = '',
    required String deliveryDate,
    required String deliveryTime,
    required List<PosParcelOrderItem> items,
    required String paymentStatus,
    int dpAmount = 0,
  }) async {
    if (items.isEmpty) {
      throw Exception('Tambahkan minimal 1 item paket parsel.');
    }
    final total = items.fold<int>(0, (s, e) => s + e.subtotal);
    final cleanDp = paymentStatus == 'Lunas'
        ? total
        : (paymentStatus == 'DP' ? dpAmount.clamp(0, total) : 0);
    final finalPayStatus =
        cleanDp >= total && total > 0 ? 'Lunas' : paymentStatus;
    final saved = await _supa.persistParcelOrder(
      existing,
      patch: {
        'customerName': customerName.trim(),
        'customerPhone': normalizePhoneId(customerPhone),
        'institution': institution.trim(),
        'deliveryDate': deliveryDate.trim(),
        'deliveryTime': deliveryTime.trim(),
        'items': items.map((e) => e.toJson()).toList(),
        'totalAmount': total,
        'dpAmount': cleanDp,
        'paymentStatus': finalPayStatus,
      },
    );
    _replaceParcelOrderLocal(saved);
    unawaited(refreshOrdersOnly());
    return saved;
  }

  /// Centang / batalkan status terkirim untuk 1 alamat tujuan spesifik pada PO Parsel multi-tujuan.
  Future<PosParcelOrder> toggleParcelDestDelivered({
    required PosParcelOrder po,
    required int itemIdx,
    required int destIdx,
  }) async {
    if (itemIdx < 0 || itemIdx >= po.items.length) return po;
    final it = po.items[itemIdx];
    if (destIdx < 0 || destIdx >= it.destinations.length) return po;
    final nextDests = List<PosParcelDestination>.from(it.destinations);
    nextDests[destIdx] = nextDests[destIdx].copyWith(delivered: !nextDests[destIdx].delivered);
    final nextItems = List<PosParcelOrderItem>.from(po.items);
    nextItems[itemIdx] = PosParcelOrderItem(
      title: it.title,
      qty: it.qty,
      unitPrice: it.unitPrice,
      subtotal: it.subtotal,
      deliveryMode: it.deliveryMode,
      cardMessage: it.cardMessage,
      notes: it.notes,
      destinations: nextDests,
    );
    final saved = await _supa.persistParcelOrder(
      po,
      patch: {'items': nextItems.map((e) => e.toJson()).toList()},
    );
    _replaceParcelOrderLocal(saved);
    return saved;
  }

  /// Hapus permanen PO Parsel (khusus Owner / Kepala Toko).
  Future<void> deleteParcelPo(PosParcelOrder po) async {
    if (!canStoreMgmt) {
      throw Exception('Hapus permanen PO Parsel hanya untuk Owner atau Kepala Toko.');
    }
    await _supa.deleteParcelOrder(po.id);
    parcelOrders = parcelOrders.where((p) => p.id != po.id).toList();
    onlineOrders = onlineOrders.where((o) => o.id != po.id).toList();
    activeOnlineOrdersCount = _computeActiveOrdersBadge();
    unawaited(_supa.logAuditEventRpc(
      action: 'DELETE_PARCEL_PO',
      entityType: 'parcel_orders',
      entityId: po.id,
      summary: 'Hapus PO Parsel #${po.orderCode} (${po.customerName} • ${formatRupiah(po.totalAmount)})',
      reason: 'Hapus PO dari Tab Pesanan',
      actorName: profile?.name ?? 'Owner',
      actorRole: isStrictOwner ? 'Owner' : (profile?.role ?? 'Kepala Toko'),
      branchId: activeBranchId,
    ));
    notifyListeners();
  }

  /// Batalkan PO Parsel langsung (otomatis cerminkan status Dibatalkan ke online order & notif pelanggan).
  Future<void> cancelParcelPo(PosParcelOrder po, String reason) async {
    final cleanReason = reason.trim().isEmpty ? 'Dibatalkan oleh toko' : reason.trim();
    final saved = await _supa.persistParcelOrder(
      po,
      patch: {
        'orderStatus': 'Dibatalkan',
        'cancelReason': cleanReason,
        'cancelledAt': DateTime.now().toUtc().toIso8601String(),
        'cancelledBy': profile?.name ?? 'Kasir',
      },
      mirrorOnlineStatus: 'Dibatalkan',
      mirrorExtraPatch: {'cancelReason': cleanReason},
    );
    _replaceParcelOrderLocal(saved);
    unawaited(refreshOrdersOnly());
    if (po.customerPhone.isNotEmpty) {
      unawaited(_supa.dispatchOrderPush({
        'order_id': saved.id,
        'order_code': saved.orderCode,
        'receipt_token': saved.receiptToken,
        'branch_id': activeBranchId,
        'target_roles': ['customer'],
        'target_phone': saved.customerPhone,
        'event_type': 'order_status',
        'title': '❌ PO Parsel Dibatalkan • #${saved.orderCode}',
        'body': cleanReason,
      }));
    }
  }

  Future<PosParcelOrder> confirmParcelPo(PosParcelOrder po) async {
    final saved = await _supa.persistParcelOrder(
      po,
      patch: {'orderStatus': 'Dikonfirmasi'},
      mirrorOnlineStatus: 'PO Dikonfirmasi',
    );
    _replaceParcelOrderLocal(saved);
    unawaited(_supa.dispatchOrderPush({
      'order_id': saved.id,
      'order_code': saved.orderCode,
      'receipt_token': saved.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': saved.customerPhone,
      'event_type': 'order_status',
      'title': '✅ PO Parsel Dikonfirmasi! #${saved.orderCode}',
      'body': 'Jadwal ${saved.deliveryDate} ${saved.deliveryTime} sudah tercatat di NutriFresh.',
    }));
    return saved;
  }

  Future<PosParcelOrder> markParcelPoAssembled(
    PosParcelOrder po, {
    Uint8List? photoBytes,
  }) async {
    var photoUrl = po.parcelPhotoUrl;
    if (photoBytes != null && photoBytes.isNotEmpty) {
      photoUrl = await _supa.uploadOrderMedia(photoBytes, '${po.id}_parcel');
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final saved = await _supa.persistParcelOrder(
      po,
      patch: {
        'assembledVerified': true,
        'assembledAt': nowIso,
        'assembledBy': profile?.name ?? 'Kasir',
        'orderStatus': 'Selesai Dirakit',
        if (photoUrl.isNotEmpty) 'parcelPhotoUrl': photoUrl,
      },
      mirrorOnlineStatus: 'PO Selesai Dirakit',
      mirrorExtraPatch: {
        'assembledVerified': true,
        'assembledAt': nowIso,
        if (photoUrl.isNotEmpty) 'parcelPhotoUrl': photoUrl,
        if (photoUrl.isNotEmpty) 'weighPhotoUrl': photoUrl,
      },
    );
    _replaceParcelOrderLocal(saved);
    unawaited(_supa.dispatchOrderPush({
      'order_id': saved.id,
      'order_code': saved.orderCode,
      'receipt_token': saved.receiptToken,
      'branch_id': activeBranchId,
      'target_roles': ['customer'],
      'target_phone': saved.customerPhone,
      'event_type': 'order_status',
      'title': '🎁 Parsel Selesai Dirakit! #${saved.orderCode}',
      'body': 'Parsel Anda sudah rapi & siap sesuai jadwal (${saved.deliveryDate} ${saved.deliveryTime}).',
    }));
    unawaited(refreshOrdersOnly());
    return saved;
  }

  Future<PosParcelOrder> updateParcelPoPayment(
    PosParcelOrder po, {
    required String paymentStatus,
    required int dpAmount,
  }) async {
    final cleanDp = paymentStatus == 'Lunas'
        ? po.totalAmount
        : (paymentStatus == 'DP' ? dpAmount.clamp(0, po.totalAmount) : 0);
    final finalPayStatus =
        cleanDp >= po.totalAmount && po.totalAmount > 0 ? 'Lunas' : paymentStatus;
    final saved = await _supa.persistParcelOrder(
      po,
      patch: {'paymentStatus': finalPayStatus, 'dpAmount': cleanDp},
    );
    _replaceParcelOrderLocal(saved);
    return saved;
  }

  Future<void> printOrderShippingLabel(PosOnlineOrder ord) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Pilih & hubungkan printer Bluetooth terlebih dahulu.');
    }
    final bytes = EscPosBuilder.buildShippingLabel(
      order: ord,
      settings: _effectivePrintSettings,
      branchName: activeBranch.name,
    );
    await PosPrinterBridge.printBytes(address: p.address, bytes: bytes);
  }

  Future<void> printParcelPoStickers(PosParcelOrder po) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Pilih & hubungkan printer Bluetooth terlebih dahulu.');
    }
    final bytes = EscPosBuilder.buildPoSticker(
      po: po,
      settings: _effectivePrintSettings,
      branchName: activeBranch.name,
    );
    await PosPrinterBridge.printBytes(address: p.address, bytes: bytes);
  }

  void _replaceOnlineOrderLocal(PosOnlineOrder updated) {
    final next = List<PosOnlineOrder>.from(onlineOrders);
    final idx = next.indexWhere((o) => o.id == updated.id);
    if (idx >= 0) {
      next[idx] = updated;
    } else {
      next.insert(0, updated);
    }
    onlineOrders = next;
    activeOnlineOrdersCount = _computeActiveOrdersBadge();
    notifyListeners();
  }

  void _replaceParcelOrderLocal(PosParcelOrder updated) {
    final next = List<PosParcelOrder>.from(parcelOrders);
    final idx = next.indexWhere((p) => p.id == updated.id);
    if (idx >= 0) {
      next[idx] = updated;
    } else {
      next.insert(0, updated);
    }
    parcelOrders = next;
    activeOnlineOrdersCount = _computeActiveOrdersBadge();
    notifyListeners();
  }

  Future<void> saveMapApiKeys({
    required String tomtomApiKey,
    String? googleMapsApiKey,
  }) async {
    if (!isStrictOwner) {
      throw Exception('Buka PIN Owner terlebih dahulu untuk mengubah API Key Peta.');
    }
    final patch = <String, dynamic>{
      'tomtomApiKey': tomtomApiKey.trim(),
      if (googleMapsApiKey != null) 'googleMapsApiKey': googleMapsApiKey.trim(),
    };
    final fresh = await _supa.patchStoreSettings(patch);
    settings = fresh;
    notifyListeners();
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
        transferActiveBank: settings.transferActiveBank,
        bankTransferInfo: settings.bankTransferInfo,
        branches: settings.branches,
      );

  Future<void> printSalesReceipt(PosTransaction tx) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Printer Bluetooth belum dipilih. Ketuk ikon printer di atas.');
    }
    final br = activeBranch;
    final logoBytes = await EscPosBuilder.loadLogoRasterBytes(thermalWidth: thermalWidth);
    final bytes = EscPosBuilder.buildSalesReceipt(
      tx: tx,
      settings: _effectivePrintSettings,
      branchName: br.name,
      branchAddress: br.address.isNotEmpty ? br.address : settings.storeAddress,
      branchWa: br.waNumber.isNotEmpty ? br.waNumber : settings.waNumber,
      logoRasterBytes: logoBytes,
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
    final logoBytes = await EscPosBuilder.loadLogoRasterBytes(thermalWidth: thermalWidth);
    final bytes = EscPosBuilder.buildShiftClosingReceipt(
      log: log,
      settings: _effectivePrintSettings,
      branchName: activeBranch.name,
      logoRasterBytes: logoBytes,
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

  Future<void> printRawThermalBytes(Uint8List bytes) async {
    final p = savedPrinter;
    if (p == null) {
      throw Exception('Pilih printer Bluetooth terlebih dahulu di menu Printer.');
    }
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
    final logoBytes = await EscPosBuilder.loadLogoRasterBytes(thermalWidth: thermalWidth);
    final bytes = EscPosBuilder.buildTestPrint(
      printerName: p.name,
      thermalWidth: thermalWidth,
      storeName: settings.storeName,
      logoRasterBytes: logoBytes,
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
    _fcmMsgSub?.cancel();
    _fcmTokenSub?.cancel();
    _offlineFlushTimer?.cancel();
    _undoCartTimer?.cancel();
    _rtChannel?.unsubscribe();
    super.dispose();
  }
}
