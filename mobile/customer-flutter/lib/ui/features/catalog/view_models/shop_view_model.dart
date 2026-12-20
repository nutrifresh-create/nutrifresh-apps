import 'package:flutter/foundation.dart';

import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../data/repositories/shop_repository.dart';
import '../../../../data/services/catalog_service.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';

/// ViewModel utama Tahap 2: Katalog bersih (tanpa data barang/bahan), mood kategori,
/// pencarian sticky, keranjang persisten dengan edit & undo hapus, buku alamat tersimpan,
/// voucher, checkout Tunggu Timbang, & pesanan + pembayaran aktif POS.
class ShopViewModel extends ChangeNotifier {
  ShopViewModel({required ShopRepository repository})
      : _repository = repository;

  final ShopRepository _repository;

  bool _isLoadingCatalog = true;
  bool get isLoadingCatalog => _isLoadingCatalog;

  String? _catalogError;
  String? get catalogError => _catalogError;

  List<CatalogProduct> _products = const [];
  List<CatalogProduct> get allProducts => _products;

  StoreSettings _settings = const StoreSettings();
  StoreSettings get settings => _settings;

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

  MemberVoucher? _selectedVoucher;
  MemberVoucher? get selectedVoucher => _selectedVoucher;

  bool _isSubmittingOrder = false;
  bool get isSubmittingOrder => _isSubmittingOrder;

  int get cartItemCount => _cart.length;

  int get cartSubtotal =>
      _cart.fold<int>(0, (sum, item) => sum + item.subtotal);

  int get voucherDiscount {
    final v = _selectedVoucher;
    if (v == null || v.discountRp <= 0) return 0;
    return v.discountRp > cartSubtotal ? cartSubtotal : v.discountRp;
  }

  int get cartEstimatedTotal {
    final t = cartSubtotal - voucherDiscount;
    return t < 0 ? 0 : t;
  }

  List<CatalogProduct> get promoProducts =>
      _products.where((p) => p.isPromo).toList(growable: false);

  List<CatalogProduct> get filteredProducts {
    final q = _searchQuery.trim().toLowerCase();
    return _products.where((p) {
      if (q.isNotEmpty) {
        // Saat mencari, tampilkan semua produk yang cocok lintas kategori tepat di bawah bar pencarian!
        final hay = '${p.cleanName} ${p.category} ${p.description}'.toLowerCase();
        return hay.contains(q);
      }
      if (_activeCategoryKey != 'all') {
        if (_activeCategoryKey == 'promo' && !p.isPromo) return false;
        if (_activeCategoryKey != 'promo' && p.moodKey != _activeCategoryKey) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  int countByMood(String key) {
    if (key == 'all') return _products.length;
    if (key == 'promo') return _products.where((p) => p.isPromo).length;
    return _products.where((p) => p.moodKey == key).length;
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
      if (effPhone.isNotEmpty && _sessionToken.isNotEmpty)
        syncMemberPortal(phone: effPhone, sessionToken: _sessionToken),
    ]);
  }

  Future<MemberAccount?> syncMemberPortal({
    required String phone,
    String sessionToken = '',
  }) async {
    final tok = sessionToken.isNotEmpty ? sessionToken : _sessionToken;
    final res = await _repository.syncMemberPortal(
      phone: phone,
      sessionToken: tok,
    );
    _vouchers = res.vouchers;
    _allVouchers = res.allVouchers;
    _rewards = res.rewards;
    _pointLedger = res.pointLedger;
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
      // Double-guard: jangan pernah tampilkan data barang/kemasan/bahan.
      _products = (results[0] as List<CatalogProduct>)
          .where((p) => p.isVisibleInCatalog)
          .toList(growable: false);
      _settings = results[1] as StoreSettings;
    } catch (_) {
      _catalogError = 'Belum bisa memuat katalog dari server.';
    } finally {
      _isLoadingCatalog = false;
      notifyListeners();
    }
  }

  Future<void> refreshOrders({String phone = ''}) async {
    _isLoadingOrders = true;
    notifyListeners();
    try {
      final res = await _repository.loadMyOrders(
        phone: phone,
        sessionToken: _sessionToken,
      );
      _orders = res.orders;
      if (res.paymentInfo.isNotEmpty) {
        _settings = _settings.mergePaymentInfo(res.paymentInfo);
      }
    } catch (_) {
      // Pertahankan daftar lama bila jaringan sementara putus.
    } finally {
      _isLoadingOrders = false;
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
      );
      await refreshOrders(phone: customerPhone);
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
    notifyListeners();
    await Future.wait([
      _repository.saveAddresses(
        addresses: _addresses,
        phone: phone,
        sessionToken: _sessionToken,
      ),
      _repository.saveSelectedAddressId(normalized.id),
    ]);
  }

  Future<void> setPrimaryAddress(String id, {String phone = ''}) async {
    final next = _addresses
        .map((a) => a.copyWith(isDefault: a.id == id))
        .toList(growable: false);
    _addresses = next;
    _selectedAddressId = id;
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
    await _repository.saveAddresses(
      addresses: _addresses,
      phone: phone,
      sessionToken: _sessionToken,
    );
  }

  Future<void> approveCodOrder(
    OnlineOrderSummary ord, {
    String phone = '',
  }) async {
    await _repository.approveCodOrder(
      orderId: ord.orderId.isNotEmpty ? ord.orderId : ord.orderCode,
      token: ord.receiptToken,
    );
    await refreshOrders(phone: phone);
  }

  Future<List<OrderChatMessage>> sendOrderChat({
    required OnlineOrderSummary order,
    required String message,
    String senderName = '',
  }) async {
    final oid = order.orderId.isNotEmpty ? order.orderId : order.orderCode;
    final updated = await _repository.sendOrderChat(
      orderId: oid,
      token: order.receiptToken,
      message: message,
      senderName: senderName,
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
          statusUpdatedAt: o.statusUpdatedAt,
        );
      }).toList(growable: false);
      notifyListeners();
    }
    return updated;
  }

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

  Future<String> submitCheckout({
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

    _isSubmittingOrder = true;
    notifyListeners();
    try {
      final totalSnapshot = cartEstimatedTotal;
      final code = await _repository.submitOrder(
        customerName: customerName,
        customerPhone: customerPhone,
        items: _cart,
        deliveryMode: deliveryMode,
        address: address,
        paymentMethod: paymentMethod,
        estimatedTotal: totalSnapshot,
        voucherCode: _selectedVoucher?.voucherCode ?? '',
        voucherTitle: _selectedVoucher?.title ?? '',
      );
      await clearCart();
      await refreshOrders(phone: customerPhone);
      return code;
    } finally {
      _isSubmittingOrder = false;
      notifyListeners();
    }
  }
}
