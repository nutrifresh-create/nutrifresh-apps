import 'dart:ui';

import '../../core/utils/qris_engine.dart';
import '../../core/utils/terbilang.dart';

/// Helper aman pengganti `.firstOrNull` tanpa ketergantungan `package:collection`.
T? firstOrNullOf<T>(Iterable<T> items) => items.isEmpty ? null : items.first;

/// Helper parsing angka aman dari JSON Supabase.
double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.').trim()) ?? fallback;
  return fallback;
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v.replaceAll(RegExp(r'[^0-9-]'), '')) ?? fallback;
  return fallback;
}

String asStr(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = '$v'.trim();
  return s.isEmpty ? fallback : s;
}

bool asBool(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final l = v.trim().toLowerCase();
    if (l == 'true' || l == '1' || l == 'yes') return true;
    if (l == 'false' || l == '0' || l == 'no') return false;
  }
  return fallback;
}

DateTime asDateTime(dynamic v, [DateTime? fallback]) {
  if (v is DateTime) return v;
  if (v is String && v.trim().isNotEmpty) {
    final parsed = DateTime.tryParse(v.trim());
    if (parsed != null) return parsed;
  }
  if (v is num && v > 0) {
    return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  }
  return fallback ?? DateTime.now();
}

/// Gabungkan kolom relasional + kolom JSONB `data` dari tabel `nf_*`.
Map<String, dynamic> unwrapNfRow(Map<String, dynamic> row) {
  final out = <String, dynamic>{};
  final inner = row['data'];
  if (inner is Map) {
    for (final e in inner.entries) {
      out['${e.key}'] = e.value;
    }
  }
  for (final e in row.entries) {
    if (e.key == 'data') continue;
    if (e.value != null) {
      out[e.key] = e.value;
    }
  }
  return out;
}

/// Mood warna per tab POS + siklus 5 warna botani hidup setiap 10 detik di layar Kasir.
class PosTabMood {
  const PosTabMood({
    required this.key,
    required this.label,
    required this.subtitle,
    required this.accent,
    required this.heroStart,
    required this.heroEnd,
    required this.softLight,
    required this.softDark,
  });

  final String key;
  final String label;
  final String subtitle;
  final Color accent;
  final Color heroStart;
  final Color heroEnd;
  final Color softLight;
  final Color softDark;

  static const kasir = PosTabMood(
    key: 'kasir',
    label: 'Kasir POS',
    subtitle: 'Jualan cepat, timbang & cetak struk',
    accent: Color(0xFF0F766E),
    heroStart: Color(0xFF0B4F4A),
    heroEnd: Color(0xFF15803D),
    softLight: Color(0xFFF3FAF7),
    softDark: Color(0xFF0B1915),
  );

  static const pesanan = PosTabMood(
    key: 'pesanan',
    label: 'Pesanan',
    subtitle: 'Order Online & PO Parsel',
    accent: Color(0xFF4F46E5),
    heroStart: Color(0xFF312E81),
    heroEnd: Color(0xFF6366F1),
    softLight: Color(0xFFF5F4FF),
    softDark: Color(0xFF111226),
  );

  static const stok = PosTabMood(
    key: 'stok',
    label: 'Stok',
    subtitle: 'Produk, Kulak, Minus & Dapur',
    accent: Color(0xFF0284C7),
    heroStart: Color(0xFF0C4A6E),
    heroEnd: Color(0xFF0EA5E9),
    softLight: Color(0xFFF2F9FE),
    softDark: Color(0xFF0B1722),
  );

  static const laporan = PosTabMood(
    key: 'laporan',
    label: 'Laporan',
    subtitle: 'Penjualan, Durian & Shift Kas',
    accent: Color(0xFF15803D),
    heroStart: Color(0xFF14532D),
    heroEnd: Color(0xFF16A34A),
    softLight: Color(0xFFF3FBF5),
    softDark: Color(0xFF0B1C12),
  );

  static const kelola = PosTabMood(
    key: 'kelola',
    label: 'Kelola',
    subtitle: 'Member, Printer, Cabang & Atur',
    accent: Color(0xFFD97706),
    heroStart: Color(0xFF78350F),
    heroEnd: Color(0xFFF59E0B),
    softLight: Color(0xFFFFFAF1),
    softDark: Color(0xFF1D150A),
  );

  /// 5 palet alami untuk animasi Living Hero 10 detik di layar Kasir.
  static const List<PosTabMood> kasirAmbient = [
    kasir,
    PosTabMood(
      key: 'kasir',
      label: 'Kasir POS',
      subtitle: 'Jualan cepat, timbang & cetak struk',
      accent: Color(0xFF15803D),
      heroStart: Color(0xFF14532D),
      heroEnd: Color(0xFF16A34A),
      softLight: Color(0xFFF3FBF5),
      softDark: Color(0xFF0B1C12),
    ),
    PosTabMood(
      key: 'kasir',
      label: 'Kasir POS',
      subtitle: 'Jualan cepat, timbang & cetak struk',
      accent: Color(0xFF0284C7),
      heroStart: Color(0xFF0C4A6E),
      heroEnd: Color(0xFF0284C7),
      softLight: Color(0xFFF2F9FE),
      softDark: Color(0xFF0B1722),
    ),
    PosTabMood(
      key: 'kasir',
      label: 'Kasir POS',
      subtitle: 'Jualan cepat, timbang & cetak struk',
      accent: Color(0xFFC2410C),
      heroStart: Color(0xFF7C2D12),
      heroEnd: Color(0xFFEA580C),
      softLight: Color(0xFFFFF8F3),
      softDark: Color(0xFF1E120B),
    ),
    PosTabMood(
      key: 'kasir',
      label: 'Kasir POS',
      subtitle: 'Jualan cepat, timbang & cetak struk',
      accent: Color(0xFF6D28D9),
      heroStart: Color(0xFF3B0764),
      heroEnd: Color(0xFF7C3AED),
      softLight: Color(0xFFF9F5FF),
      softDark: Color(0xFF160E24),
    ),
  ];

  static PosTabMood forKey(String key) {
    switch (key) {
      case 'pesanan':
        return pesanan;
      case 'stok':
        return stok;
      case 'laporan':
        return laporan;
      case 'kelola':
        return kelola;
      default:
        return kasir;
    }
  }
}

/// Profil sesi staf/owner aktif di POS.
class PosUserProfile {
  const PosUserProfile({
    required this.name,
    required this.email,
    required this.role,
    required this.employeeId,
    required this.isOwner,
    required this.loginContext, // 'owner_google' | 'personal_phone' | 'store_terminal' | 'offline_cache'
    this.branchId = 'cabang-1',
    this.avatarUrl = '',
  });

  final String name;
  final String email;
  final String role;
  final String employeeId;
  final bool isOwner;
  final String loginContext;
  final String branchId;
  final String avatarUrl;

  bool get isKepalaToko => role.toLowerCase().contains('kepala toko');

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'role': role,
        'employeeId': employeeId,
        'isOwner': isOwner,
        'loginContext': loginContext,
        'branchId': branchId,
        'avatarUrl': avatarUrl,
      };

  factory PosUserProfile.fromJson(Map<String, dynamic> m) => PosUserProfile(
        name: asStr(m['name'], 'Kasir'),
        email: asStr(m['email']),
        role: asStr(m['role'], 'Kasir & Operasional'),
        employeeId: asStr(m['employeeId']),
        isOwner: asBool(m['isOwner']),
        loginContext: asStr(m['loginContext'], 'personal_phone'),
        branchId: asStr(m['branchId'], 'cabang-1'),
        avatarUrl: asStr(m['avatarUrl']),
      );
}

/// Resep bahan (misal untuk Jus "Buat Segar").
class PosRecipeIngredient {
  const PosRecipeIngredient({required this.id, required this.qty, this.name = ''});
  final String id;
  final double qty;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'qty': qty, if (name.isNotEmpty) 'name': name};

  factory PosRecipeIngredient.fromJson(Map<String, dynamic> m) => PosRecipeIngredient(
        id: asStr(m['id']),
        qty: asDouble(m['qty']),
        name: asStr(m['name']),
      );
}

/// Master produk di katalog kasir & stok (mendukung stok minus & Durian fleksibel/paket).
class PosProduct {
  const PosProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.barcode,
    required this.price,
    required this.cost,
    required this.stock,
    required this.minStock,
    required this.active,
    this.imgUrl = '',
    this.isDynamicPrice = false,
    this.bundleQty = 0,
    this.bundlePrice = 0,
    this.resellerPrice = 0,
    this.employeePrice = 0,
    this.priceNote = '',
    this.isObral = false,
    this.originalPrice = 0,
    this.juiceRecipe = const [],
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final String barcode;
  final double price;
  final double cost;
  final double stock; // boleh negatif (stok minus v164.0!)
  final double minStock;
  final bool active;
  final String imgUrl;
  final bool isDynamicPrice;
  final int bundleQty;
  final double bundlePrice;
  final double resellerPrice;
  final double employeePrice;
  final String priceNote;
  final bool isObral;
  final double originalPrice;
  final List<PosRecipeIngredient> juiceRecipe;

  bool get isDurian => isDurianText(name, category);
  bool get isSupply => category.toLowerCase().contains('bahan & perlengkapan');
  bool get isMadeToOrderJuice => category.toLowerCase().contains('jus');
  bool get canSellMinus => !isSupply;
  bool get hasBundlePromo => !isDynamicPrice && bundleQty >= 2 && bundlePrice > 0;
  bool get isHiddenInternal => isSupply && price <= 0;

  double get defaultUnitStep => unit.toLowerCase() == 'gram' ? 100.0 : 1.0;
  double get defaultNewCartQty => unit.toLowerCase() == 'gram' ? 1000.0 : 1.0;

  PosProduct copyWith({
    double? stock,
    double? minStock,
    double? cost,
    double? price,
    bool? active,
  }) =>
      PosProduct(
        id: id,
        name: name,
        category: category,
        unit: unit,
        barcode: barcode,
        price: price ?? this.price,
        cost: cost ?? this.cost,
        stock: stock ?? this.stock,
        minStock: minStock ?? this.minStock,
        active: active ?? this.active,
        imgUrl: imgUrl,
        isDynamicPrice: isDynamicPrice,
        bundleQty: bundleQty,
        bundlePrice: bundlePrice,
        resellerPrice: resellerPrice,
        employeePrice: employeePrice,
        priceNote: priceNote,
        isObral: isObral,
        originalPrice: originalPrice,
        juiceRecipe: juiceRecipe,
      );

  factory PosProduct.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    var unit = asStr(m['unit'], 'Gram');
    var stock = asDouble(m['stock']);
    if (unit.toLowerCase() == 'kg') {
      unit = 'Gram';
      if (stock > 0 && stock < 500) stock *= 1000;
    }
    final rawRecipe = m['juiceRecipe'];
    final recipe = <PosRecipeIngredient>[];
    if (rawRecipe is List) {
      for (final r in rawRecipe) {
        if (r is Map) {
          recipe.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(r)));
        }
      }
    }
    final img = asStr(m['img_url'], asStr(m['imgUrl'], asStr(m['img'])));
    return PosProduct(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Produk'),
      category: asStr(m['category'], 'Buah Lokal'),
      unit: unit,
      barcode: asStr(m['barcode']),
      price: asDouble(m['price']),
      cost: asDouble(m['cost']),
      stock: stock,
      minStock: asDouble(m['min_stock'], asDouble(m['minStock'])),
      active: m.containsKey('active') ? asBool(m['active'], true) : true,
      imgUrl: img,
      isDynamicPrice: asBool(m['isDynamicPrice']),
      bundleQty: asInt(m['bundleQty']),
      bundlePrice: asDouble(m['bundlePrice']),
      resellerPrice: asDouble(m['resellerPrice']),
      employeePrice: asDouble(m['employeePrice']),
      priceNote: asStr(m['priceNote']),
      isObral: asBool(m['isObral']),
      originalPrice: asDouble(m['originalPrice']),
      juiceRecipe: recipe,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'name': name,
        'category': category,
        'unit': unit,
        'barcode': barcode,
        'price': price,
        'cost': cost,
        'stock': stock,
        'min_stock': minStock,
        'active': active,
        'img_url': imgUrl,
        'isDynamicPrice': isDynamicPrice,
        'bundleQty': bundleQty,
        'bundlePrice': bundlePrice,
        'resellerPrice': resellerPrice,
        'employeePrice': employeePrice,
        'priceNote': priceNote,
        'isObral': isObral,
        'originalPrice': originalPrice,
        'juiceRecipe': juiceRecipe.map((e) => e.toJson()).toList(),
      };
}

/// Item di dalam keranjang kasir aktif.
class PosCartItem {
  const PosCartItem({
    required this.productId,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.normalPrice,
    required this.cost,
    required this.qty,
    this.imgUrl = '',
    this.isCustomPrice = false,
    this.isDynamicPrice = false,
    this.bundleQty = 0,
    this.bundlePrice = 0,
    this.isObral = false,
    this.customNominal = 0,
    this.itemDiscount = 0,
    this.itemNote = '',
    this.juiceRecipe = const [],
    this.linkedPoId = '',
  });

  final String productId;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double normalPrice;
  final double cost;
  final double qty;
  final String imgUrl;
  final bool isCustomPrice;
  final bool isDynamicPrice;
  final int bundleQty;
  final double bundlePrice;
  final bool isObral;
  final int customNominal; // > 0 bila beli nominal (Rp) atau borongan durian
  final int itemDiscount;
  final String itemNote;
  final List<PosRecipeIngredient> juiceRecipe;
  final String linkedPoId;

  int get grossAmount {
    if (customNominal > 0) return roundToThousand(customNominal);
    return calculateLineAmount(
      price: price,
      unit: unit,
      qty: qty,
      bundleQty: isCustomPrice ? 0 : bundleQty,
      bundlePrice: isCustomPrice ? 0 : bundlePrice,
    );
  }

  int get netDiscount => roundToThousand(itemDiscount.clamp(0, grossAmount));

  int get subtotal => (grossAmount - netDiscount).clamp(0, grossAmount);

  double get totalLineCost => (cost * qty) / unitDivisor(unit);

  bool get isDurian => isDurianText(name, category);

  PosCartItem copyWith({
    double? price,
    double? qty,
    bool? isCustomPrice,
    int? customNominal,
    int? itemDiscount,
    String? itemNote,
  }) =>
      PosCartItem(
        productId: productId,
        name: name,
        category: category,
        unit: unit,
        price: price ?? this.price,
        normalPrice: normalPrice,
        cost: cost,
        qty: qty ?? this.qty,
        imgUrl: imgUrl,
        isCustomPrice: isCustomPrice ?? this.isCustomPrice,
        isDynamicPrice: isDynamicPrice,
        bundleQty: bundleQty,
        bundlePrice: bundlePrice,
        isObral: isObral,
        customNominal: customNominal ?? this.customNominal,
        itemDiscount: itemDiscount ?? this.itemDiscount,
        itemNote: itemNote ?? this.itemNote,
        juiceRecipe: juiceRecipe,
        linkedPoId: linkedPoId,
      );

  Map<String, dynamic> toTxItemJson({bool skipStockDeduction = false}) => {
        'id': productId,
        'name': name,
        'category': category,
        'price': price,
        'normalPrice': normalPrice,
        'isCustomPrice': isCustomPrice,
        'isDynamicPrice': isDynamicPrice,
        'cost': cost,
        'totalLineCost': totalLineCost.round(),
        'qty': qty,
        'unit': unit,
        'isObral': isObral,
        'itemDiscount': netDiscount,
        'subtotal': subtotal,
        'itemNote': itemNote,
        if (juiceRecipe.isNotEmpty)
          'juiceRecipe': juiceRecipe.map((e) => e.toJson()).toList(),
        'skipStockDeduction': skipStockDeduction,
        if (linkedPoId.isNotEmpty) 'linkedPoId': linkedPoId,
      };

  Map<String, dynamic> toStorageJson() => {
        'productId': productId,
        'name': name,
        'category': category,
        'unit': unit,
        'price': price,
        'normalPrice': normalPrice,
        'cost': cost,
        'qty': qty,
        'imgUrl': imgUrl,
        'isCustomPrice': isCustomPrice,
        'isDynamicPrice': isDynamicPrice,
        'bundleQty': bundleQty,
        'bundlePrice': bundlePrice,
        'isObral': isObral,
        'customNominal': customNominal,
        'itemDiscount': itemDiscount,
        'itemNote': itemNote,
        'juiceRecipe': juiceRecipe.map((e) => e.toJson()).toList(),
        'linkedPoId': linkedPoId,
      };

  factory PosCartItem.fromStorageJson(Map<String, dynamic> m) {
    final rr = m['juiceRecipe'];
    final list = <PosRecipeIngredient>[];
    if (rr is List) {
      for (final e in rr) {
        if (e is Map) list.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    return PosCartItem(
      productId: asStr(m['productId'], asStr(m['id'])),
      name: asStr(m['name']),
      category: asStr(m['category']),
      unit: asStr(m['unit'], 'Gram'),
      price: asDouble(m['price']),
      normalPrice: asDouble(m['normalPrice'], asDouble(m['price'])),
      cost: asDouble(m['cost']),
      qty: asDouble(m['qty'], 1),
      imgUrl: asStr(m['imgUrl']),
      isCustomPrice: asBool(m['isCustomPrice']),
      isDynamicPrice: asBool(m['isDynamicPrice']),
      bundleQty: asInt(m['bundleQty']),
      bundlePrice: asDouble(m['bundlePrice']),
      isObral: asBool(m['isObral']),
      customNominal: asInt(m['customNominal']),
      itemDiscount: asInt(m['itemDiscount']),
      itemNote: asStr(m['itemNote']),
      juiceRecipe: list,
      linkedPoId: asStr(m['linkedPoId']),
    );
  }
}

/// Tagihan yang diparkir (Hold Bill) lokal.
class PosHeldBill {
  const PosHeldBill({
    required this.id,
    required this.createdAt,
    required this.customerName,
    required this.customerPhone,
    required this.buyerMode,
    required this.salesChannel,
    required this.items,
    required this.total,
    this.note = '',
  });

  final String id;
  final DateTime createdAt;
  final String customerName;
  final String customerPhone;
  final String buyerMode;
  final String salesChannel;
  final List<PosCartItem> items;
  final int total;
  final String note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'customerName': customerName,
        'customerPhone': customerPhone,
        'buyerMode': buyerMode,
        'salesChannel': salesChannel,
        'items': items.map((e) => e.toStorageJson()).toList(),
        'total': total,
        'note': note,
      };

  factory PosHeldBill.fromJson(Map<String, dynamic> m) {
    final rawItems = m['items'];
    final items = <PosCartItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) items.add(PosCartItem.fromStorageJson(Map<String, dynamic>.from(e)));
      }
    }
    return PosHeldBill(
      id: asStr(m['id']),
      createdAt: asDateTime(m['createdAt']),
      customerName: asStr(m['customerName'], 'Pelanggan Umum'),
      customerPhone: asStr(m['customerPhone']),
      buyerMode: asStr(m['buyerMode'], 'reguler'),
      salesChannel: asStr(m['salesChannel'], 'Offline / Toko'),
      items: items,
      total: asInt(m['total']),
      note: asStr(m['note']),
    );
  }
}

/// Voucher aktif milik member (dari `nf_pos_get_member_details`).
class PosMemberVoucher {
  const PosMemberVoucher({
    required this.id,
    required this.code,
    required this.title,
    required this.discountRp,
    required this.minSpend,
    this.source = 'member_voucher', // 'member_voucher' | 'promo_code'
    this.expiresAt,
  });

  final String id;
  final String code;
  final String title;
  final int discountRp;
  final int minSpend;
  final String source;
  final DateTime? expiresAt;

  factory PosMemberVoucher.fromJson(Map<String, dynamic> m) => PosMemberVoucher(
        id: asStr(m['id']),
        code: asStr(m['voucher_code'], asStr(m['code'])),
        title: asStr(m['title'], 'Voucher Diskon'),
        discountRp: asInt(m['discount_rp'], asInt(m['discountRp'])),
        minSpend: asInt(m['min_spend'], asInt(m['minSpend'])),
        source: asStr(m['source'], 'member_voucher'),
        expiresAt: m['expires_at'] != null ? asDateTime(m['expires_at']) : null,
      );
}

/// Member CRM NutriFresh (`nf_members`).
class PosMember {
  const PosMember({
    required this.id,
    required this.name,
    required this.phone,
    this.email = '',
    this.memberCode = '',
    this.tier = 'Fresh',
    this.points = 0,
    this.visits = 0,
    this.totalSpend = 0,
    this.isGuest = false,
    this.activeVouchers = const [],
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final String memberCode;
  final String tier;
  final int points;
  final int visits;
  final int totalSpend;
  final bool isGuest;
  final List<PosMemberVoucher> activeVouchers;

  factory PosMember.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawV = m['activeVouchers'] ?? m['vouchers'];
    final vouchers = <PosMemberVoucher>[];
    if (rawV is List) {
      for (final v in rawV) {
        if (v is Map) vouchers.add(PosMemberVoucher.fromJson(Map<String, dynamic>.from(v)));
      }
    }
    return PosMember(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Member'),
      phone: normalizePhoneId(asStr(m['phone'])),
      email: asStr(m['email']),
      memberCode: asStr(m['member_code'], asStr(m['memberCode'])),
      tier: asStr(m['tier'], 'Fresh'),
      points: asInt(m['points']),
      visits: asInt(m['visits']),
      totalSpend: asInt(m['total_spend'], asInt(m['totalSpend'])),
      isGuest: asBool(m['isGuest'], asBool(m['isGuestCustomer'])),
      activeVouchers: vouchers,
    );
  }
}

/// Reseller terdaftar (`nf_resellers`).
class PosReseller {
  const PosReseller({
    required this.id,
    required this.name,
    required this.shopName,
    required this.phone,
    this.address = '',
    this.status = 'Aktif',
    this.totalOrders = 0,
    this.totalSpend = 0,
  });

  final String id;
  final String name;
  final String shopName;
  final String phone;
  final String address;
  final String status;
  final int totalOrders;
  final int totalSpend;

  String get displayLabel => shopName.isNotEmpty ? '$name ($shopName)' : name;

  factory PosReseller.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosReseller(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Reseller'),
      shopName: asStr(m['shop_name'], asStr(m['shopName'])),
      phone: normalizePhoneId(asStr(m['phone'])),
      address: asStr(m['address']),
      status: asStr(m['status'], 'Aktif'),
      totalOrders: asInt(m['total_orders'], asInt(m['totalOrders'])),
      totalSpend: asInt(m['total_spend'], asInt(m['totalSpend'])),
    );
  }
}

/// Karyawan (`nf_employees`) untuk login PIN Terminal & mode pembeli Karyawan.
class PosEmployee {
  const PosEmployee({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.branch,
    required this.status,
  });

  final String id;
  final String name;
  final String email;
  final String role;
  final String branch;
  final String status;

  bool get isDummyTerminalAccount =>
      name.toLowerCase().contains('perangkat kasir');
  bool get isActive => status.toLowerCase() != 'non-aktif';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'role': role,
        'branch': branch,
        'status': status,
      };

  factory PosEmployee.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosEmployee(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Karyawan'),
      email: asStr(m['email']),
      role: asStr(m['role'], 'Kasir & Operasional'),
      branch: asStr(m['branch'], 'cabang-1'),
      status: asStr(m['status'], 'Aktif'),
    );
  }
}

/// Konfigurasi cabang toko (`store_settings.branches[]`).
class PosBranch {
  const PosBranch({
    required this.id,
    required this.name,
    this.address = '',
    this.waNumber = '',
    this.active = true,
  });

  final String id;
  final String name;
  final String address;
  final String waNumber;
  final bool active;

  factory PosBranch.fromJson(Map<String, dynamic> m) => PosBranch(
        id: asStr(m['id'], 'cabang-1'),
        name: asStr(m['name'], 'Cabang 1 - Cilacap Tengah'),
        address: asStr(m['address']),
        waNumber: asStr(m['waNumber'], asStr(m['wa'])),
        active: m.containsKey('active') ? asBool(m['active'], true) : true,
      );
}

/// Pengaturan toko global dari `nf_settings(id = 'store_settings')`.
class PosStoreSettings {
  const PosStoreSettings({
    this.storeName = 'NutriFresh Buah & Parsel',
    this.storeAddress = 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah',
    this.waNumber = '6281338082277',
    this.receiptHeaderSub = 'Buah Segar Pilihan & Parsel',
    this.receiptFooterText = 'Terima kasih sudah berbelanja di NutriFresh!',
    this.thermalWidth = '58mm',
    this.scaleBarcodeMode = 'weight', // 'weight' | 'price10' | 'price100'
    this.qrisActiveBank = 'mandiri',
    this.qrisMandiriPayload = QrisEngine.defaultMandiriPayload,
    this.qrisBriPayload = QrisEngine.defaultBriPayload,
    this.bankTransferInfo = '',
    this.pointsEnabled = true,
    this.pointsRpPerPoint = 1000,
    this.pointsRedeemUnit = 50,
    this.pointsRedeemRp = 1000,
    this.pointsMaxRedeemPercent = 50,
    this.pointsExcludeObral = true,
    this.memberDiscountType = 'none', // 'none' | 'percent' | 'nominal'
    this.memberDiscountValue = 0,
    this.closingChecklistItems = defaultClosingChecklist,
    this.branches = const [
      PosBranch(
        id: 'cabang-1',
        name: 'Cabang 1 - Cilacap Tengah',
        address: 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah',
        waNumber: '6281338082277',
      ),
    ],
  });

  static const List<String> defaultClosingChecklist = [
    'Uang fisik di laci kasir sudah dihitung ulang',
    'Semua mutasi QRIS & Transfer hari ini sudah dicek masuk',
    'Buah sisa / dingin sudah dirapikan ke chiller / keranjang',
    'Buah rusak / busuk hari ini sudah diinput ke menu Waste',
    'Meja kasir, timbangan & area toko sudah bersih',
    'Kertas struk thermal & baterai HP/tablet siap untuk shift berikutnya',
    'Lampu, AC/kipas & pintu toko aman terkunci',
  ];

  final String storeName;
  final String storeAddress;
  final String waNumber;
  final String receiptHeaderSub;
  final String receiptFooterText;
  final String thermalWidth;
  final String scaleBarcodeMode;
  final String qrisActiveBank;
  final String qrisMandiriPayload;
  final String qrisBriPayload;
  final String bankTransferInfo;
  final bool pointsEnabled;
  final int pointsRpPerPoint;
  final int pointsRedeemUnit;
  final int pointsRedeemRp;
  final int pointsMaxRedeemPercent;
  final bool pointsExcludeObral;
  final String memberDiscountType;
  final double memberDiscountValue;
  final List<String> closingChecklistItems;
  final List<PosBranch> branches;

  String payloadForBank(String bank) {
    if (bank == 'bri') {
      return qrisBriPayload.isNotEmpty ? qrisBriPayload : QrisEngine.defaultBriPayload;
    }
    return qrisMandiriPayload.isNotEmpty
        ? qrisMandiriPayload
        : QrisEngine.defaultMandiriPayload;
  }

  PosBranch branchById(String id) {
    for (final b in branches) {
      if (b.id == id) return b;
    }
    return branches.isNotEmpty
        ? branches.first
        : const PosBranch(id: 'cabang-1', name: 'Cabang 1 - Cilacap Tengah');
  }

  factory PosStoreSettings.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawBranches = m['branches'];
    final branches = <PosBranch>[];
    if (rawBranches is List) {
      for (final b in rawBranches) {
        if (b is Map) branches.add(PosBranch.fromJson(Map<String, dynamic>.from(b)));
      }
    }
    final rawChecklist = m['closingChecklistItems'];
    final checklist = <String>[];
    if (rawChecklist is List) {
      for (final item in rawChecklist) {
        final s = asStr(item);
        if (s.isNotEmpty) checklist.add(s);
      }
    }
    return PosStoreSettings(
      storeName: asStr(m['storeName'], 'NutriFresh Buah & Parsel'),
      storeAddress: asStr(m['storeAddress'], 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah'),
      waNumber: asStr(m['waNumber'], '6281338082277'),
      receiptHeaderSub: asStr(m['receiptHeaderSub'], 'Buah Segar Pilihan & Parsel'),
      receiptFooterText: asStr(m['receiptFooterText'], 'Terima kasih sudah berbelanja di NutriFresh!'),
      thermalWidth: asStr(m['thermalWidth'], '58mm'),
      scaleBarcodeMode: asStr(m['scaleBarcodeMode'], 'weight'),
      qrisActiveBank: asStr(m['qrisActiveBank'], 'mandiri').toLowerCase() == 'bri' ? 'bri' : 'mandiri',
      qrisMandiriPayload: asStr(m['qrisMandiriPayload'], QrisEngine.defaultMandiriPayload),
      qrisBriPayload: asStr(m['qrisBriPayload'], QrisEngine.defaultBriPayload),
      bankTransferInfo: asStr(m['bankTransferInfo']),
      pointsEnabled: m.containsKey('pointsEnabled') ? asBool(m['pointsEnabled'], true) : true,
      pointsRpPerPoint: asInt(m['pointsRpPerPoint'], 1000).clamp(100, 1000000),
      pointsRedeemUnit: asInt(m['pointsRedeemUnit'], 50).clamp(1, 100000),
      pointsRedeemRp: asInt(m['pointsRedeemRp'], 1000).clamp(100, 1000000),
      pointsMaxRedeemPercent: asInt(m['pointsMaxRedeemPercent'], 50).clamp(5, 100),
      pointsExcludeObral: m.containsKey('pointsExcludeObral') ? asBool(m['pointsExcludeObral'], true) : true,
      memberDiscountType: asStr(m['memberDiscountType'], 'none'),
      memberDiscountValue: asDouble(m['memberDiscountValue']),
      closingChecklistItems: checklist.isEmpty ? defaultClosingChecklist : checklist,
      branches: branches.isEmpty
          ? const [
              PosBranch(
                id: 'cabang-1',
                name: 'Cabang 1 - Cilacap Tengah',
                address: 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah',
                waNumber: '6281338082277',
              ),
            ]
          : branches,
    );
  }
}

/// State shift kasir hidup (`nf_settings` id `'active_shift_state'`).
class PosShiftState {
  const PosShiftState({
    this.status = 'closed', // 'open' | 'closed'
    this.openedAt,
    this.openedBy = '',
    this.initialCash = 200000,
    this.cashSales = 0,
    this.cashInManual = 0,
    this.cashExpenses = 0,
    this.lastClosedAt,
  });

  final String status;
  final DateTime? openedAt;
  final String openedBy;
  final int initialCash;
  final int cashSales;
  final int cashInManual;
  final int cashExpenses;
  final DateTime? lastClosedAt;

  bool get isOpen => status == 'open';
  int get expectedCash => initialCash + cashSales + cashInManual - cashExpenses;

  bool get isStale {
    if (!isOpen || openedAt == null) return false;
    final openWib = toWib(openedAt!);
    final now = nowWib();
    final diffHours = now.difference(openWib).inHours;
    final diffDay = openWib.year != now.year ||
        openWib.month != now.month ||
        openWib.day != now.day;
    return diffHours >= 9 || diffDay;
  }

  PosShiftState copyWith({
    String? status,
    DateTime? openedAt,
    String? openedBy,
    int? initialCash,
    int? cashSales,
    int? cashInManual,
    int? cashExpenses,
    DateTime? lastClosedAt,
  }) =>
      PosShiftState(
        status: status ?? this.status,
        openedAt: openedAt ?? this.openedAt,
        openedBy: openedBy ?? this.openedBy,
        initialCash: initialCash ?? this.initialCash,
        cashSales: cashSales ?? this.cashSales,
        cashInManual: cashInManual ?? this.cashInManual,
        cashExpenses: cashExpenses ?? this.cashExpenses,
        lastClosedAt: lastClosedAt ?? this.lastClosedAt,
      );

  Map<String, dynamic> toJson() => {
        'status': status,
        'openedAt': openedAt?.toIso8601String(),
        'openedBy': openedBy,
        'initialCash': initialCash,
        'cashSales': cashSales,
        'cashInManual': cashInManual,
        'cashExpenses': cashExpenses,
        'lastClosedAt': lastClosedAt?.toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };

  factory PosShiftState.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosShiftState(
      status: asStr(m['status'], 'closed') == 'open' ? 'open' : 'closed',
      openedAt: m['openedAt'] != null ? asDateTime(m['openedAt']) : null,
      openedBy: asStr(m['openedBy']),
      initialCash: asInt(m['initialCash'], 200000),
      cashSales: asInt(m['cashSales']),
      cashInManual: asInt(m['cashInManual']),
      cashExpenses: asInt(m['cashExpenses']),
      lastClosedAt: m['lastClosedAt'] != null ? asDateTime(m['lastClosedAt']) : null,
    );
  }
}

/// Pengeluaran / Kas Keluar / Kas Masuk Manual (`nf_expenses`).
class PosExpense {
  const PosExpense({
    required this.id,
    required this.date,
    required this.cashier,
    required this.description,
    required this.amount,
    required this.category, // operasional | ongkir_maxim | belanja_darurat | prive | kulakan_cash | kas_masuk
    this.status = 'active',
  });

  final String id;
  final DateTime date;
  final String cashier;
  final String description;
  final int amount;
  final String category;
  final String status;

  bool get isVoided => status == 'voided';
  bool get isCashIn => category == 'kas_masuk';

  factory PosExpense.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosExpense(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['expense_date']),
      cashier: asStr(m['cashier'], 'Kasir'),
      description: asStr(m['description']),
      amount: asInt(m['amount']),
      category: asStr(m['category'], 'operasional'),
      status: asStr(m['status'], 'active'),
    );
  }
}

/// Item di dalam transaksi tersimpan (`nf_transactions.data.items[]`).
class PosTxLineItem {
  const PosTxLineItem({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.cost,
    required this.totalLineCost,
    required this.qty,
    required this.subtotal,
    this.itemDiscount = 0,
    this.itemNote = '',
    this.isCustomPrice = false,
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double cost;
  final double totalLineCost;
  final double qty;
  final int subtotal;
  final int itemDiscount;
  final String itemNote;
  final bool isCustomPrice;

  bool get isDurian => isDurianText(name, category);

  factory PosTxLineItem.fromJson(Map<String, dynamic> m) {
    final qty = asDouble(m['qty'], 1);
    final unit = asStr(m['unit'], 'Gram');
    final cost = asDouble(m['cost']);
    final tlc = m.containsKey('totalLineCost')
        ? asDouble(m['totalLineCost'])
        : (cost * qty) / unitDivisor(unit);
    return PosTxLineItem(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Produk'),
      category: asStr(m['category']),
      unit: unit,
      price: asDouble(m['price']),
      cost: cost,
      totalLineCost: tlc,
      qty: qty,
      subtotal: asInt(m['subtotal']),
      itemDiscount: asInt(m['itemDiscount']),
      itemNote: asStr(m['itemNote']),
      isCustomPrice: asBool(m['isCustomPrice']),
    );
  }
}

/// Transaksi POS tersimpan (`nf_transactions`).
class PosTransaction {
  const PosTransaction({
    required this.id,
    required this.date,
    required this.cashier,
    required this.salesChannel,
    required this.paymentMethod,
    required this.customerName,
    required this.customerPhone,
    required this.buyerMode,
    required this.items,
    required this.subtotalItems,
    required this.total,
    required this.totalCost,
    required this.grossProfit,
    required this.status,
    this.branchId = 'cabang-1',
    this.receiptToken = '',
    this.platformFee = 0,
    this.memberDiscount = 0,
    this.overallDiscount = 0,
    this.voucherCode = '',
    this.voucherTitle = '',
    this.voucherDiscount = 0,
    this.pointsRedeemed = 0,
    this.pointsRedeemDiscount = 0,
    this.pointsEarned = 0,
    this.pointsBefore = 0,
    this.pointsAfter = 0,
    this.prepaidDp = 0,
    this.remainingDue = 0,
    this.cash = 0,
    this.change = 0,
    this.splitCash = 0,
    this.splitQris = 0,
    this.splitTransfer = 0,
    this.qrisVerified = false,
    this.piutangStatus = '',
    this.piutangPaidMethod = '',
    this.piutangDueDate = '',
    this.referenceNote = '',
    this.paymentProofImg = '',
    this.isOfflinePending = false,
  });

  final String id;
  final DateTime date;
  final String cashier;
  final String salesChannel;
  final String paymentMethod;
  final String customerName;
  final String customerPhone;
  final String buyerMode;
  final List<PosTxLineItem> items;
  final int subtotalItems;
  final int total;
  final int totalCost;
  final int grossProfit;
  final String status; // 'success' | 'cancelled'
  final String branchId;
  final String receiptToken;
  final int platformFee;
  final int memberDiscount;
  final int overallDiscount;
  final String voucherCode;
  final String voucherTitle;
  final int voucherDiscount;
  final int pointsRedeemed;
  final int pointsRedeemDiscount;
  final int pointsEarned;
  final int pointsBefore;
  final int pointsAfter;
  final int prepaidDp;
  final int remainingDue;
  final int cash;
  final int change;
  final int splitCash;
  final int splitQris;
  final int splitTransfer;
  final bool qrisVerified;
  final String piutangStatus;
  final String piutangPaidMethod;
  final String piutangDueDate;
  final String referenceNote;
  final String paymentProofImg;
  final bool isOfflinePending;

  bool get isCancelled => status == 'cancelled' || status == 'voided';
  int get netDue => (total - prepaidDp).clamp(0, total);

  /// Kas efektif masuk laci pada shift berjalan.
  int get effectiveCashInShift {
    if (isCancelled) return 0;
    if (paymentMethod == 'Tunai') return netDue;
    if (paymentMethod == 'Split') return splitCash;
    if (paymentMethod == 'Piutang' &&
        piutangStatus == 'lunas' &&
        piutangPaidMethod == 'Tunai') {
      return netDue;
    }
    return 0;
  }

  int get effectiveQris {
    if (isCancelled) return 0;
    if (paymentMethod == 'QRIS') return netDue;
    if (paymentMethod == 'Split') return splitQris;
    if (paymentMethod == 'Piutang' &&
        piutangStatus == 'lunas' &&
        piutangPaidMethod == 'QRIS') {
      return netDue;
    }
    return 0;
  }

  int get effectiveTransfer {
    if (isCancelled) return 0;
    if (paymentMethod == 'Transfer' || paymentMethod == 'Debit') return netDue;
    if (paymentMethod == 'Split') return splitTransfer;
    if (paymentMethod == 'Piutang' &&
        piutangStatus == 'lunas' &&
        piutangPaidMethod == 'Transfer') {
      return netDue;
    }
    return 0;
  }

  bool get hasDurian => items.any((i) => i.isDurian);

  factory PosTransaction.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawItems = m['items'];
    final items = <PosTxLineItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) items.add(PosTxLineItem.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    final split = m['splitPayments'] is Map
        ? Map<String, dynamic>.from(m['splitPayments'] as Map)
        : const <String, dynamic>{};
    return PosTransaction(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['tx_date']),
      cashier: asStr(m['cashier'], 'Kasir'),
      salesChannel: asStr(m['salesChannel'], asStr(m['channel'], 'Offline / Toko')),
      paymentMethod: asStr(m['paymentMethod'], asStr(m['payment_method'], 'Tunai')),
      customerName: asStr(m['customerName'], asStr(m['customer_name'], 'Pelanggan Umum')),
      customerPhone: asStr(m['customerPhone'], asStr(m['customer_phone'])),
      buyerMode: asStr(m['buyerMode'], 'reguler'),
      items: items,
      subtotalItems: asInt(m['subtotalItems'], asInt(m['total'])),
      total: asInt(m['total']),
      totalCost: asInt(m['totalCost']),
      grossProfit: asInt(m['grossProfit'], asInt(m['profit'])),
      status: asStr(m['status'], 'success'),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      receiptToken: asStr(m['receiptToken']),
      platformFee: asInt(m['platformFee']),
      memberDiscount: asInt(m['memberDiscount']),
      overallDiscount: asInt(m['overallDiscount']),
      voucherCode: asStr(m['voucherCode']),
      voucherTitle: asStr(m['voucherTitle']),
      voucherDiscount: asInt(m['voucherDiscount']),
      pointsRedeemed: asInt(m['pointsRedeemed']),
      pointsRedeemDiscount: asInt(m['pointsRedeemDiscount']),
      pointsEarned: asInt(m['pointsEarned']),
      pointsBefore: asInt(m['pointsBefore']),
      pointsAfter: asInt(m['pointsAfter']),
      prepaidDp: asInt(m['prepaidDp']),
      remainingDue: asInt(m['remainingDue'], asInt(m['total'])),
      cash: asInt(m['cash']),
      change: asInt(m['change']),
      splitCash: asInt(split['cash']),
      splitQris: asInt(split['qris']),
      splitTransfer: asInt(split['transfer']),
      qrisVerified: asBool(m['qrisVerified']),
      piutangStatus: asStr(m['piutangStatus']),
      piutangPaidMethod: asStr(m['piutangPaidMethod']),
      piutangDueDate: asStr(m['piutangDueDate']),
      referenceNote: asStr(m['referenceNote']),
      paymentProofImg: asStr(m['paymentProofImg']),
    );
  }
}

/// Rekap terpisah khusus Nutri Durian (mengisolasi porsi durian di dalam nota campur!).
class PosDurianRecap {
  const PosDurianRecap({
    this.txCount = 0,
    this.mixedTxCount = 0,
    this.totalNet = 0,
    this.totalCost = 0,
    this.totalProfit = 0,
    this.cash = 0,
    this.qris = 0,
    this.transfer = 0,
    this.piutang = 0,
  });

  final int txCount;
  final int mixedTxCount;
  final int totalNet;
  final int totalCost;
  final int totalProfit;
  final int cash;
  final int qris;
  final int transfer;
  final int piutang;

  Map<String, dynamic> toJson() => {
        'txCount': txCount,
        'mixedTxCount': mixedTxCount,
        'totalNet': totalNet,
        'totalCost': totalCost,
        'totalProfit': totalProfit,
        'cash': cash,
        'qris': qris,
        'transfer': transfer,
        'piutang': piutang,
      };

  static PosDurianRecap compute(List<PosTransaction> txs, {DateTime? since}) {
    var txCount = 0;
    var mixedCount = 0;
    var netSum = 0;
    var costSum = 0;
    var profitSum = 0;
    var cashSum = 0;
    var qrisSum = 0;
    var tfSum = 0;
    var piutangSum = 0;

    for (final tx in txs) {
      if (tx.isCancelled) continue;
      if (since != null && tx.date.isBefore(since)) continue;
      final durItems = tx.items.where((i) => i.isDurian).toList();
      if (durItems.isEmpty) continue;
      final isMixed = durItems.length < tx.items.length;
      txCount++;
      if (isMixed) mixedCount++;

      final grossAll = tx.items.fold<int>(0, (s, i) => s + i.subtotal);
      final grossDur = durItems.fold<int>(0, (s, i) => s + i.subtotal);
      final ratio = (!isMixed || grossAll <= 0) ? 1.0 : (grossDur / grossAll);

      final durNet = (tx.total * ratio).round();
      final durCost = durItems.fold<double>(0, (s, i) => s + i.totalLineCost).round();
      final durFee = (tx.platformFee * ratio).round();
      netSum += durNet;
      costSum += durCost;
      profitSum += (durNet - durCost - durFee);

      final c = (tx.effectiveCashInShift * ratio).round();
      final q = (tx.effectiveQris * ratio).round();
      final t = (tx.effectiveTransfer * ratio).round();
      final p = (tx.paymentMethod == 'Piutang' && tx.piutangStatus != 'lunas')
          ? durNet
          : 0;
      cashSum += c;
      qrisSum += q;
      tfSum += t;
      piutangSum += p;
    }

    return PosDurianRecap(
      txCount: txCount,
      mixedTxCount: mixedCount,
      totalNet: netSum,
      totalCost: costSum,
      totalProfit: profitSum,
      cash: cashSum,
      qris: qrisSum,
      transfer: tfSum,
      piutang: piutangSum,
    );
  }
}

/// Log tutup shift (`nf_shift_logs`).
class PosShiftLog {
  const PosShiftLog({
    required this.id,
    required this.openedAt,
    required this.closedAt,
    required this.cashier,
    required this.initialCash,
    required this.cashSales,
    required this.cashInManual,
    required this.cashExpenses,
    required this.expectedCash,
    required this.actualCash,
    required this.discrepancy,
    required this.status, // Klop | Kurang | Lebih
    this.qrisSales = 0,
    this.transferSales = 0,
    this.depositToOffice = 0,
    this.note = '',
    this.durianRecap,
    this.checklist = const [],
  });

  final String id;
  final DateTime openedAt;
  final DateTime closedAt;
  final String cashier;
  final int initialCash;
  final int cashSales;
  final int cashInManual;
  final int cashExpenses;
  final int expectedCash;
  final int actualCash;
  final int discrepancy;
  final String status;
  final int qrisSales;
  final int transferSales;
  final int depositToOffice;
  final String note;
  final PosDurianRecap? durianRecap;
  final List<String> checklist;

  Map<String, dynamic> toDataJson() => {
        'id': id,
        'openedAt': openedAt.toIso8601String(),
        'closedAt': closedAt.toIso8601String(),
        'cashier': cashier,
        'initialCash': initialCash,
        'cashSales': cashSales,
        'cashInManual': cashInManual,
        'cashExpenses': cashExpenses,
        'expectedCash': expectedCash,
        'actualCash': actualCash,
        'discrepancy': discrepancy,
        'qrisSales': qrisSales,
        'transferSales': transferSales,
        'depositToOffice': depositToOffice,
        'status': status,
        'recordStatus': 'active',
        'note': note,
        if (durianRecap != null) 'durianRecap': durianRecap!.toJson(),
        'closingChecklist': checklist,
      };
}

/// Perangkat printer Bluetooth paired beserta klasifikasi tipe perangkat.
class PosBluetoothPrinter {
  const PosBluetoothPrinter({
    required this.name,
    required this.address,
    this.majorClass = 0,
  });

  final String name;
  final String address;
  final int majorClass; // Android BluetoothClass.Device.Major (1536 = IMAGING/Printer)

  static final RegExp _printerNameRegex = RegExp(
    r'(rpp|pos|mpt|thermal|print|xp-|ep-|zj-|pt-|gp-|vsc|panda|kassen|iware|blueprint|innerprinter|sunmi|imin|epson|bixolon|star|mtp|spp|58mm|80mm)',
    caseSensitive: false,
  );

  bool get isLikelyPrinter => majorClass == 1536 || _printerNameRegex.hasMatch(name);
  bool get isAudioDevice => majorClass == 1024;
  bool get isWearable => majorClass == 1792;
  bool get isComputerOrPhone => majorClass == 256 || majorClass == 512;

  Map<String, dynamic> toJson() => {
        'name': name,
        'address': address,
        'majorClass': majorClass,
      };

  factory PosBluetoothPrinter.fromJson(Map<String, dynamic> m) => PosBluetoothPrinter(
        name: asStr(m['name'], 'Perangkat Bluetooth'),
        address: asStr(m['address']),
        majorClass: asInt(m['majorClass']),
      );
}

/// Entry antrean transaksi POS offline agar kasir tidak pernah terhenti saat internet putus.
class PosOfflineQueueEntry {
  const PosOfflineQueueEntry({
    required this.txId,
    required this.branchId,
    required this.createdAt,
    required this.txPayload,
    required this.deductions,
    this.memberPayload,
    this.resellerId = '',
    this.piutangBridge,
    this.retryCount = 0,
  });

  final String txId;
  final String branchId;
  final DateTime createdAt;
  final Map<String, dynamic> txPayload;
  final List<Map<String, dynamic>> deductions;
  final Map<String, dynamic>? memberPayload;
  final String resellerId;
  final Map<String, dynamic>? piutangBridge;
  final int retryCount;

  PosOfflineQueueEntry incrementRetry() => PosOfflineQueueEntry(
        txId: txId,
        branchId: branchId,
        createdAt: createdAt,
        txPayload: txPayload,
        deductions: deductions,
        memberPayload: memberPayload,
        resellerId: resellerId,
        piutangBridge: piutangBridge,
        retryCount: retryCount + 1,
      );

  Map<String, dynamic> toJson() => {
        'txId': txId,
        'branchId': branchId,
        'createdAt': createdAt.toIso8601String(),
        'txPayload': txPayload,
        'deductions': deductions,
        'memberPayload': memberPayload,
        'resellerId': resellerId,
        'piutangBridge': piutangBridge,
        'retryCount': retryCount,
      };

  factory PosOfflineQueueEntry.fromJson(Map<String, dynamic> m) => PosOfflineQueueEntry(
        txId: asStr(m['txId']),
        branchId: asStr(m['branchId'], 'cabang-1'),
        createdAt: asDateTime(m['createdAt']),
        txPayload: m['txPayload'] is Map
            ? Map<String, dynamic>.from(m['txPayload'] as Map)
            : const {},
        deductions: (m['deductions'] is List)
            ? (m['deductions'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : const [],
        memberPayload: m['memberPayload'] is Map
            ? Map<String, dynamic>.from(m['memberPayload'] as Map)
            : null,
        resellerId: asStr(m['resellerId']),
        piutangBridge: m['piutangBridge'] is Map
            ? Map<String, dynamic>.from(m['piutangBridge'] as Map)
            : null,
        retryCount: asInt(m['retryCount']),
      );
}
