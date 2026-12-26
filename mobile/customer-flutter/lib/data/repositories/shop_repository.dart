import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../domain/models/member_account.dart';
import '../../domain/models/store_models.dart';
import '../services/catalog_service.dart';
import '../services/session_storage_service.dart';

class PortalSyncResult {
  const PortalSyncResult({
    this.member,
    this.vouchers = const [],
    this.allVouchers = const [],
    this.rewards = const [],
    this.pointLedger = const [],
    this.pointConfig = const {},
    this.unauthorized = false,
  });

  final MemberAccount? member;
  final List<MemberVoucher> vouchers;
  final List<MemberVoucher> allVouchers;
  final List<PointReward> rewards;
  final List<PointLedgerEntry> pointLedger;
  final Map<String, dynamic> pointConfig;
  final bool unauthorized;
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
    final hasRealMem = memList.any((a) => a.id != 'ADDR-MEM-DEFAULT');

    // Gabung berdasarkan ID DAN teks alamat agar entri lama tanpa koordinat pin
    // tidak menimpa entri dari web yang sudah memiliki Pin Aktif!
    final byId = <String, SavedAddress>{};
    final byNormAddr = <String, String>{};
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

    for (final a in [...memList, ...local]) {
      if (a.address.trim().isEmpty) continue;
      if (hasRealMem && a.id == 'ADDR-MEM-DEFAULT') continue;
      final addrKey = norm(a.address);
      final existingKey = byId.containsKey(a.id) ? a.id : byNormAddr[addrKey];
      if (existingKey == null) {
        byId[a.id] = a;
        byNormAddr[addrKey] = a.id;
      } else {
        final cur = byId[existingKey]!;
        // Selalu utamakan salinan yang memiliki Pin Aktif (lat/lng), atau isDefault terbaru.
        final pickNew = (!cur.hasPin && a.hasPin) ||
            (cur.hasPin == a.hasPin && !cur.isDefault && a.isDefault);
        if (pickNew) {
          byId[existingKey] = a.copyWith(
            id: cur.id,
            isDefault: cur.isDefault || a.isDefault,
            note: a.note.isNotEmpty ? a.note : cur.note,
          );
        } else if (!cur.isDefault && a.isDefault) {
          byId[existingKey] = cur.copyWith(isDefault: true);
        }
      }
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
    String tomtomApiKey = '',
  }) =>
      _catalog.searchIndonesiaPlaces(
        query,
        biasLat: biasLat,
        biasLng: biasLng,
        googleApiKey: googleApiKey,
        tomtomApiKey: tomtomApiKey,
      );

  Future<String?> reverseGeocode(
    double lat,
    double lng, {
    String googleApiKey = '',
    String tomtomApiKey = '',
  }) =>
      _catalog.reverseGeocodeIndonesia(
        lat,
        lng,
        googleApiKey: googleApiKey,
        tomtomApiKey: tomtomApiKey,
      );

  Future<String> submitParcelOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    String institution = '',
    String note = '',
    String paymentPlan = 'Konfirmasi WA',
    String branchId = 'cabang-1',
    String? idempotencyKey,
  }) async {
    final res = await _catalog.submitParcelOrder(
      customerName: customerName,
      customerPhone: customerPhone,
      items: items,
      institution: institution,
      note: note,
      paymentPlan: paymentPlan,
      branchId: branchId,
      idempotencyKey: idempotencyKey,
    );
    final code = (res['orderCode'] ?? res['order_code'] ?? '').toString().trim();
    final token = (res['receiptToken'] ?? res['receipt_token'] ?? '').toString().trim();
    if (code.isEmpty) {
      throw Exception('Server belum mengembalikan kode PO Parsel.');
    }
    await _storage.addOrderRef(code, token: token);
    _catalog.callSendPushEdge({
      'action': 'dispatch_order_push',
      'event_type': 'new_parcel',
      'target_roles': ['pos'],
      'order_id': code,
      'receipt_token': token,
      'branch_id': branchId,
      'body':
          '${customerName.trim()} • PO Parsel baru #$code (${items.length} paket)',
    });
    return code;
  }

  Future<Map<String, String>> submitOrder({
    required String customerName,
    required String customerPhone,
    required List<CartItem> items,
    required String deliveryMode,
    required String address,
    required String paymentMethod,
    required int estimatedTotal,
    String voucherCode = '',
    String voucherTitle = '',
    String branchId = 'cabang-1',
    String branchName = '',
    String addressLabel = '',
    double? lat,
    double? lng,
    int shippingFee = 0,
    double distanceKm = 0,
    String? idempotencyKey,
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
      branchId: branchId,
      idempotencyKey: idempotencyKey,
    );
    final code = (res['orderCode'] ?? res['order_code'] ?? '').toString().trim();
    final token = (res['receiptToken'] ?? res['receipt_token'] ?? '').toString().trim();
    if (code.isEmpty) {
      throw Exception('Server belum mengembalikan kode pesanan.');
    }
    await _storage.addOrderRef(code, token: token);
    if (lat != null && lng != null) {
      // Tunggu penyimpanan pin & ongkir selesai (maks 5 dtk) agar data langsung muncul di POS/riwayat.
      await _catalog
          .callSendPushEdge({
            'action': 'customer_save_location',
            'order_id': code,
            'receipt_token': token,
            'lat': lat,
            'lng': lng,
            'shipping_fee': shippingFee,
            'distance_km': distanceKm,
            'address_label': addressLabel,
            'branch_name': branchName.isNotEmpty ? branchName : branchId,
          })
          .timeout(const Duration(seconds: 5), onTimeout: () => const {'ok': false});
    }
    unawaited(
      _catalog.callSendPushEdge({
        'action': 'dispatch_order_push',
        'event_type': 'new_order',
        'target_roles': ['pos'],
        'order_id': code,
        'receipt_token': token,
        'branch_id': branchId,
        'body':
            '${customerName.trim()} • $paymentMethod • Est. Rp $estimatedTotal',
      }),
    );
    return {'code': code, 'token': token};
  }

  Future<OrdersFetchResult> loadMyOrders({
    String phone = '',
    String sessionToken = '',
  }) async {
    final refs = await _storage.readOrderRefs();
    if (refs.isEmpty && phone.trim().isEmpty) return const OrdersFetchResult();
    final payload = await _catalog.fetchCustomerOrdersPayload(
      refs: refs,
      phone: phone,
      sessionToken: sessionToken,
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
  }) async {
    await _catalog.approveCustomerOrder(orderId: orderId, token: token);
    _catalog.callSendPushEdge({
      'action': 'dispatch_order_push',
      'event_type': 'customer_approved',
      'target_roles': ['pos'],
      'order_id': orderId,
      'receipt_token': token,
      'body': 'Pelanggan menyetujui total timbangan pesanan #$orderId.',
    });
  }

  Future<List<OrderChatMessage>> sendOrderChat({
    required String orderId,
    required String token,
    required String message,
    String senderName = '',
    String imageUrl = '',
  }) async {
    final rows = await _catalog.sendOrderChat(
      orderId: orderId,
      token: token,
      message: message,
      senderName: senderName,
      imageUrl: imageUrl,
    );
    final cleanSender =
        senderName.trim().isNotEmpty ? senderName.trim() : 'Pelanggan';
    final cleanMsg = message.trim();
    _catalog.callSendPushEdge({
      'action': 'dispatch_order_push',
      'event_type': 'chat',
      'target_roles': ['pos', 'staff'],
      'order_id': orderId,
      'receipt_token': token,
      'sender_name': cleanSender,
      'chat_text': cleanMsg.isNotEmpty ? cleanMsg : 'Mengirim foto lampiran',
      'body': cleanMsg.isNotEmpty ? cleanMsg : '📷 Mengirim foto lampiran',
    });
    return rows.map(OrderChatMessage.fromMap).toList(growable: false);
  }

  Future<String> uploadMediaImage({
    required Uint8List bytes,
    required String folder,
  }) =>
      _catalog.uploadMediaImage(bytes: bytes, folder: folder);

  Future<Map<String, dynamic>> uploadOrderProof({
    required String orderId,
    required String token,
    required String proofUrl,
    String paymentMethod = '',
  }) async {
    final res = await _catalog.uploadOrderProof(
      orderId: orderId,
      token: token,
      proofUrl: proofUrl,
      paymentMethod: paymentMethod,
    );
    _catalog.callSendPushEdge({
      'action': 'dispatch_order_push',
      'event_type': 'payment_proof',
      'target_roles': ['pos'],
      'order_id': orderId,
      'receipt_token': token,
      'body': 'Pelanggan sudah mengunggah bukti pembayaran untuk #$orderId.',
    });
    return res;
  }

  Future<bool> confirmCustomerReceived({
    required String orderId,
    required String token,
  }) async {
    final res = await _catalog.callSendPushEdge({
      'action': 'customer_confirm_received',
      'order_id': orderId,
      'receipt_token': token,
    });
    return res['ok'] == true;
  }

  Future<bool> saveOrderCustomerLocation({
    required String orderId,
    required String token,
    required double lat,
    required double lng,
  }) async {
    final res = await _catalog.callSendPushEdge({
      'action': 'customer_save_location',
      'order_id': orderId,
      'receipt_token': token,
      'lat': lat,
      'lng': lng,
    });
    return res['ok'] == true;
  }

  Future<Map<String, dynamic>> fetchPublicReceipt({
    required String refId,
    required String token,
  }) =>
      _catalog.fetchPublicReceipt(refId: refId, token: token);

  Future<List<Map<String, dynamic>>> fetchBranchInventory(String branchId) =>
      _catalog.fetchBranchInventory(branchId);

  Future<void> saveReducedMotion(bool enabled) =>
      _storage.saveReducedMotion(enabled);

  Future<bool> readReducedMotion() => _storage.readReducedMotion();

  Future<void> saveActiveBranchId(String id) =>
      _storage.saveActiveBranchId(id);

  Future<String?> readActiveBranchId() => _storage.readActiveBranchId();

  Future<void> saveGuestDraft({required String name, required String phone}) =>
      _storage.saveGuestDraft(name: name, phone: phone);

  Future<Map<String, String>> readGuestDraft() => _storage.readGuestDraft();

  Future<void> saveSeenBroadcastTitle(String title) =>
      _storage.saveSeenBroadcastTitle(title);

  Future<String> readSeenBroadcastTitle() => _storage.readSeenBroadcastTitle();

  Future<void> saveParcelDraft(Map<String, dynamic> draft) =>
      _storage.saveParcelDraft(draft);

  Future<Map<String, dynamic>> readParcelDraft() => _storage.readParcelDraft();

  Future<void> clearParcelDraft() => _storage.clearParcelDraft();

  Future<void> saveNotifications(List<AppNotificationItem> items) =>
      _storage.saveNotifications(items);

  Future<List<AppNotificationItem>> readNotifications() =>
      _storage.readNotifications();

  Future<void> saveReviews(List<OrderReview> reviews) =>
      _storage.saveReviews(reviews);

  Future<List<OrderReview>> readReviews() => _storage.readReviews();

  Future<Map<String, dynamic>> validateManualVoucherCode({
    required String code,
    required int subtotal,
    String phone = '',
  }) =>
      _catalog.validateManualVoucherCode(
        code: code,
        subtotal: subtotal,
        phone: phone,
      );

  Future<bool> cancelCustomerOrder({
    required String orderId,
    required String token,
    required String reason,
  }) async {
    final ok = await _catalog.cancelCustomerOrder(
      orderId: orderId,
      token: token,
      reason: reason,
    );
    if (ok) {
      _catalog.callSendPushEdge({
        'action': 'dispatch_order_push',
        'event_type': 'customer_cancelled',
        'target_roles': ['pos'],
        'order_id': orderId,
        'receipt_token': token,
        'body': 'Pelanggan membatalkan #$orderId. Alasan: ${reason.trim()}',
      });
    }
    return ok;
  }

  Future<Map<String, dynamic>> submitOrderReviewRemote({
    required String orderCode,
    required int rating,
    required List<String> tags,
    required String comment,
    required List<String> productNames,
    required String reviewerName,
    String token = '',
  }) =>
      _catalog.submitOrderReviewRemote(
        orderCode: orderCode,
        rating: rating,
        tags: tags,
        comment: comment,
        productNames: productNames,
        reviewerName: reviewerName,
        token: token,
      );

  Future<Map<String, dynamic>> fetchProductReviews(
    String productName, {
    int limit = 20,
  }) =>
      _catalog.fetchProductReviews(productName, limit: limit);

  Future<List<CatalogProduct>> loadCatalogCache() async {
    final rows = await _storage.readCatalogCache();
    return rows.where((p) => p.isVisibleInCatalog).toList(growable: false);
  }

  Future<void> saveCatalogCache(List<CatalogProduct> products) =>
      _storage.saveCatalogCache(products);

  Future<void> saveDismissedTicker(String text) =>
      _storage.saveDismissedTicker(text);

  Future<String> readDismissedTicker() => _storage.readDismissedTicker();

  Future<void> clearAccountScopedData() => _storage.clearAccountScopedData();

  VoidCallback subscribeCatalogChanges(VoidCallback onChanged) {
    final ch = _catalog.subscribeCatalogChanges(onChanged);
    return () {
      unawaited(_catalog.unsubscribeChannel(ch));
    };
  }

  Future<Map<String, dynamic>?> fetchLatestReleaseManifest() =>
      _catalog.fetchLatestReleaseManifest();

  Future<Map<String, dynamic>> redeemReward({
    required String phone,
    required String rewardId,
    String sessionToken = '',
    String? idempotencyKey,
  }) =>
      _catalog.redeemMemberReward(
        phone: phone,
        rewardId: rewardId,
        sessionToken: sessionToken,
        idempotencyKey: idempotencyKey,
      );

  Future<Map<String, dynamic>> updateMemberProfile({
    required String phone,
    required String name,
    String address = '',
    String addressNote = '',
    String? email,
    String? birthDate,
    String? salutation,
    String currentPin = '',
    String newPin = '',
    String sessionToken = '',
  }) =>
      _catalog.updateMemberProfile(
        phone: phone,
        name: name,
        address: address,
        addressNote: addressNote,
        email: email,
        birthDate: birthDate,
        salutation: salutation,
        currentPin: currentPin,
        newPin: newPin,
        sessionToken: sessionToken,
      );

  Future<List<PointReward>> loadPublicRewards() async {
    final rows = await _catalog.fetchPublicPointRewards();
    return rows
        .map(PointReward.fromMap)
        .where((r) => r.active && r.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<bool> registerPushDevice({
    required String token,
    String customerPhone = '',
    String userEmail = '',
    String branchId = 'cabang-1',
  }) =>
      _catalog.registerPushDevice(
        token: token,
        customerPhone: customerPhone,
        userEmail: userEmail,
        branchId: branchId,
      );

  Future<PortalSyncResult?> syncMemberPortal({
    required String phone,
    String sessionToken = '',
  }) async {
    if (phone.trim().isEmpty) {
      return null;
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
      final allVouchers = raw is List
          ? raw
              .whereType<Map>()
              .map((e) => MemberVoucher.fromMap(Map<String, dynamic>.from(e)))
              .where((v) => v.voucherCode.isNotEmpty)
              .toList(growable: false)
          : const <MemberVoucher>[];
      final activeVouchers =
          allVouchers.where((v) => v.isActive).toList(growable: false);
      final rawRewards = data['rewards'];
      final rewards = rawRewards is List
          ? rawRewards
              .whereType<Map>()
              .map((e) => PointReward.fromMap(Map<String, dynamic>.from(e)))
              .where((r) => r.active && r.id.isNotEmpty)
              .toList(growable: false)
          : const <PointReward>[];
      final rawLedger = data['ledger'];
      final ledger = rawLedger is List
          ? rawLedger
              .whereType<Map>()
              .map((e) => PointLedgerEntry.fromMap(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const <PointLedgerEntry>[];
      final pCfg = data['pointConfig'] is Map
          ? Map<String, dynamic>.from(data['pointConfig'] as Map)
          : const <String, dynamic>{};
      return PortalSyncResult(
        member: member,
        vouchers: activeVouchers,
        allVouchers: allVouchers,
        rewards: rewards,
        pointLedger: ledger,
        pointConfig: pCfg,
      );
    } catch (e) {
      final msg = '$e'.toUpperCase();
      if (msg.contains('UNAUTHORIZED') || msg.contains('SESI MEMBER')) {
        return const PortalSyncResult(unauthorized: true);
      }
      // Jangan hapus data voucher/reward yang sudah ada saat sinyal terputus.
      return null;
    }
  }
}
