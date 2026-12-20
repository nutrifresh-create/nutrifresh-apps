import 'package:flutter/foundation.dart';

import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../data/repositories/shop_repository.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';

/// ViewModel utama Tahap 2: Katalog, mood kategori, pencarian, keranjang persisten, voucher, checkout, & pesanan.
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

  List<OnlineOrderSummary> _orders = const [];
  List<OnlineOrderSummary> get orders => _orders;

  bool _isLoadingOrders = false;
  bool get isLoadingOrders => _isLoadingOrders;

  List<MemberVoucher> _vouchers = const [];
  List<MemberVoucher> get vouchers => _vouchers;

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
      if (_activeCategoryKey != 'all') {
        if (_activeCategoryKey == 'promo' && !p.isPromo) return false;
        if (_activeCategoryKey != 'promo' && p.moodKey != _activeCategoryKey) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final hay = '${p.name} ${p.category} ${p.description}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList(growable: false);
  }

  int countByMood(String key) {
    if (key == 'all') return _products.length;
    if (key == 'promo') return _products.where((p) => p.isPromo).length;
    return _products.where((p) => p.moodKey == key).length;
  }

  Future<void> initialize({String memberPhone = ''}) async {
    _cart = await _repository.loadCart();
    if (memberPhone.isEmpty) {
      _vouchers = const [];
      _selectedVoucher = null;
    }
    notifyListeners();
    await Future.wait([
      refreshCatalog(),
      refreshOrders(phone: memberPhone),
      if (memberPhone.isNotEmpty) refreshVouchers(memberPhone),
    ]);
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
      _products = results[0] as List<CatalogProduct>;
      _settings = results[1] as StoreSettings;
    } catch (e) {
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
      _orders = await _repository.loadMyOrders(phone: phone);
    } catch (_) {
      // Pertahankan daftar lama bila jaringan sementara putus.
    } finally {
      _isLoadingOrders = false;
      notifyListeners();
    }
  }

  Future<void> refreshVouchers(String phone) async {
    _vouchers = await _repository.loadMemberVouchers(phone);
    if (_selectedVoucher != null &&
        !_vouchers.any((v) => v.voucherCode == _selectedVoucher!.voucherCode)) {
      _selectedVoucher = null;
    }
    notifyListeners();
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
        weightPref: existing?.weightPref ?? 'Boleh lebih sedikit',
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
      throw Exception('Alamat pengiriman wajib diisi lengkap.');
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
