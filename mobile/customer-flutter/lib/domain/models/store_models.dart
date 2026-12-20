import '../../core/utils/qris_engine.dart';

/// Slide banner promo dari `nf_settings/store_settings.promoSlides`.
class PromoBannerSlide {
  const PromoBannerSlide({
    required this.title,
    required this.subtitle,
    this.imageUrl = '',
    this.badge = 'PROMO SEGAR',
  });

  final String title;
  final String subtitle;
  final String imageUrl;
  final String badge;

  factory PromoBannerSlide.fromMap(Map<String, dynamic> map) {
    return PromoBannerSlide(
      title: (map['title'] ?? 'Buah Segar Pilihan').toString().trim(),
      subtitle: (map['desc'] ?? map['subtitle'] ?? 'Langsung dari gerai NutriFresh').toString().trim(),
      imageUrl: (map['imgData'] ?? map['imgUrl'] ?? map['img'] ?? '').toString().trim(),
      badge: (map['badge'] ?? 'SPESIAL').toString().trim(),
    );
  }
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
  final List<PromoBannerSlide> promoSlides;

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
    this.weightPref = 'Boleh lebih sedikit',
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
      weightPref: (map['weightPref'] ?? 'Boleh lebih sedikit').toString(),
      itemNote: (map['itemNote'] ?? '').toString(),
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
    this.itemCount = 0,
    this.address = '',
  });

  final String orderCode;
  final String status;
  final int total;
  final String paymentMethod;
  final String deliveryMode;
  final String createdAt;
  final int itemCount;
  final String address;

  factory OnlineOrderSummary.fromMap(Map<String, dynamic> map) {
    final nested = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : const <String, dynamic>{};
    final itemsRaw = map['items'] ?? nested['items'];
    final rawTotal = map['estimated_total'] ?? map['final_total'] ?? nested['estimatedTotal'] ?? nested['finalTotal'] ?? 0;
    return OnlineOrderSummary(
      orderCode: (map['order_code'] ?? map['id'] ?? nested['orderCode'] ?? '').toString(),
      status: (map['status'] ?? nested['status'] ?? 'Menunggu').toString(),
      total: rawTotal is num ? rawTotal.round() : int.tryParse('$rawTotal') ?? 0,
      paymentMethod: (map['payment_method'] ?? nested['paymentMethod'] ?? 'QRIS').toString(),
      deliveryMode: (map['delivery_mode'] ?? nested['deliveryMode'] ?? 'Kirim ke Rumah').toString(),
      createdAt: (map['created_at'] ?? nested['createdAt'] ?? '').toString(),
      itemCount: itemsRaw is List ? itemsRaw.length : 0,
      address: (map['address'] ?? nested['address'] ?? '').toString(),
    );
  }
}

/// Voucher aktif milik Member dari `nf_member_get_portal`.
class MemberVoucher {
  const MemberVoucher({
    required this.voucherCode,
    required this.title,
    required this.discountRp,
    this.status = 'active',
  });

  final String voucherCode;
  final String title;
  final int discountRp;
  final String status;

  factory MemberVoucher.fromMap(Map<String, dynamic> map) {
    final disc = map['discount_rp'] ?? map['discountRp'] ?? 0;
    return MemberVoucher(
      voucherCode: (map['voucher_code'] ?? map['voucherCode'] ?? '').toString(),
      title: (map['title'] ?? 'Voucher Belanja').toString(),
      discountRp: disc is num ? disc.round() : int.tryParse('$disc') ?? 0,
      status: (map['status'] ?? 'active').toString(),
    );
  }
}
