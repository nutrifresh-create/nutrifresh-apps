import '../../core/utils/qris_engine.dart';

/// Slide banner promo dari `nf_settings/store_settings.promoSlides`.
class PromoBannerSlide {
  const PromoBannerSlide({
    required this.title,
    required this.subtitle,
    this.imageUrl = '',
    this.badge = 'PROMO SEGAR',
    this.theme = 'green',
    this.visualMode = 'cutout',
    this.ctaText = '',
    this.promoChip = '',
    this.actionType = '',
    this.hideTextOverlay = false,
    this.bgPosX = 50.0,
    this.bgPosY = 50.0,
    this.bgZoom = 100.0,
  });

  final String title;
  final String subtitle;
  final String imageUrl;
  final String badge;
  final String theme;
  final String visualMode;
  final String ctaText;
  final String promoChip;
  final String actionType;
  final bool hideTextOverlay;
  final double bgPosX;
  final double bgPosY;
  final double bgZoom;

  factory PromoBannerSlide.fromMap(Map<String, dynamic> map) {
    double toD(dynamic v, double fallback) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;
    return PromoBannerSlide(
      title: (map['title'] ?? 'Buah Segar Pilihan').toString().trim(),
      subtitle: (map['desc'] ?? map['subtitle'] ?? 'Langsung dari gerai NutriFresh')
          .toString()
          .trim(),
      imageUrl: (map['imgData'] ?? map['imgUrl'] ?? map['img'] ?? '')
          .toString()
          .trim(),
      badge: (map['badge'] ?? 'SPESIAL').toString().trim(),
      theme: (map['theme'] ?? 'green').toString().trim().toLowerCase(),
      visualMode: (map['visualMode'] ?? 'cutout').toString().trim().toLowerCase(),
      ctaText: (map['ctaText'] ?? '').toString().trim(),
      promoChip: (map['promoChip'] ?? '').toString().trim(),
      actionType: (map['actionType'] ?? '').toString().trim().toLowerCase(),
      hideTextOverlay: map['hideTextOverlay'] == true,
      bgPosX: toD(map['bgPosX'], 50.0).clamp(0.0, 100.0),
      bgPosY: toD(map['bgPosY'], 50.0).clamp(0.0, 100.0),
      bgZoom: toD(map['bgZoom'], 100.0).clamp(100.0, 180.0),
    );
  }
}

/// Rekening transfer resmi NutriFresh (dari foto rekening toko).
class BankTransferAccount {
  const BankTransferAccount({
    required this.bankName,
    required this.accountNumber,
    required this.formattedNumber,
    required this.accountHolder,
  });

  final String bankName;
  final String accountNumber;
  final String formattedNumber;
  final String accountHolder;

  static const List<BankTransferAccount> defaults = [
    BankTransferAccount(
      bankName: 'Bank BRI',
      accountNumber: '667001015597536',
      formattedNumber: '6670 0101 5597 536',
      accountHolder: 'ETIK PURWANINGSIH',
    ),
    BankTransferAccount(
      bankName: 'Bank Mandiri',
      accountNumber: '1350021037211',
      formattedNumber: '1350 0210 3721 1',
      accountHolder: 'BILHUDA FAUZU YUSUF',
    ),
  ];
}

/// Konfigurasi publik toko dari `nf_settings/store_settings`.
class StoreSettings {
  const StoreSettings({
    this.waNumber = '',
    this.shopAddress = 'Gerai NutriFresh Cilacap',
    this.shopHours = '07.00 - 21.00 WIB',
    this.bankTransferInfo = '',
    this.qrisActiveBank = 'mandiri',
    this.qrisMandiriPayload = QrisEngine.defaultMandiriPayload,
    this.qrisBriPayload = QrisEngine.defaultBriPayload,
    this.freeShippingMinOrder = 0,
    this.showPointRewardsCatalog = true,
    this.bannerSize = 'normal',
    this.googleMapsApiKey = '',
    this.promoSlides = const [],
  });

  final String waNumber;
  final String shopAddress;
  final String shopHours;
  final String bankTransferInfo;
  final String qrisActiveBank;
  final String qrisMandiriPayload;
  final String qrisBriPayload;
  final int freeShippingMinOrder;
  final bool showPointRewardsCatalog;
  final String bannerSize; // 'compact' | 'normal' | 'large'
  final String googleMapsApiKey;
  final List<PromoBannerSlide> promoSlides;

  double get bannerHeight {
    switch (bannerSize) {
      case 'compact':
        return 134.0;
      case 'large':
        return 226.0;
      default:
        return 174.0;
    }
  }

  /// Hanya mengembalikan 1 payload QRIS yang sedang aktif di pengaturan POS.
  String get activeQrisPayload =>
      qrisActiveBank == 'bri' ? qrisBriPayload : qrisMandiriPayload;

  String get activeQrisBankLabel =>
      qrisActiveBank == 'bri' ? 'Bank BRI' : 'Bank Mandiri';

  List<BankTransferAccount> get bankAccounts => BankTransferAccount.defaults;

  StoreSettings mergePaymentInfo(Map<String, dynamic> payInfo) {
    if (payInfo.isEmpty) return this;
    final pBank = (payInfo['qrisActiveBank'] ?? '').toString().trim().toLowerCase();
    final pMandiri = (payInfo['qrisMandiriPayload'] ?? '').toString().trim();
    final pBri = (payInfo['qrisBriPayload'] ?? '').toString().trim();
    final pPrimary = (payInfo['qrisPayload'] ?? '').toString().trim();
    final pPrimaryBank = pPrimary.isNotEmpty ? QrisEngine.detectBankKey(pPrimary) : '';
    final resolvedBank = (pBank == 'bri' || pBank == 'mandiri')
        ? pBank
        : (pPrimaryBank == 'bri' || pPrimaryBank == 'mandiri'
            ? pPrimaryBank
            : qrisActiveBank);
    return StoreSettings(
      waNumber: (payInfo['waNumber'] ?? '').toString().trim().isNotEmpty
          ? (payInfo['waNumber']).toString().trim()
          : waNumber,
      shopAddress: shopAddress,
      shopHours: shopHours,
      bankTransferInfo: (payInfo['bankInfo'] ?? '').toString().trim().isNotEmpty
          ? (payInfo['bankInfo']).toString().trim()
          : bankTransferInfo,
      qrisActiveBank: resolvedBank,
      qrisMandiriPayload: pMandiri.isNotEmpty
          ? pMandiri
          : (pPrimaryBank == 'mandiri' ? pPrimary : qrisMandiriPayload),
      qrisBriPayload: pBri.isNotEmpty
          ? pBri
          : (pPrimaryBank == 'bri' ? pPrimary : qrisBriPayload),
      freeShippingMinOrder: freeShippingMinOrder,
      showPointRewardsCatalog: showPointRewardsCatalog,
      bannerSize: bannerSize,
      googleMapsApiKey: googleMapsApiKey,
      promoSlides: promoSlides,
    );
  }

  factory StoreSettings.fromMap(Map<String, dynamic> map) {
    final slidesRaw = map['promoSlides'];
    final slides = <PromoBannerSlide>[];
    if (slidesRaw is List) {
      for (final item in slidesRaw) {
        if (item is Map) {
          slides.add(PromoBannerSlide.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }
    final primaryQris = (map['qrisPayload'] ?? '').toString().trim();
    final primaryBank = primaryQris.isNotEmpty ? QrisEngine.detectBankKey(primaryQris) : '';
    final mandiri = (map['qrisMandiriPayload'] ?? (primaryBank == 'mandiri' ? primaryQris : '')).toString().trim();
    final bri = (map['qrisBriPayload'] ?? (primaryBank == 'bri' ? primaryQris : '')).toString().trim();
    final activeBank = (map['qrisActiveBank'] == 'bri' || map['qrisActiveBank'] == 'mandiri')
        ? map['qrisActiveBank'].toString()
        : (primaryBank == 'bri' ? 'bri' : 'mandiri');

    return StoreSettings(
      waNumber: (map['waNumber'] ?? '').toString().trim(),
      shopAddress: (map['shopAddress'] ?? 'Gerai NutriFresh Cilacap').toString().trim(),
      shopHours: (map['shopHours'] ?? '07.00 - 21.00 WIB').toString().trim(),
      bankTransferInfo: (map['bankTransferInfo'] ?? '').toString().trim(),
      qrisActiveBank: activeBank,
      qrisMandiriPayload: mandiri.isNotEmpty ? mandiri : QrisEngine.defaultMandiriPayload,
      qrisBriPayload: bri.isNotEmpty ? bri : QrisEngine.defaultBriPayload,
      freeShippingMinOrder: (map['freeShippingMinOrder'] is num)
          ? (map['freeShippingMinOrder'] as num).round()
          : 0,
      showPointRewardsCatalog: map['showPointRewardsCatalog'] != false,
      bannerSize: () {
        final sz = (map['bannerSize'] ?? 'normal').toString().trim().toLowerCase();
        return (sz == 'compact' || sz == 'large') ? sz : 'normal';
      }(),
      googleMapsApiKey: (map['googleMapsApiKey'] ?? '').toString().trim(),
      promoSlides: slides,
    );
  }
}

/// Item keranjang belanja pelanggan (tersimpan lokal & siap dikirim ke `nf_submit_online_order`).
class CartItem {
  const CartItem({
    required this.productId,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.qty,
    this.imgUrl = '',
    this.bundleQty = 0,
    this.bundlePrice = 0,
    this.weightPref = 'Boleh lebih dikit',
    this.itemNote = '',
  });

  final String productId;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double qty;
  final String imgUrl;
  final int bundleQty;
  final double bundlePrice;
  final String weightPref;
  final String itemNote;

  int get subtotal => calculateLineAmount(
        price: price,
        unit: unit,
        qty: qty,
        bundleQty: bundleQty,
        bundlePrice: bundlePrice,
      );

  String get displayQty {
    if (unit.toLowerCase() == 'gram') {
      if (qty >= 1000) {
        final kg = qty / 1000.0;
        final text = kg == kg.roundToDouble() ? kg.toInt().toString() : kg.toStringAsFixed(2).replaceAll('.', ',');
        return '$text Kg';
      }
      return '${qty.round()} gr';
    }
    return '${qty.round()} $unit';
  }

  CartItem copyWith({double? qty, String? weightPref, String? itemNote}) {
    return CartItem(
      productId: productId,
      name: name,
      category: category,
      unit: unit,
      price: price,
      qty: qty ?? this.qty,
      imgUrl: imgUrl,
      bundleQty: bundleQty,
      bundlePrice: bundlePrice,
      weightPref: weightPref ?? this.weightPref,
      itemNote: itemNote ?? this.itemNote,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': productId,
        'name': name,
        'category': category,
        'unit': unit,
        'price': price,
        'qty': qty,
        'img': imgUrl,
        'bundleQty': bundleQty,
        'bundlePrice': bundlePrice,
        'weightPref': weightPref,
        'itemNote': itemNote,
        'subtotal': subtotal,
      };

  factory CartItem.fromMap(Map<String, dynamic> map) {
    double toD(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int toI(dynamic v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
    return CartItem(
      productId: (map['id'] ?? map['productId'] ?? '').toString(),
      name: (map['name'] ?? 'Buah').toString(),
      category: (map['category'] ?? '').toString(),
      unit: (map['unit'] ?? 'Gram').toString(),
      price: toD(map['price']),
      qty: toD(map['qty']),
      imgUrl: (map['img'] ?? map['imgUrl'] ?? '').toString(),
      bundleQty: toI(map['bundleQty']),
      bundlePrice: toD(map['bundlePrice']),
      weightPref: (map['weightPref'] ?? 'Boleh lebih dikit').toString(),
      itemNote: (map['itemNote'] ?? '').toString(),
    );
  }
}

/// Baris item di dalam detail pesanan.
class OrderLineItem {
  const OrderLineItem({
    required this.name,
    required this.qty,
    required this.unit,
    required this.price,
    required this.subtotal,
    this.note = '',
    this.imgUrl = '',
  });

  final String name;
  final double qty;
  final String unit;
  final int price;
  final int subtotal;
  final String note;
  final String imgUrl;

  String get qtyLabel => unit.toLowerCase() == 'gram'
      ? (qty >= 1000
          ? '${(qty / 1000).toStringAsFixed(1).replaceAll('.0', '').replaceAll('.', ',')} Kg'
          : '${qty.round()} gr')
      : '${qty.round()} $unit';

  factory OrderLineItem.fromMap(Map<String, dynamic> map) {
    final q = map['qty'] is num
        ? (map['qty'] as num).toDouble()
        : double.tryParse('${map['qty'] ?? 0}') ?? 0.0;
    final pr = map['price'] is num
        ? (map['price'] as num).round()
        : int.tryParse('${map['price'] ?? 0}') ?? 0;
    final sub = map['subtotal'] is num
        ? (map['subtotal'] as num).round()
        : int.tryParse('${map['subtotal'] ?? 0}') ?? 0;
    final u = (map['unit'] ?? 'Gram').toString();
    final computed = sub > 0
        ? sub
        : (u.toLowerCase() == 'gram' ? ((pr * q) / 1000).round() : (pr * q).round());
    return OrderLineItem(
      name: (map['name'] ?? map['parcelType'] ?? 'Buah').toString().trim(),
      qty: q,
      unit: u,
      price: pr,
      subtotal: computed,
      note: (map['itemNote'] ?? map['note'] ?? '').toString().trim(),
      imgUrl: (map['img'] ?? map['imgUrl'] ?? map['img_url'] ?? '').toString().trim(),
    );
  }
}

/// Pesan chat pesanan antara pelanggan dan toko/kasir (`nf_online_orders.order_chat`).
class OrderChatMessage {
  const OrderChatMessage({
    required this.id,
    required this.sender,
    required this.name,
    required this.text,
    this.imageUrl = '',
    this.at = '',
  });

  final String id;
  final String sender; // 'customer' | 'staff' | ...
  final String name;
  final String text;
  final String imageUrl;
  final String at;

  bool get isCustomer => sender.toLowerCase() == 'customer';

  factory OrderChatMessage.fromMap(Map<String, dynamic> map) {
    return OrderChatMessage(
      id: (map['id'] ?? '').toString(),
      sender: (map['sender'] ?? 'staff').toString(),
      name: (map['name'] ?? 'Toko').toString(),
      text: (map['text'] ?? '').toString(),
      imageUrl: (map['imageUrl'] ?? map['image_url'] ?? '').toString().trim(),
      at: (map['at'] ?? '').toString(),
    );
  }
}

/// Pesanan pelanggan dari RPC `nf_customer_get_orders`.
class OnlineOrderSummary {
  const OnlineOrderSummary({
    required this.orderCode,
    required this.status,
    required this.total,
    required this.paymentMethod,
    required this.deliveryMode,
    required this.createdAt,
    this.orderId = '',
    this.receiptToken = '',
    this.shippingFee = 0,
    this.cashierNote = '',
    this.itemCount = 0,
    this.address = '',
    this.itemSummaries = const [],
    this.lineItems = const [],
    this.orderChat = const [],
    this.weighPhotoUrl = '',
    this.paymentProofUrl = '',
    this.deliveryProofUrl = '',
    this.courierName = '',
    this.statusUpdatedAt = '',
  });

  final String orderCode;
  final String status;
  final int total;
  final String paymentMethod;
  final String deliveryMode;
  final String createdAt;
  final String orderId;
  final String receiptToken;
  final int shippingFee;
  final String cashierNote;
  final int itemCount;
  final String address;
  final List<String> itemSummaries;
  final List<OrderLineItem> lineItems;
  final List<OrderChatMessage> orderChat;
  final String weighPhotoUrl;
  final String paymentProofUrl;
  final String deliveryProofUrl;
  final String courierName;
  final String statusUpdatedAt;

  int get grandTotal => total + shippingFee;

  bool get isCod {
    final m = paymentMethod.toLowerCase();
    return m.contains('cod') || m.contains('tunai') || m.contains('cash');
  }

  bool get isCancelled {
    final s = status.toLowerCase();
    return s.contains('batal') || s.contains('void');
  }

  bool get isCompleted => status.toLowerCase() == 'selesai';

  bool get isWaitingWeigh => status.toLowerCase().contains('timbang');

  bool get needsPayment =>
      !isCancelled &&
      (status == 'Menunggu Pembayaran' || status == 'Menunggu Konfirmasi');

  /// Langkah progres pesanan 0..4 untuk stepper visual di Detail Pesanan.
  int get progressStepIndex {
    final s = status.toLowerCase();
    if (s.contains('selesai') || s.contains('terkirim')) return 4;
    if (s.contains('diantar') || s.contains('siap diambil')) return 3;
    if (s.contains('disetujui') || s.contains('siap kirim') || s.contains('verifikasi')) {
      return 2;
    }
    if (s.contains('pembayaran') || s.contains('konfirmasi') || s.contains('sedang ditimbang')) {
      return 1;
    }
    return 0;
  }

  factory OnlineOrderSummary.fromMap(Map<String, dynamic> map) {
    final nested = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : const <String, dynamic>{};
    final weighedRaw = map['weighed_items'] ?? nested['weighedItems'];
    final itemsRaw = (weighedRaw is List && weighedRaw.isNotEmpty)
        ? weighedRaw
        : (map['items'] ?? nested['items']);
    final rawTotal = map['finalTotal'] ??
        map['final_total'] ??
        nested['finalTotal'] ??
        map['estimatedTotal'] ??
        map['estimated_total'] ??
        nested['estimatedTotal'] ??
        0;
    final rawShip = map['shippingFee'] ?? map['shipping_fee'] ?? nested['shippingFee'] ?? 0;
    final summaries = <String>[];
    final lines = <OrderLineItem>[];
    if (itemsRaw is List) {
      for (final raw in itemsRaw.whereType<Map>()) {
        final item = OrderLineItem.fromMap(Map<String, dynamic>.from(raw));
        lines.add(item);
        summaries.add('${item.qtyLabel} × ${item.name}');
      }
    }
    final chatRaw = map['orderChat'] ?? map['order_chat'] ?? nested['orderChat'];
    final chats = chatRaw is List
        ? chatRaw
            .whereType<Map>()
            .map((e) => OrderChatMessage.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <OrderChatMessage>[];
    final oid = (map['id'] ?? map['order_code'] ?? map['orderCode'] ?? nested['orderCode'] ?? '')
        .toString();
    final ocode =
        (map['orderCode'] ?? map['order_code'] ?? nested['orderCode'] ?? map['id'] ?? '')
            .toString();
    return OnlineOrderSummary(
      orderId: oid,
      orderCode: ocode,
      receiptToken:
          (map['receiptToken'] ?? map['receipt_token'] ?? nested['receiptToken'] ?? '').toString(),
      status: (map['orderStatus'] ??
              map['order_status'] ??
              map['status'] ??
              nested['orderStatus'] ??
              nested['status'] ??
              'Menunggu Timbang')
          .toString(),
      total:
          rawTotal is num ? rawTotal.round() : int.tryParse('$rawTotal') ?? 0,
      shippingFee:
          rawShip is num ? rawShip.round() : int.tryParse('$rawShip') ?? 0,
      paymentMethod:
          (map['paymentMethod'] ?? map['payment_method'] ?? nested['paymentMethod'] ?? 'QRIS')
              .toString(),
      deliveryMode: (map['deliveryMode'] ??
              map['delivery_mode'] ??
              nested['deliveryMode'] ??
              'Kirim ke Rumah')
          .toString(),
      createdAt: (map['createdAt'] ?? map['created_at'] ?? nested['createdAt'] ?? '').toString(),
      cashierNote:
          (map['cashierNote'] ?? map['cashier_note'] ?? nested['cashierNote'] ?? '').toString(),
      itemCount: lines.length,
      address: (map['address'] ?? nested['address'] ?? '').toString(),
      itemSummaries: summaries,
      lineItems: lines,
      orderChat: chats,
      weighPhotoUrl: (map['weighPhotoUrl'] ?? map['weigh_photo_url'] ?? nested['weighPhotoUrl'] ?? '').toString().trim(),
      paymentProofUrl: (map['paymentProofUrl'] ?? map['payment_proof_url'] ?? nested['paymentProofUrl'] ?? '').toString().trim(),
      deliveryProofUrl: (map['deliveryProofUrl'] ?? map['delivery_proof_url'] ?? nested['deliveryProofUrl'] ?? '').toString().trim(),
      courierName: (map['courierName'] ?? map['courier_name'] ?? nested['courierName'] ?? '').toString().trim(),
      statusUpdatedAt: (map['statusUpdatedAt'] ?? map['status_updated_at'] ?? '').toString(),
    );
  }
}

/// Katalog hadiah penukaran poin dari `nf_member_get_portal.rewards`.
class PointReward {
  const PointReward({
    required this.id,
    required this.title,
    required this.pointsCost,
    this.description = '',
    this.rewardType = 'discount_rp',
    this.minSpend = 0,
    this.validDays = 30,
    this.active = true,
  });

  final String id;
  final String title;
  final int pointsCost;
  final String description;
  final String rewardType;
  final int minSpend;
  final int validDays;
  final bool active;

  bool get isFreeProduct => rewardType == 'free_product';

  factory PointReward.fromMap(Map<String, dynamic> map) {
    int toI(dynamic v, int fb) =>
        v is num ? v.round() : int.tryParse('$v') ?? fb;
    return PointReward(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'Promo Poin').toString().trim(),
      description: (map['description'] ?? '').toString().trim(),
      pointsCost: toI(map['pointsCost'] ?? map['points_cost'], 0),
      rewardType: (map['rewardType'] ?? map['reward_type'] ?? 'discount_rp').toString(),
      minSpend: toI(map['minSpend'] ?? map['min_spend'], 0),
      validDays: toI(map['validDays'] ?? map['valid_days'], 30),
      active: map['active'] != false,
    );
  }
}

/// Mutasi riwayat poin member dari `nf_member_get_portal.ledger`.
class PointLedgerEntry {
  const PointLedgerEntry({
    required this.id,
    required this.delta,
    required this.reason,
    this.createdAt = '',
  });

  final String id;
  final int delta;
  final String reason;
  final String createdAt;

  factory PointLedgerEntry.fromMap(Map<String, dynamic> map) {
    final rawDelta = map['delta'] ?? map['points'] ?? map['change'] ?? 0;
    return PointLedgerEntry(
      id: (map['id'] ?? '').toString(),
      delta: rawDelta is num ? rawDelta.round() : int.tryParse('$rawDelta') ?? 0,
      reason: (map['reason'] ?? map['note'] ?? map['title'] ?? 'Transaksi Poin').toString(),
      createdAt: (map['createdAt'] ?? map['created_at'] ?? '').toString(),
    );
  }
}

/// Voucher milik Member dari `nf_member_get_portal`.
class MemberVoucher {
  const MemberVoucher({
    required this.voucherCode,
    required this.title,
    required this.discountRp,
    this.id = '',
    this.status = 'active',
    this.minSpend = 0,
    this.expiresAt = '',
  });

  final String id;
  final String voucherCode;
  final String title;
  final int discountRp;
  final String status;
  final int minSpend;
  final String expiresAt;

  bool get isActive => status.toLowerCase() == 'active';

  factory MemberVoucher.fromMap(Map<String, dynamic> map) {
    final disc = map['discount_rp'] ?? map['discountRp'] ?? 0;
    final ms = map['min_spend'] ?? map['minSpend'] ?? 0;
    return MemberVoucher(
      id: (map['id'] ?? '').toString(),
      voucherCode: (map['voucher_code'] ?? map['voucherCode'] ?? '').toString(),
      title: (map['title'] ?? 'Voucher Belanja').toString(),
      discountRp: disc is num ? disc.round() : int.tryParse('$disc') ?? 0,
      status: (map['status'] ?? 'active').toString(),
      minSpend: ms is num ? ms.round() : int.tryParse('$ms') ?? 0,
      expiresAt: (map['expires_at'] ?? map['expiresAt'] ?? '').toString(),
    );
  }
}
