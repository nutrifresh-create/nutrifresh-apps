/// Model akun Member NutriFresh yang dipetakan dari RPC Supabase.
class MemberAccount {
  const MemberAccount({
    required this.id,
    required this.phone,
    required this.name,
    this.email = '',
    this.address = '',
    this.addressNote = '',
    this.points = 0,
  });

  final String id;
  final String phone;
  final String name;
  final String email;
  final String address;
  final String addressNote;
  final int points;

  factory MemberAccount.fromMap(Map<String, dynamic> map) {
    final rawPts = map['points'];
    final pts = rawPts is num ? rawPts.round() : int.tryParse('$rawPts') ?? 0;
    return MemberAccount(
      id: (map['id'] ?? map['phone'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      name: (map['name'] ?? 'Member NutriFresh').toString(),
      email: (map['email'] ?? '').toString(),
      address: (map['address'] ?? '').toString(),
      addressNote: (map['addressNote'] ?? map['address_note'] ?? '').toString(),
      points: pts,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'phone': phone,
        'name': name,
        'email': email,
        'address': address,
        'addressNote': addressNote,
        'points': points,
      };
}

/// Model produk publik dari `nf_inventory` (tanpa kolom internal `cost`).
class CatalogProduct {
  const CatalogProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.stock,
    required this.imgUrl,
    this.origPrice = 0,
    this.bundleQty = 0,
    this.bundlePrice = 0,
    this.isDynamicPrice = false,
    this.description = '',
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double stock;
  final String imgUrl;
  final double origPrice;
  final int bundleQty;
  final double bundlePrice;
  final bool isDynamicPrice;
  final String description;

  factory CatalogProduct.fromMap(Map<String, dynamic> map) {
    double toD(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;
    int toI(dynamic v) => v is num ? v.round() : int.tryParse('$v') ?? 0;

    final nested = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : const <String, dynamic>{};

    return CatalogProduct(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? nested['name'] ?? 'Buah Segar').toString(),
      category: (map['category'] ?? nested['category'] ?? 'Buah').toString(),
      unit: (map['unit'] ?? nested['unit'] ?? 'Gram').toString(),
      price: toD(map['price'] ?? nested['price']),
      stock: toD(map['stock'] ?? nested['stock']),
      imgUrl: (map['img_url'] ?? nested['img'] ?? '').toString(),
      origPrice: toD(nested['origPrice'] ?? nested['originalPrice']),
      bundleQty: toI(nested['bundleQty']),
      bundlePrice: toD(nested['bundlePrice']),
      isDynamicPrice: nested['isDynamicPrice'] == true,
      description: (nested['desc'] ?? nested['description'] ?? '').toString().trim(),
    );
  }

  String get cleanName => name.replaceAll('[OBRAL]', '').trim();

  bool get isPromo =>
      name.toUpperCase().contains('[OBRAL]') ||
      (origPrice > price && price > 0);

  int get discountPercent => (origPrice > price && origPrice > 0)
      ? (((origPrice - price) / origPrice) * 100).round().clamp(1, 95)
      : 0;

  bool get isJuice => category.toLowerCase().contains('jus');
  bool get isParcel =>
      category.toLowerCase().contains('parsel') ||
      category.toLowerCase().contains('parcel');

  /// Klasifikasi mood warna kategori (Alan-inspired).
  String get moodKey {
    if (isPromo) return 'promo';
    if (isJuice) return 'jus';
    if (isParcel) return 'parsel';
    final low = category.toLowerCase();
    if (low.contains('impor')) return 'impor';
    if (low.contains('lokal')) return 'lokal';
    return 'lokal';
  }

  String get displayPriceUnit =>
      unit.toLowerCase() == 'gram' ? 'Kg' : unit;

  String get displayCategory => category
      .replaceAll(RegExp(r'[^\w\s&/,()-]'), '')
      .trim()
      .isEmpty
      ? 'Buah Segar'
      : category.replaceAll(RegExp(r'[^\w\s&/,()-]'), '').trim();

  String get displayStock {
    if (isJuice) return 'Made to Order';
    if (isParcel) return 'Pre-Order';
    if (stock <= 0) return 'Tersedia di toko';
    if (unit.toLowerCase() == 'gram') {
      if (stock >= 1000) {
        final kg = stock / 1000.0;
        return '${kg.toStringAsFixed(kg == kg.roundToDouble() ? 0 : 1).replaceAll('.', ',')} Kg';
      }
      return '${stock.round()} gr';
    }
    return '${stock.round()} $unit';
  }

  double get defaultOrderQty => unit.toLowerCase() == 'gram' ? 500 : 1;
}
