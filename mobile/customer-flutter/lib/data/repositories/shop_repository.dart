import '../../domain/models/member_account.dart';
import '../../domain/models/store_models.dart';
import '../services/catalog_service.dart';
import '../services/session_storage_service.dart';

/// Repository tunggal untuk katalog, pengaturan toko, keranjang lokal, voucher, dan pesanan.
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
    return rows.map(CatalogProduct.fromMap).toList(growable: false);
  }

  Future<StoreSettings> loadStoreSettings() async {
    final map = await _catalog.fetchStoreSettings();
    return StoreSettings.fromMap(map);
  }

  Future<List<CartItem>> loadCart() => _storage.readCart();

  Future<void> saveCart(List<CartItem> items) => _storage.saveCart(items);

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
    if (code.isEmpty) {
      throw Exception('Server belum mengembalikan kode pesanan.');
    }
    await _storage.addOrderRef(code);
    return code;
  }

  Future<List<OnlineOrderSummary>> loadMyOrders({String phone = ''}) async {
    final refs = await _storage.readOrderRefs();
    if (refs.isEmpty && phone.trim().isEmpty) return const [];
    final rows = await _catalog.fetchCustomerOrders(refs: refs, phone: phone);
    return rows.map(OnlineOrderSummary.fromMap).toList(growable: false);
  }

  Future<List<MemberVoucher>> loadMemberVouchers(String phone) async {
    if (phone.trim().isEmpty) return const [];
    try {
      final data = await _catalog.fetchMemberPortal(phone: phone);
      final raw = data['vouchers'];
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => MemberVoucher.fromMap(Map<String, dynamic>.from(e)))
            .where((v) => v.status.toLowerCase() == 'active' && v.voucherCode.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }
}
