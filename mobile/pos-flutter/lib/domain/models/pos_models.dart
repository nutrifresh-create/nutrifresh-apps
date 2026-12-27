import 'dart:ui';

import '../../core/config/pos_config.dart';
import '../../core/utils/qris_engine.dart';
import '../../core/utils/terbilang.dart';

export 'pos_ops_models.dart';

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

/// Pastikan path relatif foto katalog (`assets/catalog/...` atau `/assets/...`) selalu menjadi URL penuh
/// agar tampil sempurna di Android APK, Windows PC (.exe), MacBook (.dmg), dan Flutter Web (`/pos/`).
String resolvePosMediaUrl(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  if (clean.startsWith('http://') ||
      clean.startsWith('https://') ||
      clean.startsWith('data:image/')) {
    return clean;
  }
  if (clean.startsWith('/')) {
    return '${PosConfig.webOrigin}$clean';
  }
  if (clean.startsWith('assets/') || clean.startsWith('images/')) {
    return '${PosConfig.webOrigin}/$clean';
  }
  return clean;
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
  const PosRecipeIngredient({
    required this.id,
    required this.qty,
    this.name = '',
    this.unit = '',
  });
  final String id;
  final double qty;
  final String name;
  final String unit;

  Map<String, dynamic> toJson() => {
        'id': id,
        'qty': qty,
        if (name.isNotEmpty) 'name': name,
        if (unit.isNotEmpty) 'unit': unit,
      };

  factory PosRecipeIngredient.fromJson(Map<String, dynamic> m) => PosRecipeIngredient(
        id: asStr(m['id']),
        qty: asDouble(m['qty']),
        name: asStr(m['name']),
        unit: asStr(m['unit']),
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
    this.olahanStock = 0,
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
    this.parcelRecipe = const [],
    this.lowStockRequested = false,
    this.lowStockNote = '',
    this.lowStockRequestedBy = '',
    this.rawData = const {},
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final String barcode;
  final double price;
  final double cost;
  final double stock; // boleh negatif (stok minus v164.0!)
  final double olahanStock; // stok buah kematangan di wadah olahan (prioritas Jus & Buah Potong)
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
  final List<PosRecipeIngredient> parcelRecipe;
  final bool lowStockRequested;
  final String lowStockNote;
  final String lowStockRequestedBy;
  final Map<String, dynamic> rawData;

  bool get isDurian => isDurianText(name, category);
  /// Semua produk Durian otomatis memakai harga manual kasir (+ opsi Berat/Butir),
  /// begitu pula produk lain yang ditandai `isDynamicPrice = true`.
  bool get isManualPrice => isDynamicPrice || isDurian;
  bool get isSupply => category.toLowerCase().contains('bahan & perlengkapan');
  bool get isMadeToOrderJuice => category.toLowerCase().contains('jus');
  bool get isCutFruit =>
      category.toLowerCase().contains('potong') ||
      name.toLowerCase().contains('buah potong');
  int get defaultThinwallFee =>
      asInt(rawData['cutFruitThinwallFee'], price <= 12000 ? 1000 : 2000);
  String get defaultThinwallId =>
      asStr(rawData['cutFruitThinwallId'], 'BHN-THINWALL-3K');
  bool get isParcel =>
      category.toLowerCase().contains('parsel') ||
      category.toLowerCase().contains('parcel');

  /// True jika produk ini adalah SKU varian kelas harga parsel (mis. `Parcel Keranjang 200rb`).
  bool get isParcelTierVariant => rawData['parcelTierVariant'] == true;

  /// Kunci induk wadah parsel (`Parcel Piringan` | `Parcel Keranjang` | `Parcel Box`).
  String get parcelParentKey {
    final raw = asStr(rawData['parcelParentKey']).trim();
    if (raw.isNotEmpty) return raw;
    if (!isParcel) return '';
    final low = name.toLowerCase();
    if (low.contains('piring')) return 'Parcel Piringan';
    if (low.contains('keranjang')) return 'Parcel Keranjang';
    if (low.contains('box') || low.contains('kotak')) return 'Parcel Box';
    return '';
  }

  bool get canSellMinus => !isSupply;
  bool get hasBundlePromo => !isDynamicPrice && bundleQty >= 2 && bundlePrice > 0;
  bool get isHiddenInternal => isSupply && price <= 0;
  /// Kriteria stok menipis (termasuk Bahan & Perlengkapan seperti Wrapping Film!)
  bool get isCriticalStock => active && stock >= 0 && minStock > 0 && stock <= minStock;

  double get defaultUnitStep => unit.toLowerCase() == 'gram' ? 100.0 : 1.0;
  double get defaultNewCartQty => unit.toLowerCase() == 'gram' ? 1000.0 : 1.0;
  String get pluCode => barcode;
  String get displayUnitLabel => formatPriceUnitLabel(unit);

  PosProduct copyWith({
    String? name,
    String? category,
    String? unit,
    String? barcode,
    double? stock,
    double? olahanStock,
    double? minStock,
    double? cost,
    double? price,
    bool? active,
    String? imgUrl,
    bool? isDynamicPrice,
    int? bundleQty,
    double? bundlePrice,
    double? resellerPrice,
    double? employeePrice,
    String? priceNote,
    bool? isObral,
    double? originalPrice,
    List<PosRecipeIngredient>? juiceRecipe,
    List<PosRecipeIngredient>? parcelRecipe,
    bool? lowStockRequested,
    String? lowStockNote,
    String? lowStockRequestedBy,
    Map<String, dynamic>? rawData,
  }) =>
      PosProduct(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        unit: unit ?? this.unit,
        barcode: barcode ?? this.barcode,
        price: price ?? this.price,
        cost: cost ?? this.cost,
        stock: stock ?? this.stock,
        olahanStock: olahanStock ?? this.olahanStock,
        minStock: minStock ?? this.minStock,
        active: active ?? this.active,
        imgUrl: imgUrl ?? this.imgUrl,
        isDynamicPrice: isDynamicPrice ?? this.isDynamicPrice,
        bundleQty: bundleQty ?? this.bundleQty,
        bundlePrice: bundlePrice ?? this.bundlePrice,
        resellerPrice: resellerPrice ?? this.resellerPrice,
        employeePrice: employeePrice ?? this.employeePrice,
        priceNote: priceNote ?? this.priceNote,
        isObral: isObral ?? this.isObral,
        originalPrice: originalPrice ?? this.originalPrice,
        juiceRecipe: juiceRecipe ?? this.juiceRecipe,
        parcelRecipe: parcelRecipe ?? this.parcelRecipe,
        lowStockRequested: lowStockRequested ?? this.lowStockRequested,
        lowStockNote: lowStockNote ?? this.lowStockNote,
        lowStockRequestedBy: lowStockRequestedBy ?? this.lowStockRequestedBy,
        rawData: rawData ?? this.rawData,
      );

  factory PosProduct.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    var unit = asStr(m['unit'], 'Gram');
    var stock = asDouble(m['stock']);
    if (unit.toLowerCase() == 'kg') {
      unit = 'Gram';
      if (stock > 0 && stock < 500) stock *= 1000;
    }
    List<PosRecipeIngredient> parseRecipe(dynamic rawRec) {
      final list = <PosRecipeIngredient>[];
      if (rawRec is List) {
        for (final r in rawRec) {
          if (r is Map) {
            list.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(r)));
          }
        }
      }
      return list;
    }

    final img = resolvePosMediaUrl(asStr(m['img_url'], asStr(m['imgUrl'], asStr(m['img']))));
    return PosProduct(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Produk'),
      category: asStr(m['category'], 'Buah Lokal'),
      unit: unit,
      barcode: asStr(m['barcode']),
      price: asDouble(m['price']),
      cost: asDouble(m['cost']),
      stock: stock,
      olahanStock: asDouble(m['olahan_stock'], asDouble(m['olahanStock'])),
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
      juiceRecipe: parseRecipe(m['juiceRecipe']),
      parcelRecipe: parseRecipe(m['parcelRecipe']),
      lowStockRequested: asBool(m['lowStockRequested']),
      lowStockNote: asStr(m['lowStockNote']),
      lowStockRequestedBy: asStr(m['lowStockRequestedBy']),
      rawData: m,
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
        'olahan_stock': olahanStock,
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
        'parcelRecipe': parcelRecipe.map((e) => e.toJson()).toList(),
        'lowStockRequested': lowStockRequested,
        'lowStockNote': lowStockNote,
        'lowStockRequestedBy': lowStockRequestedBy,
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
  bool get isShippingItem =>
      productId.startsWith('ONGKIR-') || category.toLowerCase() == 'layanan';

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
      imgUrl: resolvePosMediaUrl(asStr(m['imgUrl'])),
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

/// Pengingat anti-lupa untuk Parsel Dadakan yang terjual saat stok ready = 0
/// (pembeli bisa bayar cepat di kasir, lalu staf mencatat isi buah & keranjangnya sebelum Tutup Shift).
class PosPendingParcelTask {
  const PosPendingParcelTask({
    required this.id,
    required this.txId,
    required this.productId,
    required this.productName,
    required this.qty,
    required this.createdAtIso,
  });

  final String id;
  final String txId;
  final String productId;
  final String productName;
  final int qty;
  final String createdAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'txId': txId,
        'productId': productId,
        'productName': productName,
        'qty': qty,
        'createdAtIso': createdAtIso,
      };

  factory PosPendingParcelTask.fromJson(Map<String, dynamic> m) =>
      PosPendingParcelTask(
        id: asStr(m['id']),
        txId: asStr(m['txId']),
        productId: asStr(m['productId']),
        productName: asStr(m['productName'], 'Parsel'),
        qty: asInt(m['qty'], 1).clamp(1, 99),
        createdAtIso: asStr(m['createdAtIso']),
      );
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
    this.rawData = const {},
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
  final Map<String, dynamic> rawData;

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
      rawData: m,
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
    this.rawData = const {},
  });

  final String id;
  final String name;
  final String shopName;
  final String phone;
  final String address;
  final String status;
  final int totalOrders;
  final int totalSpend;
  final Map<String, dynamic> rawData;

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
      rawData: m,
    );
  }
}

/// Karyawan (`nf_employees`) untuk login PIN Terminal, Daftar Karyawan & mode pembeli Karyawan.
class PosEmployee {
  const PosEmployee({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.branch,
    required this.status,
    this.phone = '',
    this.shiftStart = '',
    this.shiftEnd = '',
    this.hasPin = false,
    this.rawData = const {},
  });

  final String id;
  final String name;
  final String email;
  final String role;
  final String branch;
  final String status;
  final String phone;
  final String shiftStart;
  final String shiftEnd;
  final bool hasPin;
  final Map<String, dynamic> rawData;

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
        if (phone.isNotEmpty) 'phone': phone,
        if (shiftStart.isNotEmpty) 'shiftStart': shiftStart,
        if (shiftEnd.isNotEmpty) 'shiftEnd': shiftEnd,
        'hasPin': hasPin,
      };

  factory PosEmployee.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final pinHash = asStr(m['pin_hash'], asStr(m['pinHash'], asStr(m['pin'])));
    return PosEmployee(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Karyawan'),
      email: asStr(m['email']),
      role: asStr(m['role'], 'Kasir & Operasional'),
      branch: asStr(m['branch'], asStr(m['branch_id'], 'cabang-1')),
      status: asStr(m['status'], 'Aktif'),
      phone: normalizePhoneId(asStr(m['phone'], asStr(m['wa']))),
      shiftStart: asStr(m['shiftStart'], asStr(m['shift_start'])),
      shiftEnd: asStr(m['shiftEnd'], asStr(m['shift_end'])),
      hasPin: asBool(m['hasPin']) || pinHash.isNotEmpty,
      rawData: m,
    );
  }
}

/// Rekening transfer resmi NutriFresh (sinkron dengan Customer Flutter).
class PosBankAccount {
  const PosBankAccount({
    required this.bankName,
    required this.accountNumber,
    required this.formattedNumber,
    required this.accountHolder,
  });

  final String bankName;
  final String accountNumber;
  final String formattedNumber;
  final String accountHolder;

  bool get isBri => bankName.toUpperCase().contains('BRI');
  bool get isMandiri => bankName.toUpperCase().contains('MANDIRI');

  String get summaryLine => '$bankName $formattedNumber a.n. $accountHolder';

  static const List<PosBankAccount> defaults = [
    PosBankAccount(
      bankName: 'Bank BRI',
      accountNumber: '667001015597536',
      formattedNumber: '6670 0101 5597 536',
      accountHolder: 'ETIK PURWANINGSIH',
    ),
    PosBankAccount(
      bankName: 'Bank Mandiri',
      accountNumber: '1350021037211',
      formattedNumber: '1350 0210 3721 1',
      accountHolder: 'BILHUDA FAUZU YUSUF',
    ),
  ];

  static String defaultTransferInfoText() =>
      defaults.map((e) => e.summaryLine).join('\n');
}

/// Konfigurasi cabang toko (`store_settings.branches[]`).
class PosBranch {
  const PosBranch({
    required this.id,
    required this.name,
    this.address = '',
    this.waNumber = '',
    this.active = true,
    this.lat,
    this.lng,
    this.deliveryChannel = 'ojol',
    this.shippingBaseFee = 5000,
    this.shippingBaseKm = 2.0,
    this.shippingPerKmFee = 2500,
    this.maxDeliveryKm = 10.0,
    this.freeShippingMinOrder = 0,
    this.freeShippingMaxKm = 5.0,
    this.openHours = '',
    this.mapsUrl = '',
    this.rawData = const {},
  });

  final String id;
  final String name;
  final String address;
  final String waNumber;
  final bool active;
  final double? lat;
  final double? lng;
  final String deliveryChannel; // 'ojol' | 'staff'
  final int shippingBaseFee;
  final double shippingBaseKm;
  final int shippingPerKmFee;
  final double maxDeliveryKm;
  final int freeShippingMinOrder;
  final double freeShippingMaxKm;
  final String openHours;
  final String mapsUrl;
  final Map<String, dynamic> rawData;

  Map<String, dynamic> toJson() => {
        ...rawData,
        'id': id,
        'name': name,
        'address': address,
        'waNumber': waNumber,
        'active': active,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'deliveryChannel': deliveryChannel,
        'shippingBaseFee': shippingBaseFee,
        'shippingBaseKm': shippingBaseKm,
        'shippingPerKmFee': shippingPerKmFee,
        'maxDeliveryKm': maxDeliveryKm,
        'freeShippingMinOrder': freeShippingMinOrder,
        'freeShippingMaxKm': freeShippingMaxKm,
        if (openHours.isNotEmpty) 'openHours': openHours,
        if (mapsUrl.isNotEmpty) 'mapsUrl': mapsUrl,
      };

  PosBranch copyWith({
    String? name,
    String? address,
    String? waNumber,
    bool? active,
    double? lat,
    double? lng,
    String? deliveryChannel,
    int? shippingBaseFee,
    double? shippingBaseKm,
    int? shippingPerKmFee,
    double? maxDeliveryKm,
    int? freeShippingMinOrder,
    double? freeShippingMaxKm,
    String? openHours,
    String? mapsUrl,
  }) =>
      PosBranch(
        id: id,
        name: name ?? this.name,
        address: address ?? this.address,
        waNumber: waNumber ?? this.waNumber,
        active: active ?? this.active,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        deliveryChannel: deliveryChannel ?? this.deliveryChannel,
        shippingBaseFee: shippingBaseFee ?? this.shippingBaseFee,
        shippingBaseKm: shippingBaseKm ?? this.shippingBaseKm,
        shippingPerKmFee: shippingPerKmFee ?? this.shippingPerKmFee,
        maxDeliveryKm: maxDeliveryKm ?? this.maxDeliveryKm,
        freeShippingMinOrder: freeShippingMinOrder ?? this.freeShippingMinOrder,
        freeShippingMaxKm: freeShippingMaxKm ?? this.freeShippingMaxKm,
        openHours: openHours ?? this.openHours,
        mapsUrl: mapsUrl ?? this.mapsUrl,
        rawData: rawData,
      );

  factory PosBranch.fromJson(Map<String, dynamic> m) {
    final rawLat = m['lat'];
    final rawLng = m['lng'];
    final parsedLat = rawLat == null || '$rawLat'.trim().isEmpty
        ? null
        : double.tryParse('$rawLat'.replaceAll(',', '.'));
    final parsedLng = rawLng == null || '$rawLng'.trim().isEmpty
        ? null
        : double.tryParse('$rawLng'.replaceAll(',', '.'));
    return PosBranch(
      id: asStr(m['id'], 'cabang-1'),
      name: asStr(m['name'], 'Cabang 1 - Cilacap Tengah'),
      address: asStr(m['address']),
      waNumber: asStr(m['waNumber'], asStr(m['wa'])),
      active: m.containsKey('active') ? asBool(m['active'], true) : true,
      lat: parsedLat,
      lng: parsedLng,
      deliveryChannel: asStr(m['deliveryChannel'], 'ojol') == 'staff' ? 'staff' : 'ojol',
      shippingBaseFee: asInt(m['shippingBaseFee'], 5000),
      shippingBaseKm: asDouble(m['shippingBaseKm'], 2.0),
      shippingPerKmFee: asInt(m['shippingPerKmFee'], 2500),
      maxDeliveryKm: asDouble(m['maxDeliveryKm'], 10.0),
      freeShippingMinOrder: asInt(m['freeShippingMinOrder']),
      freeShippingMaxKm: asDouble(m['freeShippingMaxKm'], 5.0),
      openHours: asStr(m['openHours'], asStr(m['shopHours'])),
      mapsUrl: asStr(m['mapsUrl'], asStr(m['storeMapsUrl'])),
      rawData: Map<String, dynamic>.from(m),
    );
  }
}

/// Pengaturan toko global dari `nf_settings(id = 'store_settings')`.
class PosStoreSettings {
  const PosStoreSettings({
    this.storeName = 'NutriFresh Buah & Parsel',
    this.storeAddress = 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah',
    this.waNumber = '6281338082277',
    this.openHours = '07.00 - 21.00 WIB',
    this.storeMapsUrl = '',
    this.receiptHeaderSub = 'Buah Segar Pilihan & Parsel',
    this.receiptFooterText = 'Terima kasih sudah berbelanja di NutriFresh!',
    this.thermalWidth = '58mm',
    this.labelPrinterProtocol = 'escpos', // 'escpos' | 'tspl'
    this.labelSizePreset = '40x30', // '30x20' | '40x30' | '50x30' | '58x40'
    this.scaleBarcodeMode = 'weight', // 'weight' | 'price10' | 'price100'
    this.qrisActiveBank = 'mandiri',
    this.qrisMandiriPayload = QrisEngine.defaultMandiriPayload,
    this.qrisBriPayload = QrisEngine.defaultBriPayload,
    this.qrisStaticImg = '',
    this.transferActiveBank = 'bri',
    this.bankTransferInfo = '',
    this.defaultDeliveryChannel = 'ojol', // 'ojol' | 'staff'
    this.pointsEnabled = true,
    this.pointsRpPerPoint = 1000,
    this.pointsRedeemUnit = 50,
    this.pointsRedeemRp = 1000,
    this.pointsMaxRedeemPercent = 50,
    this.pointsExcludeObral = true,
    this.showPointRewardsCatalog = true,
    this.memberDiscountType = 'none', // 'none' | 'percent' | 'nominal'
    this.memberDiscountValue = 0,
    this.tomtomApiKey = '',
    this.googleMapsApiKey = '',
    this.freeShippingMinOrder = 0,
    this.promoActive = true,
    this.catalogTicker = '',
    this.bannerAutoplaySec = 5,
    this.bannerSize = 'normal',
    this.promoSlides = const [],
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
  final String openHours;
  final String storeMapsUrl;
  final String receiptHeaderSub;
  final String receiptFooterText;
  final String thermalWidth;
  final String labelPrinterProtocol;
  final String labelSizePreset;
  final String scaleBarcodeMode;
  final String qrisActiveBank;
  final String qrisMandiriPayload;
  final String qrisBriPayload;
  final String qrisStaticImg;
  final String transferActiveBank;
  final String bankTransferInfo;
  final String defaultDeliveryChannel;
  final bool pointsEnabled;
  final int pointsRpPerPoint;
  final int pointsRedeemUnit;
  final int pointsRedeemRp;
  final int pointsMaxRedeemPercent;
  final bool pointsExcludeObral;
  final bool showPointRewardsCatalog;
  final String memberDiscountType;
  final double memberDiscountValue;
  final String tomtomApiKey;
  final String googleMapsApiKey;
  final int freeShippingMinOrder;
  final bool promoActive;
  final String catalogTicker;
  final int bannerAutoplaySec;
  final String bannerSize;
  final List<Map<String, dynamic>> promoSlides;
  final List<String> closingChecklistItems;
  final List<PosBranch> branches;

  /// Parsing dinamis `bankTransferInfo` dengan fallback 2 rekening resmi BRI & Mandiri.
  List<PosBankAccount> get bankAccounts {
    final raw = bankTransferInfo.trim();
    if (raw.isEmpty) return PosBankAccount.defaults;
    final lines = raw
        .split(RegExp(r'[\n;|]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final parsed = <PosBankAccount>[];
    final numRe = RegExp(r'(\d[\d\s-]{7,22}\d)');
    for (final line in lines) {
      final m = numRe.firstMatch(line);
      if (m == null) continue;
      final formatted = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
      final digits = formatted.replaceAll(RegExp(r'\D'), '');
      if (digits.length < 8) continue;
      final before = line.substring(0, m.start).replaceAll(RegExp(r'[:\-•]+$'), '').trim();
      final after = line.substring(m.end).replaceAll(RegExp(r'^[\s\-•:()]+'), '').trim();
      final holder = after
          .replaceFirst(RegExp(r'^a\.?\s*n\.?\s*', caseSensitive: false), '')
          .replaceAll(RegExp(r'[()]+$'), '')
          .trim();
      parsed.add(
        PosBankAccount(
          bankName: before.isNotEmpty ? before : 'Rekening Toko',
          accountNumber: digits,
          formattedNumber: formatted,
          accountHolder: holder.isNotEmpty ? holder : 'NUTRIFRESH',
        ),
      );
    }
    return parsed.isNotEmpty ? parsed : PosBankAccount.defaults;
  }

  /// Mengambil 1 rekening tujuan sesuai kode bank (`'bri'` / `'mandiri'`), sama seperti QRIS.
  PosBankAccount bankAccountFor(String key) {
    final list = bankAccounts;
    final wantMandiri = key.trim().toLowerCase() == 'mandiri';
    for (final acc in list) {
      if (wantMandiri && acc.isMandiri) return acc;
      if (!wantMandiri && acc.isBri) return acc;
    }
    if (list.length == 1) return list.first;
    return wantMandiri ? PosBankAccount.defaults[1] : PosBankAccount.defaults[0];
  }

  /// 1 rekening transfer yang sedang aktif di Pengaturan Toko POS.
  PosBankAccount get activeBankAccount => bankAccountFor(transferActiveBank);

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
      openHours: asStr(m['openHours'], asStr(m['shopHours'], '07.00 - 21.00 WIB')),
      storeMapsUrl: asStr(m['storeMapsUrl'], asStr(m['mapsUrl'])),
      receiptHeaderSub: asStr(m['receiptHeaderSub'], 'Buah Segar Pilihan & Parsel'),
      receiptFooterText: asStr(m['receiptFooterText'], 'Terima kasih sudah berbelanja di NutriFresh!'),
      thermalWidth: asStr(m['thermalWidth'], '58mm'),
      labelPrinterProtocol: asStr(m['labelPrinterProtocol'], 'escpos') == 'tspl' ? 'tspl' : 'escpos',
      labelSizePreset: asStr(m['labelSizePreset'], '40x30'),
      scaleBarcodeMode: asStr(m['scaleBarcodeMode'], 'weight'),
      qrisActiveBank: asStr(m['qrisActiveBank'], 'mandiri').toLowerCase() == 'bri' ? 'bri' : 'mandiri',
      qrisMandiriPayload: asStr(m['qrisMandiriPayload'], QrisEngine.defaultMandiriPayload),
      qrisBriPayload: asStr(m['qrisBriPayload'], QrisEngine.defaultBriPayload),
      qrisStaticImg: resolvePosMediaUrl(asStr(m['qrisImg'], asStr(m['qrisStaticImg']))),
      transferActiveBank: asStr(m['transferActiveBank'], 'bri').toLowerCase() == 'mandiri' ? 'mandiri' : 'bri',
      bankTransferInfo: asStr(m['bankTransferInfo']),
      defaultDeliveryChannel: asStr(m['defaultDeliveryChannel'], 'ojol') == 'staff' ? 'staff' : 'ojol',
      pointsEnabled: m.containsKey('pointsEnabled') ? asBool(m['pointsEnabled'], true) : true,
      pointsRpPerPoint: asInt(m['pointsRpPerPoint'], 1000).clamp(100, 1000000),
      pointsRedeemUnit: asInt(m['pointsRedeemUnit'], 50).clamp(1, 100000),
      pointsRedeemRp: asInt(m['pointsRedeemRp'], 1000).clamp(100, 1000000),
      pointsMaxRedeemPercent: asInt(m['pointsMaxRedeemPercent'], 50).clamp(5, 100),
      pointsExcludeObral: m.containsKey('pointsExcludeObral') ? asBool(m['pointsExcludeObral'], true) : true,
      showPointRewardsCatalog: m.containsKey('showPointRewardsCatalog')
          ? asBool(m['showPointRewardsCatalog'], true)
          : true,
      memberDiscountType: asStr(m['memberDiscountType'], 'none'),
      memberDiscountValue: asDouble(m['memberDiscountValue']),
      tomtomApiKey: asStr(m['tomtomApiKey'], asStr(m['tomtom_api_key'])),
      googleMapsApiKey: asStr(m['googleMapsApiKey']),
      freeShippingMinOrder: asInt(m['freeShippingMinOrder']),
      promoActive: m.containsKey('promoActive') ? asBool(m['promoActive'], true) : true,
      catalogTicker: asStr(m['catalogTicker']),
      bannerAutoplaySec: asInt(m['bannerAutoplaySec'], 5).clamp(2, 20),
      bannerSize: asStr(m['bannerSize'], 'normal'),
      promoSlides: m['promoSlides'] is List
          ? (m['promoSlides'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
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
    this.linkedPurchaseId = '',
    this.voidReason = '',
    this.rawData = const {},
  });

  final String id;
  final DateTime date;
  final String cashier;
  final String description;
  final int amount;
  final String category;
  final String status;
  final String linkedPurchaseId;
  final String voidReason;
  final Map<String, dynamic> rawData;

  bool get isVoided => status == 'voided' || status == 'void';
  bool get isCashIn => category == 'kas_masuk';
  bool get isPrive => category == 'prive';
  bool get isKulakanCash => category == 'kulakan_cash';
  bool get isOngkirPassThrough => category == 'ongkir_maxim';
  bool get isReturnRefund => category == 'retur_penjualan';
  /// Beban operasional murni (bukan Prive, Kulakan Cash, Kas Masuk, Ongkir Maxim pass-through, maupun Refund Retur) — mencegah double-count di Laba Bersih!
  bool get isOperatingExpense =>
      !isVoided && !isCashIn && !isPrive && !isKulakanCash && !isOngkirPassThrough && !isReturnRefund;

  factory PosExpense.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosExpense(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['expense_date']),
      cashier: asStr(m['cashier'], 'Kasir'),
      description: asStr(m['description'], asStr(m['desc'])),
      amount: asInt(m['amount']),
      category: asStr(m['category'], 'operasional'),
      status: asStr(m['status'], 'active'),
      linkedPurchaseId: asStr(m['linkedPurchaseId'], asStr(m['linked_purchase_id'])),
      voidReason: asStr(m['voidReason']),
      rawData: m,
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
    this.normalPrice = 0,
    this.isCustomPrice = false,
    this.skipStockDeduction = false,
    this.juiceRecipe = const [],
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double normalPrice;
  final double cost;
  final double totalLineCost;
  final double qty;
  final int subtotal;
  final int itemDiscount;
  final String itemNote;
  final bool isCustomPrice;
  final bool skipStockDeduction;
  final List<PosRecipeIngredient> juiceRecipe;

  bool get isDurian => isDurianText(name, category);
  bool get isShippingItem =>
      id.startsWith('ONGKIR-') || category.toLowerCase() == 'layanan';

  factory PosTxLineItem.fromJson(Map<String, dynamic> m) {
    final qty = asDouble(m['qty'], 1);
    final unit = asStr(m['unit'], 'Gram');
    final cost = asDouble(m['cost']);
    final tlc = m.containsKey('totalLineCost')
        ? asDouble(m['totalLineCost'])
        : (cost * qty) / unitDivisor(unit);
    final rawRecipe = m['juiceRecipe'];
    final recipe = <PosRecipeIngredient>[];
    if (rawRecipe is List) {
      for (final r in rawRecipe) {
        if (r is Map) {
          recipe.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(r)));
        }
      }
    }
    return PosTxLineItem(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Produk'),
      category: asStr(m['category']),
      unit: unit,
      price: asDouble(m['price']),
      normalPrice: asDouble(m['normalPrice'], asDouble(m['price'])),
      cost: cost,
      totalLineCost: tlc,
      qty: qty,
      subtotal: asInt(m['subtotal']),
      itemDiscount: asInt(m['itemDiscount']),
      itemNote: asStr(m['itemNote']),
      isCustomPrice: asBool(m['isCustomPrice']),
      skipStockDeduction: asBool(m['skipStockDeduction']),
      juiceRecipe: recipe,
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
    this.voucherId = '',
    this.voidReason = '',
    this.returnLogs = const [],
    this.rawData = const {},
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
  final String voucherId;
  final String voidReason;
  final List<Map<String, dynamic>> returnLogs;
  final Map<String, dynamic> rawData;

  bool get isCancelled => status == 'cancelled' || status == 'voided';
  bool get isUnpaidPiutang =>
      !isCancelled && paymentMethod == 'Piutang' && piutangStatus.toLowerCase() != 'lunas';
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
      voucherId: asStr(m['voucherId'], asStr(m['voucher_id'])),
      voidReason: asStr(m['voidReason'], asStr(m['cancelReason'])),
      returnLogs: (m['returns'] is List
              ? m['returns']
              : (m['returnLogs'] is List ? m['returnLogs'] : null)) is List
          ? ((m['returns'] is List ? m['returns'] : m['returnLogs']) as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
      rawData: m,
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
        'totalOmset': totalNet,
        'totalCost': totalCost,
        'totalProfit': totalProfit,
        'cash': cash,
        'cashOmset': cash,
        'qris': qris,
        'qrisOmset': qris,
        'transfer': transfer,
        'transferOmset': transfer,
        'piutang': piutang,
        'piutangOmset': piutang,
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
    this.recordStatus = 'active',
    this.voidReason = '',
    this.voidedBy = '',
    this.rawData = const {},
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
  final String recordStatus;
  final String voidReason;
  final String voidedBy;
  final Map<String, dynamic> rawData;

  bool get isVoided => recordStatus == 'voided' || status.toLowerCase() == 'voided';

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

  factory PosShiftLog.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    PosDurianRecap? dur;
    if (m['durianRecap'] is Map) {
      final dm = Map<String, dynamic>.from(m['durianRecap'] as Map);
      dur = PosDurianRecap(
        txCount: asInt(dm['txCount']),
        mixedTxCount: asInt(dm['mixedTxCount']),
        totalNet: asInt(dm['totalOmset'], asInt(dm['totalNet'])),
        totalCost: asInt(dm['totalCost']),
        totalProfit: asInt(dm['totalProfit']),
        cash: asInt(dm['cashOmset'], asInt(dm['cash'])),
        qris: asInt(dm['qrisOmset'], asInt(dm['qris'])),
        transfer: asInt(dm['transferOmset'], asInt(dm['transfer'])),
        piutang: asInt(dm['piutangOmset'], asInt(dm['piutang'])),
      );
    }
    final rawChk = m['closingChecklist'];
    final chk = <String>[];
    if (rawChk is List) {
      for (final c in rawChk) {
        final s = asStr(c);
        if (s.isNotEmpty) chk.add(s);
      }
    }
    return PosShiftLog(
      id: asStr(m['id']),
      openedAt: asDateTime(m['openedAt'] ?? m['opened_at']),
      closedAt: asDateTime(m['closedAt'] ?? m['closed_at']),
      cashier: asStr(m['cashierName'], asStr(m['cashier'], 'Kasir')),
      initialCash: asInt(m['initialCash']),
      cashSales: asInt(m['cashSales']),
      cashInManual: asInt(m['cashInManual']),
      cashExpenses: asInt(m['cashExpenses']),
      expectedCash: asInt(m['expectedCash'], asInt(m['expected_cash'])),
      actualCash: asInt(m['actualCash'], asInt(m['actual_cash'])),
      discrepancy: asInt(m['discrepancy']),
      status: asStr(m['status'], 'Klop'),
      qrisSales: asInt(m['qrisSales']),
      transferSales: asInt(m['transferSales']),
      depositToOffice: asInt(m['depositToOffice']),
      note: asStr(m['note']),
      durianRecap: dur,
      checklist: chk,
      recordStatus: asStr(m['recordStatus'], 'active'),
      voidReason: asStr(m['voidReason']),
      voidedBy: asStr(m['voidedBy']),
      rawData: m,
    );
  }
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
    this.linkedOnlineId,
    this.linkedPoIds = const [],
    this.lastError = '',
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
  final String? linkedOnlineId;
  final List<String> linkedPoIds;
  final String lastError;
  final int retryCount;

  PosOfflineQueueEntry incrementRetry([String? errorMsg]) => PosOfflineQueueEntry(
        txId: txId,
        branchId: branchId,
        createdAt: createdAt,
        txPayload: txPayload,
        deductions: deductions,
        memberPayload: memberPayload,
        resellerId: resellerId,
        piutangBridge: piutangBridge,
        linkedOnlineId: linkedOnlineId,
        linkedPoIds: linkedPoIds,
        lastError: (errorMsg != null && errorMsg.trim().isNotEmpty)
            ? errorMsg.trim()
            : lastError,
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
        if (linkedOnlineId != null && linkedOnlineId!.isNotEmpty)
          'linkedOnlineId': linkedOnlineId,
        if (linkedPoIds.isNotEmpty) 'linkedPoIds': linkedPoIds,
        if (lastError.isNotEmpty) 'lastError': lastError,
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
        linkedOnlineId: asStr(m['linkedOnlineId']).isEmpty ? null : asStr(m['linkedOnlineId']),
        linkedPoIds: m['linkedPoIds'] is List
            ? (m['linkedPoIds'] as List).map((e) => '$e').where((e) => e.isNotEmpty).toList()
            : const [],
        lastError: asStr(m['lastError']),
        retryCount: asInt(m['retryCount']),
      );
}

// ============================================================================
// GELOMBANG 3: PESANAN ONLINE, PO PARSEL & LIVE CHAT PELANGGAN
// ============================================================================

/// Pesan chat pesanan antara Kasir/Toko, Kurir & Pelanggan (`order_chat`).
class PosOrderChatMessage {
  const PosOrderChatMessage({
    required this.id,
    required this.sender,
    required this.role, // 'store' | 'customer' | 'courier' | 'system'
    required this.text,
    required this.at,
    this.imageUrl = '',
  });

  final String id;
  final String sender;
  final String role;
  final String text;
  final String at;
  final String imageUrl;

  bool get isFromStore =>
      role == 'store' || role == 'staff' || role == 'pos' || role == 'admin';

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'role': role,
        'text': text,
        'at': at,
        if (imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      };

  factory PosOrderChatMessage.fromJson(Map<String, dynamic> m) =>
      PosOrderChatMessage(
        id: asStr(m['id'], '${asStr(m['at'])}_${asStr(m['sender'])}'),
        sender: asStr(m['sender'], asStr(m['senderName'], 'Pelanggan')),
        role: asStr(m['role'], asStr(m['senderRole'], 'customer')).toLowerCase(),
        text: asStr(m['text'], asStr(m['message'])),
        at: asStr(m['at'], asStr(m['createdAt'])),
        imageUrl: asStr(m['imageUrl'], asStr(m['image_url'])),
      );
}

/// Baris item di Pesanan Online (`nf_online_orders.items` / `weighedItems`).
class PosOnlineOrderItem {
  const PosOnlineOrderItem({
    required this.id,
    required this.name,
    required this.unit,
    required this.qty,
    required this.requestedQty,
    required this.price,
    required this.subtotal,
    this.weightPref = '',
    this.itemNote = '',
  });

  final String id;
  final String name;
  final String unit;
  final double qty;
  final double requestedQty;
  final double price;
  final int subtotal;
  final String weightPref;
  final String itemNote;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'unit': unit,
        'qty': qty,
        'requestedQty': requestedQty,
        'price': price,
        'subtotal': subtotal,
        if (weightPref.isNotEmpty) 'weightPref': weightPref,
        if (itemNote.isNotEmpty) 'itemNote': itemNote,
      };

  factory PosOnlineOrderItem.fromJson(Map<String, dynamic> m) {
    final q = asDouble(m['qty'], 1);
    final req = asDouble(m['requestedQty'], q);
    final pr = asDouble(m['price']);
    final unit = asStr(m['unit'], 'Gram');
    final explicitSub = asInt(m['subtotal']);
    return PosOnlineOrderItem(
      id: asStr(m['id'], asStr(m['productId'])),
      name: asStr(m['name'], asStr(m['title'], 'Produk')),
      unit: unit,
      qty: q > 0 ? q : 1,
      requestedQty: req > 0 ? req : (q > 0 ? q : 1),
      price: pr,
      subtotal: explicitSub > 0
          ? explicitSub
          : calculateLineAmount(price: pr, unit: unit, qty: q > 0 ? q : 1),
      weightPref: asStr(m['weightPref']),
      itemNote: asStr(m['itemNote'], asStr(m['note'])),
    );
  }
}

/// Pesanan Online Pelanggan & cermin PO Parsel (`nf_online_orders`).
class PosOnlineOrder {
  const PosOnlineOrder({
    required this.id,
    required this.branchId,
    required this.orderCode,
    required this.receiptToken,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryMode,
    required this.address,
    required this.paymentMethod,
    required this.orderStatus,
    required this.estimatedTotal,
    required this.finalTotal,
    required this.shippingFee,
    required this.createdAt,
    this.paymentStatus = '',
    this.voucherCode = '',
    this.voucherTitle = '',
    this.voucherDiscount = 0,
    this.memberId = '',
    this.linkedTxId = '',
    this.weighPhotoUrl = '',
    this.parcelPhotoUrl = '',
    this.paymentProofUrl = '',
    this.deliveryProofUrl = '',
    this.courierName = '',
    this.deliveryChannel = '',
    this.ojolProvider = '',
    this.trackingUrl = '',
    this.cashierNote = '',
    this.customerNote = '',
    this.lat,
    this.lng,
    this.isParcelOrder = false,
    this.deliveredAt = '',
    this.items = const [],
    this.weighedItems = const [],
    this.orderChat = const [],
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String orderCode;
  final String receiptToken;
  final String customerName;
  final String customerPhone;
  final String deliveryMode;
  final String address;
  final String paymentMethod;
  final String paymentStatus;
  final String orderStatus;
  final int estimatedTotal;
  final int finalTotal;
  final int shippingFee;
  final String voucherCode;
  final String voucherTitle;
  final int voucherDiscount;
  final String memberId;
  final String linkedTxId;
  final String weighPhotoUrl;
  final String parcelPhotoUrl;
  final String paymentProofUrl;
  final String deliveryProofUrl;
  final String courierName;
  final String deliveryChannel;
  final String ojolProvider;
  final String trackingUrl;
  final String cashierNote;
  final String customerNote;
  final double? lat;
  final double? lng;
  final bool isParcelOrder;
  final DateTime createdAt;
  final String deliveredAt;
  final List<PosOnlineOrderItem> items;
  final List<PosOnlineOrderItem> weighedItems;
  final List<PosOrderChatMessage> orderChat;
  final Map<String, dynamic> rawData;

  List<PosOnlineOrderItem> get effectiveItems =>
      weighedItems.isNotEmpty ? weighedItems : items;

  int get effectiveSubtotal => finalTotal > 0 ? finalTotal : estimatedTotal;
  int get grandTotal => (effectiveSubtotal + shippingFee).clamp(0, 999999999);

  String get _stLow => orderStatus.trim().toLowerCase();
  bool get isCancelled => _stLow.contains('batal') || _stLow.contains('void');
  bool get isCompleted => _stLow == 'selesai';
  bool get isClosed => isCancelled || isCompleted;
  bool get isPickup => deliveryMode.toLowerCase().contains('ambil');
  bool get isCodUnpaid {
    final pm = paymentMethod.toLowerCase();
    return (pm.contains('cod') || pm.contains('tunai') || pm.contains('cash')) &&
        paymentStatus.toLowerCase() != 'lunas';
  }

  bool get needsWeighing =>
      !isClosed && !isParcelOrder && (_stLow.contains('timbang') || _stLow == 'baru');
  bool get waitingPayment =>
      !isClosed &&
      (_stLow.contains('menunggu pembayaran') ||
          _stLow.contains('verifikasi') ||
          _stLow.contains('bukti'));
  bool get hasUnverifiedProof =>
      !isClosed &&
      paymentProofUrl.isNotEmpty &&
      (waitingPayment || _stLow.contains('verifikasi'));
  bool get readyToDispatch =>
      !isClosed &&
      (_stLow == 'terbayar' ||
          _stLow == 'diproses' ||
          _stLow == 'po selesai dirakit' ||
          _stLow == 'selesai dirakit' ||
          (_stLow == 'menunggu pembayaran' && isCodUnpaid));
  bool get isWaitingCourierOrInTransit =>
      !isClosed &&
      (_stLow.contains('siap diambil kurir') ||
          _stLow.contains('diantar kurir') ||
          _stLow.contains('siap kirim'));
  bool get isOjolInTransit => !isClosed && _stLow.contains('diantar ojol');
  bool get isWaitingCodDeposit =>
      !isClosed && _stLow.contains('tunggu setor cod');
  bool get isReadyPickup => !isClosed && _stLow == 'siap diambil';
  bool get canSettleNow =>
      !isClosed &&
      (isReadyPickup ||
          isWaitingCodDeposit ||
          _stLow.contains('terkirim • lunas') ||
          _stLow == 'terkirim');

  String get mapsUrl {
    if (lat != null && lng != null && (lat!.abs() > 0.01 || lng!.abs() > 0.01)) {
      return 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
    }
    if (address.trim().isNotEmpty) {
      return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address.trim())}';
    }
    return '';
  }

  factory PosOnlineOrder.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    List<PosOnlineOrderItem> parseItems(dynamic v) {
      if (v is! List) return const [];
      return v
          .whereType<Map>()
          .map((e) => PosOnlineOrderItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    List<PosOrderChatMessage> parseChat(dynamic v) {
      if (v is! List) return const [];
      return v
          .whereType<Map>()
          .map((e) => PosOrderChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => a.at.compareTo(b.at));
    }

    final id = asStr(m['id']);
    final code = asStr(m['order_code'], asStr(m['orderCode'], id));
    final latVal = m['lat'] ?? m['customerLat'];
    final lngVal = m['lng'] ?? m['customerLng'];
    final parsedLat = latVal != null ? asDouble(latVal, 0) : null;
    final parsedLng = lngVal != null ? asDouble(lngVal, 0) : null;

    return PosOnlineOrder(
      id: id,
      branchId: asStr(m['branch_id'], asStr(m['branchId'], 'cabang-1')),
      orderCode: code,
      receiptToken: asStr(m['receipt_token'], asStr(m['receiptToken'])),
      customerName: asStr(m['customer_name'], asStr(m['customerName'], 'Pelanggan')),
      customerPhone: normalizePhoneId(asStr(m['customer_phone'], asStr(m['customerPhone']))),
      deliveryMode: asStr(m['delivery_mode'], asStr(m['deliveryMode'], 'Kirim ke Rumah')),
      address: asStr(m['address']),
      paymentMethod: asStr(m['payment_method'], asStr(m['paymentMethod'], 'QRIS')),
      paymentStatus: asStr(m['paymentStatus'], asStr(m['payment_status'])),
      orderStatus: asStr(m['order_status'], asStr(m['orderStatus'], 'Menunggu Timbang')),
      estimatedTotal: asInt(m['estimated_total'], asInt(m['estimatedTotal'])),
      finalTotal: asInt(m['final_total'], asInt(m['finalTotal'])),
      shippingFee: asInt(m['shipping_fee'], asInt(m['shippingFee'])),
      voucherCode: asStr(m['voucher_code'], asStr(m['voucherCode'])),
      voucherTitle: asStr(m['voucher_title'], asStr(m['voucherTitle'])),
      voucherDiscount: asInt(m['voucherDiscount'], asInt(m['discountRp'])),
      memberId: asStr(m['member_id'], asStr(m['memberId'])),
      linkedTxId: asStr(m['linked_tx_id'], asStr(m['linkedTxId'])),
      weighPhotoUrl: asStr(m['weigh_photo_url'], asStr(m['weighPhotoUrl'])),
      parcelPhotoUrl: asStr(m['parcelPhotoUrl']),
      paymentProofUrl: asStr(m['payment_proof_url'], asStr(m['paymentProofUrl'])),
      deliveryProofUrl: asStr(m['delivery_proof_url'], asStr(m['deliveryProofUrl'])),
      courierName: asStr(m['courier_name'], asStr(m['courierName'])),
      deliveryChannel: asStr(m['deliveryChannel']),
      ojolProvider: asStr(m['ojolProvider']),
      trackingUrl: asStr(m['trackingUrl']),
      cashierNote: asStr(m['cashier_note'], asStr(m['cashierNote'])),
      customerNote: asStr(m['note'], asStr(m['customerNote'])),
      lat: (parsedLat != null && parsedLat.abs() > 0.01) ? parsedLat : null,
      lng: (parsedLng != null && parsedLng.abs() > 0.01) ? parsedLng : null,
      isParcelOrder: asBool(m['isParcelOrder']) || id.startsWith('PO-') || code.startsWith('PO-'),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
      deliveredAt: asStr(m['deliveredAt']),
      items: parseItems(m['items']),
      weighedItems: parseItems(m['weighedItems']),
      orderChat: parseChat(m['order_chat'] ?? m['orderChat']),
      rawData: m,
    );
  }
}

/// Tujuan kirim untuk satu baris item PO Parsel.
class PosParcelDestination {
  const PosParcelDestination({
    required this.recipientName,
    required this.recipientPhone,
    required this.address,
    required this.qty,
    this.delivered = false,
    this.cardMessage = '',
    this.note = '',
  });

  final String recipientName;
  final String recipientPhone;
  final String address;
  final int qty;
  final bool delivered;
  final String cardMessage;
  final String note;

  PosParcelDestination copyWith({
    String? recipientName,
    String? recipientPhone,
    String? address,
    int? qty,
    bool? delivered,
    String? cardMessage,
    String? note,
  }) =>
      PosParcelDestination(
        recipientName: recipientName ?? this.recipientName,
        recipientPhone: recipientPhone ?? this.recipientPhone,
        address: address ?? this.address,
        qty: qty ?? this.qty,
        delivered: delivered ?? this.delivered,
        cardMessage: cardMessage ?? this.cardMessage,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'recipientName': recipientName,
        'recipientPhone': recipientPhone,
        'address': address,
        'qty': qty,
        'delivered': delivered,
        if (cardMessage.isNotEmpty) 'cardMessage': cardMessage,
        if (note.isNotEmpty) 'note': note,
      };

  factory PosParcelDestination.fromJson(Map<String, dynamic> m) =>
      PosParcelDestination(
        recipientName: asStr(m['recipientName'], asStr(m['name'])),
        recipientPhone: asStr(m['recipientPhone'], asStr(m['phone'])),
        address: asStr(m['address']),
        qty: asInt(m['qty'], 1).clamp(1, 9999),
        delivered: asBool(m['delivered']),
        cardMessage: asStr(m['cardMessage'], asStr(m['greetingCard'])),
        note: asStr(m['note']),
      );
}

/// Item di dalam PO Parsel (`nf_parcel_orders.items`).
class PosParcelOrderItem {
  const PosParcelOrderItem({
    required this.title,
    required this.qty,
    required this.unitPrice,
    required this.subtotal,
    this.deliveryMode = 'Diantar',
    this.cardMessage = '',
    this.notes = '',
    this.destinations = const [],
  });

  final String title;
  final int qty;
  final int unitPrice;
  final int subtotal;
  final String deliveryMode; // 'Diantar' | 'Diambil'
  final String cardMessage;
  final String notes;
  final List<PosParcelDestination> destinations;

  Map<String, dynamic> toJson() => {
        'title': title,
        'name': title,
        'qty': qty,
        'unitPrice': unitPrice,
        'price': unitPrice,
        'subtotal': subtotal,
        'deliveryMode': deliveryMode,
        if (cardMessage.isNotEmpty) 'cardMessage': cardMessage,
        if (notes.isNotEmpty) 'notes': notes,
        if (destinations.isNotEmpty)
          'destinations': destinations.map((e) => e.toJson()).toList(),
      };

  factory PosParcelOrderItem.fromJson(Map<String, dynamic> m) {
    final q = asInt(m['qty'], 1).clamp(1, 9999);
    final up = asInt(m['unitPrice'], asInt(m['price']));
    final sub = asInt(m['subtotal'], q * up);
    final rawDests = m['destinations'];
    final dests = <PosParcelDestination>[];
    if (rawDests is List) {
      for (final d in rawDests) {
        if (d is Map) {
          dests.add(PosParcelDestination.fromJson(Map<String, dynamic>.from(d)));
        }
      }
    }
    return PosParcelOrderItem(
      title: asStr(m['title'], asStr(m['name'], 'Parsel Buah')),
      qty: q,
      unitPrice: up,
      subtotal: sub,
      deliveryMode: asStr(m['deliveryMode'], 'Diantar'),
      cardMessage: asStr(m['cardMessage'], asStr(m['greetingCard'])),
      notes: asStr(m['notes'], asStr(m['note'])),
      destinations: dests,
    );
  }
}

/// Pre-Order Parsel Buah (`nf_parcel_orders`).
class PosParcelOrder {
  const PosParcelOrder({
    required this.id,
    required this.branchId,
    required this.orderCode,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryDate,
    required this.deliveryTime,
    required this.totalAmount,
    required this.dpAmount,
    required this.paymentStatus,
    required this.orderStatus,
    required this.createdAt,
    this.receiptToken = '',
    this.institution = '',
    this.memberId = '',
    this.source = 'pos',
    this.assembledVerified = false,
    this.assembledBy = '',
    this.assembledAt = '',
    this.parcelPhotoUrl = '',
    this.courierName = '',
    this.deliveryChannel = '',
    this.ojolProvider = '',
    this.trackingUrl = '',
    this.linkedTxId = '',
    this.items = const [],
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String orderCode;
  final String receiptToken;
  final String customerName;
  final String customerPhone;
  final String institution;
  final String memberId;
  final String source;
  final String deliveryDate; // YYYY-MM-DD
  final String deliveryTime; // HH:mm
  final int totalAmount;
  final int dpAmount;
  final String paymentStatus; // 'Belum Bayar' | 'DP' | 'Lunas'
  final String orderStatus;
  final bool assembledVerified;
  final String assembledBy;
  final String assembledAt;
  final String parcelPhotoUrl;
  final String courierName;
  final String deliveryChannel;
  final String ojolProvider;
  final String trackingUrl;
  final String linkedTxId;
  final DateTime createdAt;
  final List<PosParcelOrderItem> items;
  final Map<String, dynamic> rawData;

  int get paidSoFar => paymentStatus == 'Lunas' ? totalAmount : dpAmount;
  int get remainingDue => (totalAmount - paidSoFar).clamp(0, totalAmount);
  bool get hasDelivery =>
      items.isEmpty || items.any((it) => !it.deliveryMode.toLowerCase().contains('ambil'));

  String get _stLow => orderStatus.trim().toLowerCase();
  bool get isCancelled => _stLow.contains('batal') || _stLow.contains('void');
  bool get isCompleted => _stLow == 'selesai';
  bool get isClosed => isCancelled || isCompleted;
  bool get isAssembledReady =>
      assembledVerified ||
      assembledAt.isNotEmpty ||
      _stLow.contains('selesai dirakit') ||
      _stLow.contains('siap diambil') ||
      _stLow.contains('diantar') ||
      _stLow.contains('terkirim') ||
      isCompleted;

  String get firstAddress {
    for (final it in items) {
      for (final d in it.destinations) {
        if (d.address.trim().isNotEmpty && d.address.trim() != '-') {
          return d.address.trim();
        }
      }
    }
    return asStr(rawData['address']);
  }

  factory PosParcelOrder.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawItems = m['items'];
    final items = <PosParcelOrderItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) {
          items.add(PosParcelOrderItem.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    final id = asStr(m['id']);
    return PosParcelOrder(
      id: id,
      branchId: asStr(m['branch_id'], asStr(m['branchId'], 'cabang-1')),
      orderCode: asStr(m['order_code'], asStr(m['orderCode'], id)),
      receiptToken: asStr(m['receipt_token'], asStr(m['receiptToken'])),
      customerName: asStr(m['customer_name'], asStr(m['customerName'], 'Pelanggan')),
      customerPhone: normalizePhoneId(asStr(m['customer_phone'], asStr(m['customerPhone']))),
      institution: asStr(m['institution']),
      memberId: asStr(m['member_id'], asStr(m['memberId'])),
      source: asStr(m['source'], 'pos'),
      deliveryDate: asStr(m['delivery_date'], asStr(m['deliveryDate'])),
      deliveryTime: asStr(m['delivery_time'], asStr(m['deliveryTime'], '09:00')),
      totalAmount: asInt(m['total_amount'], asInt(m['totalAmount'])),
      dpAmount: asInt(m['dp_amount'], asInt(m['dpAmount'])),
      paymentStatus: asStr(m['payment_status'], asStr(m['paymentStatus'], 'Belum Bayar')),
      orderStatus: asStr(m['order_status'], asStr(m['orderStatus'], 'Menunggu Konfirmasi')),
      assembledVerified: asBool(m['assembledVerified']),
      assembledBy: asStr(m['assembledBy']),
      assembledAt: asStr(m['assembledAt']),
      parcelPhotoUrl: asStr(m['parcelPhotoUrl'], asStr(m['weighPhotoUrl'])),
      courierName: asStr(m['courierName'], asStr(m['courier_name'])),
      deliveryChannel: asStr(m['deliveryChannel']),
      ojolProvider: asStr(m['ojolProvider']),
      trackingUrl: asStr(m['trackingUrl']),
      linkedTxId: asStr(m['linked_tx_id'], asStr(m['linkedTxId'])),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
      items: items,
      rawData: m,
    );
  }
}
