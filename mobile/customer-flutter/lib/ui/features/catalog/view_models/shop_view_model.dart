import 'package:flutter/foundation.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../data/repositories/shop_repository.dart';
import '../../../../data/services/catalog_service.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';

/// ViewModel utama v2.0 (semua gelombang):
/// - Multi-cabang (`branches[]`, `nf_branch_inventory`, auto-pilih cabang terdekat, stok cabang lain).
/// - Katalog bersih + kategori `Durian` musiman & `Potong`, `countByMood`, banner terjadwal.
/// - Validasi `voucher.minSpend`, idempotency key stabil per retry, `customer_save_location` koordinat pin.
/// - Silent background polling pesanan (`refreshOrders(silent: true)`), bukti bayar & foto chat, konfirmasi Ojol,
///   Resi Digital, Pesan Ulang (buah & parsel), `reducedMotion`, draft tamu, dan broadcast promo.
class ShopViewModel extends ChangeNotifier {
  ShopViewModel({required ShopRepository repository})
      : _repository = repository;

  final ShopRepository _repository;

  bool _isLoadingCatalog = true;
  bool get isLoadingCatalog => _isLoadingCatalog;

  String? _catalogError;
  String? get catalogError => _catalogError;

  List<CatalogProduct> _baseProducts = const [];
  List<CatalogProduct> _products = const [];
  List<CatalogProduct> get allProducts => _products;

  // branchId -> (productId -> override map)
  final Map<String, Map<String, Map<String, dynamic>>> _branchInv = {};

  StoreSettings _settings = const StoreSettings();
  StoreSettings get settings => _settings;

  String _activeBranchId = 'cabang-1';
  StoreBranch get activeBranch {
    final list = _settings.effectiveBranches;
    for (final b in list) {
      if (b.id.toLowerCase() == _activeBranchId.toLowerCase()) return b;
    }
    return list.first;
  }

  List<StoreBranch> get branches => _settings.effectiveBranches;

  String _activeCategoryKey = 'all';
  String get activeCategoryKey => _activeCategoryKey;

  NfCategoryMood get activeMood => NfCategoryMood.fromKey(_activeCategoryKey);

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  List<CartItem> _cart = const [];
  List<CartItem> get cart => _cart;

  String _sessionToken = '';
  bool get hasCloudSession => _sessionToken.isNotEmpty;

  List<SavedAddress> _addresses = const [];
  List<SavedAddress> get addresses => _addresses;

  String? _selectedAddressId;

  SavedAddress? get selectedAddress {
    if (_addresses.isEmpty) return null;
    if (_selectedAddressId != null) {
      for (final a in _addresses) {
        if (a.id == _selectedAddressId) return a;
      }
    }
    for (final a in _addresses) {
      if (a.isDefault) return a;
    }
    return _addresses.first;
  }

  List<OnlineOrderSummary> _orders = const [];
  List<OnlineOrderSummary> get orders => _orders;

  bool _isLoadingOrders = false;
  bool get isLoadingOrders => _isLoadingOrders;

  List<MemberVoucher> _vouchers = const [];
  List<MemberVoucher> get vouchers => _vouchers;

  List<MemberVoucher> _allVouchers = const [];
  List<MemberVoucher> get allVouchers => _allVouchers;

  List<PointReward> _rewards = const [];
  List<PointReward> get rewards => _rewards;

  List<PointLedgerEntry> _pointLedger = const [];
  List<PointLedgerEntry> get pointLedger => _pointLedger;

  bool _needsMemberRelogin = false;
  bool get needsMemberRelogin => _needsMemberRelogin;

  List<AppNotificationItem> _notifications = const [];
  List<AppNotificationItem> get notifications => _notifications;
  int get unreadNotificationCount =>
      _notifications.where((n) => !n.read).length;

  List<OrderReview> _reviews = const [];
  List<OrderReview> get reviews => _reviews;

  final Map<String, String> _lastOrderStatuses = {};

  MemberVoucher? _selectedVoucher;
  MemberVoucher? get selectedVoucher => _selectedVoucher;

  bool _isSubmittingOrder = false;
  bool get isSubmittingOrder => _isSubmittingOrder;

  String _pendingOrderSig = '';
  String _pendingOrderIdemKey = '';
  String _pendingParcelSig = '';
  String _pendingParcelIdemKey = '';

  int get cartItemCount => _cart.length;

  int get cartSubtotal =>
      _cart.fold<int>(0, (sum, item) => sum + item.subtotal);

  bool get isSelectedVoucherEligible {
    final v = _selectedVoucher;
    if (v == null || v.discountRp <= 0) return false;
    return v.minSpend <= 0 || cartSubtotal >= v.minSpend;
  }

  int get voucherDiscount {
    final v = _selectedVoucher;
    if (v == null || v.discountRp <= 0) return 0;
    if (v.minSpend > 0 && cartSubtotal < v.minSpend) return 0;
    return v.discountRp > cartSubtotal ? cartSubtotal : v.discountRp;
  }

  int get cartEstimatedTotal {
    final t = cartSubtotal - voucherDiscount;
    return t < 0 ? 0 : t;
  }

  int get effectiveFreeShippingMinOrder {
    final b = activeBranch.freeShippingMinOrder;
    return b > 0 ? b : _settings.freeShippingMinOrder;
  }

  /// Quote ongkir otomatis dari pin alamat terpilih ke cabang aktif.
  ShippingQuote? get activeShippingQuote {
    final addr = selectedAddress;
    if (addr == null || !addr.hasPin) return null;
    final straight = activeBranch.distanceKmFrom(addr.lat!, addr.lng!);
    final roadKm = (straight * 1.28).clamp(0.1, 200.0);
    return activeBranch.estimateShipping(roadKm, cartEstimatedTotal);
  }

  bool get hasDurianInStock => _products.any((p) => p.isDurian);
  bool get hasObralStock => _products.any((p) => p.isPromo);

  List<PromoBannerSlide> get activePromoSlides {
    if (!_settings.promoActive) return const [];
    final obralOk = hasObralStock;
    return _settings.promoSlides
        .where((s) => s.isVisibleNow(hasObralStock: obralOk))
        .toList(growable: false);
  }

  List<CatalogProduct> get promoProducts =>
      _products.where((p) => p.isPromo).toList(growable: false);

  List<CatalogProduct> get filteredProducts {
    final q = _searchQuery.trim().toLowerCase();
    return _products.where((p) {
      if (q.isNotEmpty) {
        final hay =
            '${p.cleanName} ${p.category} ${p.description}'.toLowerCase();
        return hay.contains(q);
      }
      if (_activeCategoryKey != 'all') {
        if (_activeCategoryKey == 'promo' && !p.isPromo) return false;
        if (_activeCategoryKey == 'durian' && !p.isDurian) return false;
        if (_activeCategoryKey == 'potong' && !p.isCutFruit) return false;
        if (_activeCategoryKey != 'promo' &&
            _activeCategoryKey != 'durian' &&
            _activeCategoryKey != 'potong' &&
            p.moodKey != _activeCategoryKey) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  int countByMood(String key) {
    if (key == 'all') return _products.length;
    if (key == 'promo') return _products.where((p) => p.isPromo).length;
    if (key == 'durian') return _products.where((p) => p.isDurian).length;
    if (key == 'potong') return _products.where((p) => p.isCutFruit).length;
    return _products.where((p) => p.moodKey == key).length;
  }

  /// Cari cabang lain yang punya stok produk matching saat pencarian di cabang aktif kosong.
  List<(StoreBranch, double, int)> otherBranchesWithQuery(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || branches.length < 2) return const [];
    final addr = selectedAddress;
    final out = <(StoreBranch, double, int)>[];
    for (final br in branches) {
      if (br.id == activeBranch.id) continue;
      final ovMap = _branchInv[br.id.toLowerCase()];
      if (ovMap == null || ovMap.isEmpty) continue;
      var hits = 0;
      for (final p in _baseProducts) {
        if (!p.cleanName.toLowerCase().contains(q)) continue;
        final ov = ovMap[p.id];
        final stock = ov != null && ov['stock'] is num
            ? (ov['stock'] as num).toDouble()
            : p.stock;
        final active = ov == null ? true : ov['active'] != false;
        if (active && (stock > 0 || p.isParcel || p.isJuice)) hits++;
      }
      if (hits > 0) {
        final dist = (addr != null && addr.hasPin)
            ? br.distanceKmFrom(addr.lat!, addr.lng!)
            : 0.0;
        out.add((br, dist, hits));
      }
    }
    out.sort((a, b) => a.$2.compareTo(b.$2));
    return out;
  }

  Future<void> initialize({
    MemberAccount? member,
    String memberPhone = '',
    String sessionToken = '',
  }) async {
    final effPhone = member?.phone ?? memberPhone;
    _sessionToken = sessionToken.trim();
    _cart = await _repository.loadCart();
    _addresses = await _repository.loadAddresses(member: member);
    _selectedAddressId = await _repository.loadSelectedAddressId();
    _notifications = await _repository.readNotifications();
    _reviews = await _repository.readReviews();
    final savedBranch = await _repository.readActiveBranchId();
    if (savedBranch != null && savedBranch.isNotEmpty) {
      _activeBranchId = savedBranch;
    }
    if (effPhone.isEmpty) {
      _vouchers = const [];
      _allVouchers = const [];
      _rewards = const [];
      _pointLedger = const [];
      _selectedVoucher = null;
    }
    notifyListeners();
    await Future.wait([
      refreshCatalog(),
      refreshOrders(phone: effPhone),
      if (effPhone.isNotEmpty)
        syncMemberPortal(phone: effPhone, sessionToken: _sessionToken),
      loadPublicRewardsFallback(),
    ]);
  }

  void _rebuildEffectiveProducts() {
    final ovMap = _branchInv[activeBranch.id.toLowerCase()];
    if (ovMap == null || ovMap.isEmpty) {
      _products = _baseProducts
          .where((p) => p.isVisibleInCatalog)
          .toList(growable: false);
      return;
    }
    final next = <CatalogProduct>[];
    for (final p in _baseProducts) {
      final ov = ovMap[p.id];
      if (ov == null) {
        if (p.isVisibleInCatalog) next.add(p);
        continue;
      }
      if (ov['active'] == false) continue;
      final ovPrice =
          ov['price'] is num ? (ov['price'] as num).toDouble() : null;
      final ovStock =
          ov['stock'] is num ? (ov['stock'] as num).toDouble() : null;
      final merged = p.withBranchOverride(
        priceOverride: ovPrice,
        stockOverride: ovStock,
      );
      if (merged.isVisibleInCatalog) next.add(merged);
    }
    _products = next;
  }

  Future<void> selectBranch(String branchId) async {
    _activeBranchId = branchId.trim();
    _rebuildEffectiveProducts();
    notifyListeners();
    await _repository.saveActiveBranchId(_activeBranchId);
  }

  Future<void> loadPublicRewardsFallback() async {
    try {
      final list = await _repository.loadPublicRewards();
      if (list.isNotEmpty && _rewards.isEmpty) {
        _rewards = list;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<bool> registerPushDevice({
    required String token,
    String customerPhone = '',
  }) =>
      _repository.registerPushDevice(
        token: token,
        customerPhone: customerPhone,
        branchId: activeBranch.id,
      );

  Future<MemberAccount?> syncMemberPortal({
    required String phone,
    String sessionToken = '',
  }) async {
    final tok = sessionToken.isNotEmpty ? sessionToken : _sessionToken;
    if (tok.isNotEmpty) _sessionToken = tok;
    final res = await _repository.syncMemberPortal(
      phone: phone,
      sessionToken: tok,
    );
    // Bila jaringan gagal sementara (res == null), pertahankan data lokal agar tidak berkedip hilang!
    if (res == null) return null;
    if (res.unauthorized) {
      _needsMemberRelogin = true;
      await loadPublicRewardsFallback();
      notifyListeners();
      return null;
    }
    _needsMemberRelogin = false;
    _vouchers = res.vouchers;
    _allVouchers = res.allVouchers;
    if (res.rewards.isNotEmpty) {
      _rewards = res.rewards;
    } else {
      await loadPublicRewardsFallback();
    }
    _pointLedger = res.pointLedger;
    if (res.pointConfig.isNotEmpty) {
      int toInt(dynamic v, int fb) =>
          v is num ? v.round() : int.tryParse('$v') ?? fb;
      _settings = _settings.withPointConfig(
        rpPerPoint: toInt(res.pointConfig['rpPerPoint'], _settings.pointsRpPerPoint),
        redeemUnitPoints: toInt(
          res.pointConfig['redeemUnitPoints'],
          _settings.pointsRedeemUnit,
        ),
        redeemUnitRp: toInt(
          res.pointConfig['redeemUnitRp'],
          _settings.pointsRedeemRp,
        ),
      );
    }
    if (_selectedVoucher != null &&
        !_vouchers.any((v) => v.voucherCode == _selectedVoucher!.voucherCode)) {
      _selectedVoucher = null;
    }
    if (res.member != null) {
      _addresses = await _repository.loadAddresses(member: res.member);
      if (_addresses.isNotEmpty) {
        await _repository.saveAddresses(addresses: _addresses);
      }
    }
    notifyListeners();
    return res.member;
  }

  Future<void> refreshCatalog() async {
    _isLoadingCatalog = _products.isEmpty;
    _catalogError = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _repository.loadProducts(),
        _repository.loadStoreSettings().catchError((_) => const StoreSettings()),
      ]);
      _baseProducts = (results[0] as List<CatalogProduct>)
          .where((p) => !p.isSupplyOrPackaging)
          .toList(growable: false);
      _settings = results[1] as StoreSettings;

      if (_settings.effectiveBranches.length >= 2) {
        final brRows = await _repository.fetchBranchInventory('ALL');
        _branchInv.clear();
        for (final r in brRows) {
          final bid = '${r['branch_id'] ?? ''}'.trim().toLowerCase();
          final pid = '${r['product_id'] ?? ''}'.trim();
          if (bid.isEmpty || pid.isEmpty) continue;
          _branchInv.putIfAbsent(bid, () => {})[pid] = r;
        }
      }
      _rebuildEffectiveProducts();
    } catch (_) {
      if (_products.isEmpty) {
        _catalogError = 'Belum bisa memuat katalog dari server.';
      }
    } finally {
      _isLoadingCatalog = false;
      notifyListeners();
    }
  }

  Future<void> refreshOrders({String phone = '', bool silent = false}) async {
    if (!silent && _orders.isEmpty) {
      _isLoadingOrders = true;
      notifyListeners();
    }
    try {
      final res = await _repository.loadMyOrders(
        phone: phone,
        sessionToken: _sessionToken,
      );
      final hadPrev = _lastOrderStatuses.isNotEmpty;
      for (final ord in res.orders) {
        final prevStatus = _lastOrderStatuses[ord.orderCode];
        if (hadPrev && prevStatus != null && prevStatus != ord.status) {
          _pushNotification(
            AppNotificationItem(
              id: 'ord_${ord.orderCode}_${DateTime.now().millisecondsSinceEpoch}',
              title: 'Pesanan #${ord.orderCode}',
              body: 'Status berubah: $prevStatus → ${ord.status}',
              createdAt: DateTime.now().toIso8601String(),
              type: 'order',
              refCode: ord.orderCode,
            ),
          );
        }
        _lastOrderStatuses[ord.orderCode] = ord.status;
      }
      _orders = res.orders;
      if (res.paymentInfo.isNotEmpty) {
        _settings = _settings.mergePaymentInfo(res.paymentInfo);
      }
    } catch (_) {
      // Pertahankan daftar lama bila jaringan sementara putus.
    } finally {
      if (_isLoadingOrders) _isLoadingOrders = false;
      notifyListeners();
    }
  }

  Future<void> refreshVouchers(String phone) async {
    await syncMemberPortal(phone: phone, sessionToken: _sessionToken);
  }

  void selectCategory(String key) {
    if (_activeCategoryKey == key) return;
    _activeCategoryKey = key;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void selectVoucher(MemberVoucher? voucher) {
    _selectedVoucher = voucher;
    notifyListeners();
  }

  CartItem? findInCart(String productId) {
    for (final item in _cart) {
      if (item.productId == productId) return item;
    }
    return null;
  }

  CatalogProduct? findProduct(String productId) {
    for (final p in _products) {
      if (p.id == productId) return p;
    }
    return null;
  }

  Future<void> upsertCartItem(CartItem nextItem) async {
    final next = List<CartItem>.from(_cart);
    final idx = next.indexWhere((e) => e.productId == nextItem.productId);
    if (nextItem.qty <= 0) {
      if (idx >= 0) next.removeAt(idx);
    } else if (idx >= 0) {
      next[idx] = nextItem;
    } else {
      next.add(nextItem);
    }
    _cart = next;
    notifyListeners();
    await _repository.saveCart(_cart);
  }

  Future<void> removeCartItem(String productId) async {
    _cart = _cart.where((e) => e.productId != productId).toList(growable: false);
    notifyListeners();
    await _repository.saveCart(_cart);
  }

  Future<void> quickAdd(CatalogProduct product) async {
    final existing = findInCart(product.id);
    final step = product.unit.toLowerCase() == 'gram' ? 250.0 : 1.0;
    final nextQty = existing != null
        ? existing.qty + step
        : product.defaultOrderQty;
    await upsertCartItem(
      CartItem(
        productId: product.id,
        name: product.cleanName,
        category: product.category,
        unit: product.unit,
        price: product.price,
        qty: nextQty,
        imgUrl: product.imgUrl,
        bundleQty: product.bundleQty,
        bundlePrice: product.bundlePrice,
        weightPref: existing?.weightPref ?? 'Boleh lebih dikit',
        itemNote: existing?.itemNote ?? '',
      ),
    );
  }

  Future<void> stepCartItem(String productId, int delta) async {
    final existing = findInCart(productId);
    if (existing == null) return;
    final step = existing.unit.toLowerCase() == 'gram' ? 250.0 : 1.0;
    await upsertCartItem(existing.copyWith(qty: existing.qty + (delta * step)));
  }

  Future<void> clearCart() async {
    _cart = const [];
    _selectedVoucher = null;
    notifyListeners();
    await _repository.saveCart(_cart);
  }

  /// Pesan ulang item buah reguler dari riwayat pesanan (skip yang sedang kosong).
  Future<(int added, int skipped)> reorderRegularItems(
    OnlineOrderSummary order,
  ) async {
    var added = 0;
    var skipped = 0;
    for (final line in order.lineItems) {
      final match = _products.where(
        (p) => p.cleanName.toLowerCase() == line.name.toLowerCase(),
      );
      if (match.isEmpty) {
        skipped++;
        continue;
      }
      final prod = match.first;
      final clamped = (prod.stock > 0 && !prod.isJuice && !prod.isParcel)
          ? line.qty.clamp(1.0, prod.stock)
          : line.qty;
      await upsertCartItem(
        CartItem(
          productId: prod.id,
          name: prod.cleanName,
          category: prod.category,
          unit: prod.unit,
          price: prod.price,
          qty: clamped,
          imgUrl: prod.imgUrl,
          bundleQty: prod.bundleQty,
          bundlePrice: prod.bundlePrice,
          weightPref: 'Paling mendekati',
          itemNote: line.note,
        ),
      );
      added++;
    }
    return (added, skipped);
  }

  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    double biasLat = -7.705366,
    double biasLng = 109.014959,
  }) =>
      _repository.searchPlaces(
        query,
        biasLat: biasLat,
        biasLng: biasLng,
        googleApiKey: _settings.googleMapsApiKey,
      );

  Future<String?> reverseGeocode(double lat, double lng) =>
      _repository.reverseGeocode(
        lat,
        lng,
        googleApiKey: _settings.googleMapsApiKey,
      );

  List<CatalogProduct> relatedProducts(CatalogProduct product, {int max = 6}) {
    return _products
        .where((p) => p.id != product.id && p.category == product.category)
        .take(max)
        .toList(growable: false);
  }

  Future<String> submitParcelOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    String institution = '',
    String note = '',
    String paymentPlan = 'Konfirmasi WA',
  }) async {
    final sig = '$customerPhone|${items.length}|$paymentPlan|${items.fold<int>(0, (s, e) => s + ((e['subtotal'] as num?)?.round() ?? 0))}';
    if (_pendingParcelSig != sig || _pendingParcelIdemKey.isEmpty) {
      _pendingParcelSig = sig;
      _pendingParcelIdemKey = 'PO-${DateTime.now().millisecondsSinceEpoch}';
    }
    _isSubmittingOrder = true;
    notifyListeners();
    try {
      final code = await _repository.submitParcelOrder(
        customerName: customerName,
        customerPhone: customerPhone,
        items: items,
        institution: institution,
        note: note,
        paymentPlan: paymentPlan,
        branchId: activeBranch.id,
        idempotencyKey: _pendingParcelIdemKey,
      );
      _pendingParcelSig = '';
      _pendingParcelIdemKey = '';
      await refreshOrders(phone: customerPhone, silent: true);
      return code;
    } finally {
      _isSubmittingOrder = false;
      notifyListeners();
    }
  }

  Future<void> selectAddress(String id) async {
    _selectedAddressId = id;
    notifyListeners();
    await _repository.saveSelectedAddressId(id);
  }

  /// Auto-pilih cabang terdekat jika multi-cabang & alamat memiliki pin koordinat.
  void _autoPickNearestBranch(SavedAddress addr) {
    if (branches.length < 2 || !addr.hasPin) return;
    StoreBranch best = branches.first;
    double bestDist = best.distanceKmFrom(addr.lat!, addr.lng!);
    for (final b in branches.skip(1)) {
      final d = b.distanceKmFrom(addr.lat!, addr.lng!);
      if (d < bestDist) {
        best = b;
        bestDist = d;
      }
    }
    _activeBranchId = best.id;
    _rebuildEffectiveProducts();
  }

  Future<void> saveAddress(SavedAddress entry, {String phone = ''}) async {
    final next = List<SavedAddress>.from(_addresses);
    if (entry.isDefault || next.isEmpty) {
      for (var i = 0; i < next.length; i++) {
        next[i] = next[i].copyWith(isDefault: false);
      }
    }
    final normalized = next.isEmpty ? entry.copyWith(isDefault: true) : entry;
    final idx = next.indexWhere((a) => a.id == normalized.id);
    if (idx >= 0) {
      next[idx] = normalized;
    } else if (normalized.isDefault) {
      next.insert(0, normalized);
    } else {
      next.add(normalized);
    }
    if (!next.any((a) => a.isDefault) && next.isNotEmpty) {
      next[0] = next[0].copyWith(isDefault: true);
    }
    _addresses = next.take(12).toList(growable: false);
    _selectedAddressId = normalized.id;
    _autoPickNearestBranch(normalized);
    notifyListeners();
    await Future.wait([
      _repository.saveAddresses(
        addresses: _addresses,
        phone: phone,
        sessionToken: _sessionToken,
      ),
      _repository.saveSelectedAddressId(normalized.id),
      _repository.saveActiveBranchId(_activeBranchId),
    ]);
  }

  Future<void> setPrimaryAddress(String id, {String phone = ''}) async {
    final next = _addresses
        .map((a) => a.copyWith(isDefault: a.id == id))
        .toList(growable: false);
    _addresses = next;
    _selectedAddressId = id;
    final chosen = selectedAddress;
    if (chosen != null) _autoPickNearestBranch(chosen);
    notifyListeners();
    await Future.wait([
      _repository.saveAddresses(
        addresses: _addresses,
        phone: phone,
        sessionToken: _sessionToken,
      ),
      _repository.saveSelectedAddressId(id),
    ]);
  }

  Future<void> deleteAddress(String id, {String phone = ''}) async {
    final next = _addresses.where((a) => a.id != id).toList(growable: false);
    if (next.isNotEmpty && !next.any((a) => a.isDefault)) {
      next[0] = next[0].copyWith(isDefault: true);
    }
    _addresses = next;
    if (_selectedAddressId == id) {
      _selectedAddressId = next.isNotEmpty ? next.first.id : null;
    }
    notifyListeners();
    await Future.wait([
      _repository.saveAddresses(
        addresses: _addresses,
        phone: phone,
        sessionToken: _sessionToken,
      ),
      _repository.saveSelectedAddressId(_selectedAddressId ?? ''),
    ]);
  }

  Future<void> approveCodOrder(
    OnlineOrderSummary ord, {
    String phone = '',
  }) async {
    await _repository.approveCodOrder(
      orderId: ord.orderId.isNotEmpty ? ord.orderId : ord.orderCode,
      token: ord.receiptToken,
    );
    await refreshOrders(phone: phone, silent: true);
  }

  Future<bool> confirmOjolReceived(
    OnlineOrderSummary ord, {
    String phone = '',
  }) async {
    final ok = await _repository.confirmCustomerReceived(
      orderId: ord.orderId.isNotEmpty ? ord.orderId : ord.orderCode,
      token: ord.receiptToken,
    );
    if (ok) await refreshOrders(phone: phone, silent: true);
    return ok;
  }

  Future<bool> shareOrderCustomerPin({
    required OnlineOrderSummary order,
    required double lat,
    required double lng,
    String phone = '',
  }) async {
    final ok = await _repository.saveOrderCustomerLocation(
      orderId: order.orderId.isNotEmpty ? order.orderId : order.orderCode,
      token: order.receiptToken,
      lat: lat,
      lng: lng,
    );
    if (ok) await refreshOrders(phone: phone, silent: true);
    return ok;
  }

  Future<String> uploadMediaImage({
    required Uint8List bytes,
    required String folder,
  }) =>
      _repository.uploadMediaImage(bytes: bytes, folder: folder);

  Future<void> uploadOrderProof({
    required OnlineOrderSummary order,
    required Uint8List bytes,
    String phone = '',
  }) async {
    final url = await _repository.uploadMediaImage(
      bytes: bytes,
      folder: 'proofs',
    );
    await _repository.uploadOrderProof(
      orderId: order.orderId.isNotEmpty ? order.orderId : order.orderCode,
      token: order.receiptToken,
      proofUrl: url,
      paymentMethod: order.paymentMethod,
    );
    await refreshOrders(phone: phone, silent: true);
  }

  Future<List<OrderChatMessage>> sendOrderChat({
    required OnlineOrderSummary order,
    required String message,
    String senderName = '',
    String imageUrl = '',
  }) async {
    final oid = order.orderId.isNotEmpty ? order.orderId : order.orderCode;
    final updated = await _repository.sendOrderChat(
      orderId: oid,
      token: order.receiptToken,
      message: message,
      senderName: senderName,
      imageUrl: imageUrl,
    );
    if (updated.isNotEmpty) {
      _orders = _orders.map((o) {
        if (o.orderCode != order.orderCode) return o;
        return OnlineOrderSummary(
          orderId: o.orderId,
          orderCode: o.orderCode,
          receiptToken: o.receiptToken,
          status: o.status,
          total: o.total,
          shippingFee: o.shippingFee,
          paymentMethod: o.paymentMethod,
          deliveryMode: o.deliveryMode,
          createdAt: o.createdAt,
          cashierNote: o.cashierNote,
          itemCount: o.itemCount,
          address: o.address,
          itemSummaries: o.itemSummaries,
          lineItems: o.lineItems,
          orderChat: updated,
          weighPhotoUrl: o.weighPhotoUrl,
          paymentProofUrl: o.paymentProofUrl,
          deliveryProofUrl: o.deliveryProofUrl,
          courierName: o.courierName,
          courierLat: o.courierLat,
          courierLng: o.courierLng,
          courierUpdatedAt: o.courierUpdatedAt,
          customerLat: o.customerLat,
          customerLng: o.customerLng,
          trackingUrl: o.trackingUrl,
          voidReason: o.voidReason,
          voucherCode: o.voucherCode,
          discountRp: o.discountRp,
          statusUpdatedAt: o.statusUpdatedAt,
        );
      }).toList(growable: false);
      notifyListeners();
    }
    return updated;
  }

  Future<Map<String, dynamic>> fetchPublicReceipt(OnlineOrderSummary order) =>
      _repository.fetchPublicReceipt(
        refId: order.orderCode.isNotEmpty ? order.orderCode : order.orderId,
        token: order.receiptToken,
      );

  Future<MemberAccount?> redeemReward({
    required String phone,
    required String rewardId,
  }) async {
    await _repository.redeemReward(
      phone: phone,
      rewardId: rewardId,
      sessionToken: _sessionToken,
    );
    return syncMemberPortal(phone: phone, sessionToken: _sessionToken);
  }

  Future<MemberAccount?> updateMemberProfile({
    required String phone,
    required String name,
    String address = '',
    String addressNote = '',
    String currentPin = '',
    String newPin = '',
  }) async {
    await _repository.updateMemberProfile(
      phone: phone,
      name: name,
      address: address,
      addressNote: addressNote,
      currentPin: currentPin,
      newPin: newPin,
      sessionToken: _sessionToken,
    );
    return syncMemberPortal(phone: phone, sessionToken: _sessionToken);
  }

  Future<void> setReducedMotion(bool enabled) async {
    NfMotion.reducedMotion = enabled;
    notifyListeners();
    await _repository.saveReducedMotion(enabled);
  }

  Future<void> saveGuestDraft(String name, String phone) =>
      _repository.saveGuestDraft(name: name, phone: phone);

  Future<Map<String, String>> readGuestDraft() => _repository.readGuestDraft();

  Future<void> markBroadcastSeen(String title) =>
      _repository.saveSeenBroadcastTitle(title);

  Future<String> readSeenBroadcastTitle() =>
      _repository.readSeenBroadcastTitle();

  Future<void> recordIncomingNotification(AppNotificationItem item) =>
      _pushNotification(item);

  Future<void> _pushNotification(AppNotificationItem item) async {
    if (_notifications.any((n) => n.id == item.id)) return;
    _notifications = [item, ..._notifications].take(50).toList(growable: false);
    notifyListeners();
    await _repository.saveNotifications(_notifications);
  }

  Future<void> recordBroadcastNotification(BroadcastPromo bc) async {
    await _pushNotification(
      AppNotificationItem(
        id: 'promo_${bc.title.hashCode}',
        title: bc.title,
        body: bc.body,
        createdAt: DateTime.now().toIso8601String(),
        type: 'promo',
      ),
    );
  }

  Future<void> markAllNotificationsRead() async {
    _notifications = _notifications
        .map((n) => n.read ? n : n.copyWith(read: true))
        .toList(growable: false);
    notifyListeners();
    await _repository.saveNotifications(_notifications);
  }

  Future<void> markNotificationRead(String id) async {
    _notifications = _notifications
        .map((n) => n.id == id ? n.copyWith(read: true) : n)
        .toList(growable: false);
    notifyListeners();
    await _repository.saveNotifications(_notifications);
  }

  Future<void> clearNotifications() async {
    _notifications = const [];
    notifyListeners();
    await _repository.saveNotifications(_notifications);
  }

  Future<void> saveParcelDraft(Map<String, dynamic> draft) =>
      _repository.saveParcelDraft(draft);

  Future<Map<String, dynamic>> readParcelDraft() =>
      _repository.readParcelDraft();

  Future<void> clearParcelDraft() => _repository.clearParcelDraft();

  /// Validasi & pakai kode voucher manual (cek voucher milik member dulu, lalu server).
  Future<String?> applyManualVoucherCode(String rawCode, {String phone = ''}) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return 'Masukkan kode voucher dulu.';
    for (final v in _vouchers) {
      if (v.voucherCode.toUpperCase() == code) {
        if (v.minSpend > 0 && cartSubtotal < v.minSpend) {
          return 'Minimal belanja voucher ini ${v.minSpend}.';
        }
        selectVoucher(v);
        return null;
      }
    }
    final res = await _repository.validateManualVoucherCode(
      code: code,
      subtotal: cartSubtotal,
      phone: phone,
    );
    if (res['ok'] == true) {
      final disc = res['discount_rp'] is num
          ? (res['discount_rp'] as num).round()
          : int.tryParse('${res['discountRp'] ?? 0}') ?? 0;
      final minSp = res['min_spend'] is num
          ? (res['min_spend'] as num).round()
          : int.tryParse('${res['minSpend'] ?? 0}') ?? 0;
      final v = MemberVoucher(
        voucherCode: code,
        title: '${res['title'] ?? 'Kode Promo $code'}',
        discountRp: disc,
        minSpend: minSp,
      );
      selectVoucher(v);
      return null;
    }
    return '${res['error'] ?? 'Kode voucher tidak ditemukan.'}';
  }

  /// Batalkan pesanan mandiri selama status masih Menunggu Timbang.
  Future<bool> cancelOrderSelf(
    OnlineOrderSummary order, {
    required String reason,
    String phone = '',
  }) async {
    final targetId = order.orderId.isNotEmpty ? order.orderId : order.orderCode;
    final ok = await _repository.cancelCustomerOrder(
      orderId: targetId,
      token: order.receiptToken,
      reason: reason,
    );
    if (ok) {
      await _pushNotification(
        AppNotificationItem(
          id: 'cancel_${order.orderCode}',
          title: 'Pesanan #${order.orderCode} Dibatalkan',
          body: 'Alasan: $reason',
          createdAt: DateTime.now().toIso8601String(),
          type: 'order',
          refCode: order.orderCode,
        ),
      );
      await refreshOrders(phone: phone, silent: true);
      return true;
    }
    // Fallback aman bila RPC cancel belum terpasang: kirim pesan pembatalan ke chat kasir!
    try {
      await sendOrderChat(
        order: order,
        message: 'Mohon batalkan pesanan ini. Alasan: $reason',
      );
    } catch (_) {}
    await _pushNotification(
      AppNotificationItem(
        id: 'cancel_req_${order.orderCode}_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Permintaan Batal #${order.orderCode}',
        body: 'Pesan batal dikirim ke kasir ($reason).',
        createdAt: DateTime.now().toIso8601String(),
        type: 'order',
        refCode: order.orderCode,
      ),
    );
    return false;
  }

  OrderReview? reviewForOrder(String orderCode) {
    for (final r in _reviews) {
      if (r.orderCode == orderCode) return r;
    }
    return null;
  }

  List<OrderReview> reviewsForProduct(String productName) {
    final target = productName.trim().toLowerCase();
    if (target.isEmpty) return const [];
    return _reviews
        .where(
          (r) => r.productNames.any((n) => n.toLowerCase().contains(target)),
        )
        .toList(growable: false);
  }

  double averageRatingForProduct(String productName) {
    final list = reviewsForProduct(productName);
    if (list.isEmpty) return 0;
    final sum = list.fold<int>(0, (s, r) => s + r.rating);
    return sum / list.length;
  }

  Future<void> submitOrderReview({
    required OnlineOrderSummary order,
    required int rating,
    required List<String> tags,
    required String comment,
    String reviewerName = 'Pelanggan',
  }) async {
    final prodNames = order.lineItems.map((e) => e.name).toList(growable: false);
    final entry = OrderReview(
      orderCode: order.orderCode,
      rating: rating.clamp(1, 5),
      tags: tags,
      comment: comment.trim(),
      productNames: prodNames,
      reviewerName: reviewerName.trim().isEmpty ? 'Pelanggan' : reviewerName.trim(),
      createdAt: DateTime.now().toIso8601String(),
    );
    _reviews = [
      entry,
      ..._reviews.where((r) => r.orderCode != order.orderCode),
    ].take(100).toList(growable: false);
    notifyListeners();
    await _repository.saveReviews(_reviews);
    await _repository.submitOrderReviewRemote(
      orderCode: order.orderCode,
      rating: entry.rating,
      tags: entry.tags,
      comment: entry.comment,
      productNames: entry.productNames,
      reviewerName: entry.reviewerName,
      token: order.receiptToken,
    );
  }

  Future<Map<String, String>> submitCheckout({
    required String customerName,
    required String customerPhone,
    required String deliveryMode,
    required String address,
    required String paymentMethod,
  }) async {
    if (_cart.isEmpty) {
      throw Exception('Keranjang belanja masih kosong.');
    }
    if (customerName.trim().length < 2) {
      throw Exception('Nama pemesan wajib diisi.');
    }
    if (customerPhone.replaceAll(RegExp(r'\D'), '').length < 9) {
      throw Exception('Nomor WhatsApp wajib diisi dengan benar.');
    }
    if (deliveryMode == 'Kirim ke Rumah' && address.trim().length < 5) {
      throw Exception('Pilih atau tambahkan alamat pengiriman terlebih dahulu.');
    }

    final quote = deliveryMode == 'Kirim ke Rumah' ? activeShippingQuote : null;
    if (quote != null && quote.isOutOfRange) {
      throw Exception(quote.label);
    }

    final sig = '$customerPhone|$deliveryMode|$paymentMethod|$cartEstimatedTotal|${_cart.map((e) => '${e.productId}:${e.qty}').join(',')}';
    if (_pendingOrderSig != sig || _pendingOrderIdemKey.isEmpty) {
      _pendingOrderSig = sig;
      _pendingOrderIdemKey = 'ORD-${DateTime.now().millisecondsSinceEpoch}';
    }

    _isSubmittingOrder = true;
    notifyListeners();
    try {
      final selAddr = deliveryMode == 'Kirim ke Rumah' ? selectedAddress : null;
      final eligibleVoucher = isSelectedVoucherEligible ? _selectedVoucher : null;
      final res = await _repository.submitOrder(
        customerName: customerName,
        customerPhone: customerPhone,
        items: _cart,
        deliveryMode: deliveryMode,
        address: address,
        paymentMethod: paymentMethod,
        estimatedTotal: cartEstimatedTotal,
        voucherCode: eligibleVoucher?.voucherCode ?? '',
        voucherTitle: eligibleVoucher?.title ?? '',
        branchId: activeBranch.id,
        branchName: activeBranch.name,
        addressLabel: selAddr?.label ?? '',
        lat: selAddr?.lat,
        lng: selAddr?.lng,
        shippingFee: quote?.fee ?? 0,
        distanceKm: quote?.distanceKm ?? 0,
        idempotencyKey: _pendingOrderIdemKey,
      );
      _pendingOrderSig = '';
      _pendingOrderIdemKey = '';
      await clearCart();
      await refreshOrders(phone: customerPhone, silent: true);
      return res;
    } finally {
      _isSubmittingOrder = false;
      notifyListeners();
    }
  }
}
