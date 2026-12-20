import '../../domain/models/member_account.dart';
import '../../domain/models/store_models.dart';
import '../services/catalog_service.dart';
import '../services/session_storage_service.dart';

class PortalSyncResult {
  const PortalSyncResult({
    this.member,
    this.vouchers = const [],
  });

  final MemberAccount? member;
  final List<MemberVoucher> vouchers;
}

class OrdersFetchResult {
  const OrdersFetchResult({
    this.orders = const [],
    this.paymentInfo = const {},
  });

  final List<OnlineOrderSummary> orders;
  final Map<String, dynamic> paymentInfo;
}

/// Repository tunggal untuk katalog, pengaturan toko, keranjang lokal, alamat, voucher, dan pesanan.
class ShopRepository {
  ShopRepository({
    required CatalogService catalogService,
    required SessionStorageService storage,
  })  : _catalog = catalogService,
        _storage = storage;

  final CatalogService _catalog;
  final SessionStorageService _storage;

  Future<List<CatalogProduct>> loadProducts() async {
    final rows = await _catalog.fetchProducts();
    return rows
        .map(CatalogProduct.fromMap)
        .where((p) => p.isVisibleInCatalog)
        .toList(growable: false);
  }

  Future<StoreSettings> loadStoreSettings() async {
    final map = await _catalog.fetchStoreSettings();
    return StoreSettings.fromMap(map);
  }

  Future<List<CartItem>> loadCart() => _storage.readCart();

  Future<void> saveCart(List<CartItem> items) => _storage.saveCart(items);

  Future<List<SavedAddress>> loadAddresses({MemberAccount? member}) async {
    final local = await _storage.readAddresses();
    final memList = member?.savedAddresses ?? const <SavedAddress>[];
    final byId = <String, SavedAddress>{};
    for (final a in [...memList, ...local]) {
      if (a.address.trim().isEmpty) continue;
      byId.putIfAbsent(a.id, () => a);
    }
    return byId.values.toList(growable: false);
  }

  Future<void> saveAddresses({
    required List<SavedAddress> addresses,
    String phone = '',
    String sessionToken = '',
  }) async {
    await _storage.saveAddresses(addresses);
    if (phone.trim().isNotEmpty && sessionToken.trim().isNotEmpty) {
      try {
        await _catalog.saveMemberAddresses(
          phone: phone,
          addresses: addresses.map((a) => a.toMap()).toList(),
          sessionToken: sessionToken,
        );
      } catch (_) {
        // Tetap aman tersimpan lokal bila jaringan sementara gagal.
      }
    }
  }

  Future<String?> loadSelectedAddressId() => _storage.readSelectedAddressId();

  Future<void> saveSelectedAddressId(String id) =>
      _storage.saveSelectedAddressId(id);

  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    double biasLat = -7.705366,
    double biasLng = 109.014959,
    String googleApiKey = '',
  }) =>
      _catalog.searchIndonesiaPlaces(
        query,
        biasLat: biasLat,
        biasLng: biasLng,
        googleApiKey: googleApiKey,
      );

  Future<String?> reverseGeocode(
    double lat,
    double lng, {
    String googleApiKey = '',
  }) =>
      _catalog.reverseGeocodeIndonesia(
        lat,
        lng,
        googleApiKey: googleApiKey,
      );

  Future<String> submitParcelOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    String institution = '',
    String note = '',
    String paymentPlan = 'Konfirmasi WA',
  }) async {
    final res = await _catalog.submitParcelOrder(
      customerName: customerName,
      customerPhone: customerPhone,
      items: items,
      institution: institution,
      note: note,
      paymentPlan: paymentPlan,
    );
    final code = (res['orderCode'] ?? res['order_code'] ?? '').toString().trim();
    final token = (res['receiptToken'] ?? res['receipt_token'] ?? '').toString().trim();
    if (code.isEmpty) {
      throw Exception('Server belum mengembalikan kode PO Parsel.');
    }
    await _storage.addOrderRef(code, token: token);
    return code;
  }

  Future<String> submitOrder({
    required String customerName,
    required String customerPhone,
    required List<CartItem> items,
    required String deliveryMode,
    required String address,
    required String paymentMethod,
    required int estimatedTotal,
    String voucherCode = '',
    String voucherTitle = '',
  }) async {
    final res = await _catalog.submitOnlineOrder(
      customerName: customerName,
      customerPhone: customerPhone,
      items: items.map((e) => e.toMap()).toList(),
      deliveryMode: deliveryMode,
      address: address,
      paymentMethod: paymentMethod,
      estimatedTotal: estimatedTotal,
      voucherCode: voucherCode,
      voucherTitle: voucherTitle,
    );
    final code = (res['orderCode'] ?? res['order_code'] ?? '').toString().trim();
    final token = (res['receiptToken'] ?? res['receipt_token'] ?? '').toString().trim();
    if (code.isEmpty) {
      throw Exception('Server belum mengembalikan kode pesanan.');
    }
    await _storage.addOrderRef(code, token: token);
    return code;
  }

  Future<OrdersFetchResult> loadMyOrders({String phone = ''}) async {
    final refs = await _storage.readOrderRefs();
    if (refs.isEmpty && phone.trim().isEmpty) return const OrdersFetchResult();
    final payload = await _catalog.fetchCustomerOrdersPayload(
      refs: refs,
      phone: phone,
    );
    final rawOrders = payload['orders'];
    final orders = rawOrders is List
        ? rawOrders
            .whereType<Map>()
            .map((e) => OnlineOrderSummary.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <OnlineOrderSummary>[];
    final payInfo = payload['paymentInfo'] is Map
        ? Map<String, dynamic>.from(payload['paymentInfo'] as Map)
        : const <String, dynamic>{};
    return OrdersFetchResult(orders: orders, paymentInfo: payInfo);
  }

  Future<void> approveCodOrder({
    required String orderId,
    required String token,
  }) =>
      _catalog.approveCustomerOrder(orderId: orderId, token: token);

  Future<PortalSyncResult> syncMemberPortal({
    required String phone,
    String sessionToken = '',
  }) async {
    if (phone.trim().isEmpty || sessionToken.trim().isEmpty) {
      return const PortalSyncResult();
    }
    try {
      final data = await _catalog.fetchMemberPortal(
        phone: phone,
        sessionToken: sessionToken,
      );
      MemberAccount? member;
      if (data['member'] is Map) {
        member = MemberAccount.fromMap(
          Map<String, dynamic>.from(data['member'] as Map),
        );
      }
      final raw = data['vouchers'];
      final vouchers = raw is List
          ? raw
              .whereType<Map>()
              .map((e) => MemberVoucher.fromMap(Map<String, dynamic>.from(e)))
              .where((v) =>
                  v.status.toLowerCase() == 'active' &&
                  v.voucherCode.isNotEmpty)
              .toList(growable: false)
          : const <MemberVoucher>[];
      return PortalSyncResult(member: member, vouchers: vouchers);
    } catch (_) {
      return const PortalSyncResult();
    }
  }
}
