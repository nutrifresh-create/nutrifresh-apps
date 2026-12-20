/// Alamat tersimpan milik pelanggan/member (sinkron dengan `nf_member_save_addresses`).
class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.label,
    required this.address,
    this.note = '',
    this.lat,
    this.lng,
    this.isDefault = false,
  });

  final String id;
  final String label;
  final String address;
  final String note;
  final double? lat;
  final double? lng;
  final bool isDefault;

  bool get hasPin => lat != null && lng != null;

  String get fullFormatted =>
      note.trim().isNotEmpty ? '$address (Patokan: ${note.trim()})' : address;

  SavedAddress copyWith({
    String? id,
    String? label,
    String? address,
    String? note,
    double? lat,
    double? lng,
    bool? isDefault,
  }) {
    return SavedAddress(
      id: id ?? this.id,
      label: label ?? this.label,
      address: address ?? this.address,
      note: note ?? this.note,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  factory SavedAddress.fromMap(Map<String, dynamic> map) {
    double? toOptD(dynamic v) {
      if (v is num) return v.toDouble();
      if (v == null) return null;
      return double.tryParse('$v');
    }

    return SavedAddress(
      id: (map['id'] ?? 'ADDR-${DateTime.now().millisecondsSinceEpoch}')
          .toString(),
      label: (map['label'] ?? 'Rumah').toString().trim().isEmpty
          ? 'Rumah'
          : (map['label'] ?? 'Rumah').toString().trim(),
      address: (map['address'] ?? '').toString().trim(),
      note: (map['note'] ?? map['addressNote'] ?? '').toString().trim(),
      lat: toOptD(map['lat'] ?? map['latitude'] ?? map['pinLat'] ?? map['pin_lat']),
      lng: toOptD(map['lng'] ?? map['longitude'] ?? map['pinLng'] ?? map['pin_lng']),
      isDefault: map['isDefault'] == true || map['is_default'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'label': label,
        'address': address,
        'note': note,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'isDefault': isDefault,
      };
}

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
    this.tier = 'Fresh',
    this.visits = 0,
    this.totalSpend = 0,
    this.savedAddresses = const [],
  });

  final String id;
  final String phone;
  final String name;
  final String email;
  final String address;
  final String addressNote;
  final int points;
  final String tier;
  final int visits;
  final int totalSpend;
  final List<SavedAddress> savedAddresses;

  factory MemberAccount.fromMap(Map<String, dynamic> map) {
    int toI(dynamic v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
    final pts = toI(map['points']);
    final visits = toI(map['visits'] ?? map['visit_count']);
    final spend = toI(map['totalSpend'] ?? map['total_spend']);
    final tierRaw = (map['tier'] ?? 'Fresh').toString().trim();
    final tier = tierRaw.isEmpty ? 'Fresh' : tierRaw;
    final rawAddrs = map['savedAddresses'] ?? map['saved_addresses'];
    final parsedAddrs = <SavedAddress>[];
    if (rawAddrs is List) {
      for (final item in rawAddrs) {
        if (item is Map) {
          final a = SavedAddress.fromMap(Map<String, dynamic>.from(item));
          if (a.address.isNotEmpty) parsedAddrs.add(a);
        }
      }
    }
    final singleAddr = (map['address'] ?? '').toString().trim();
    final singleNote =
        (map['addressNote'] ?? map['address_note'] ?? '').toString().trim();
    if (parsedAddrs.isEmpty && singleAddr.isNotEmpty) {
      parsedAddrs.add(
        SavedAddress(
          id: 'ADDR-MEM-DEFAULT',
          label: 'Rumah',
          address: singleAddr,
          note: singleNote,
          isDefault: true,
        ),
      );
    }
    return MemberAccount(
      id: (map['id'] ?? map['phone'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      name: (map['name'] ?? 'Member NutriFresh').toString(),
      email: (map['email'] ?? '').toString(),
      address: singleAddr,
      addressNote: singleNote,
      points: pts,
      tier: tier,
      visits: visits,
      totalSpend: spend,
      savedAddresses: parsedAddrs,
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
        'tier': tier,
        'visits': visits,
        'totalSpend': totalSpend,
        'savedAddresses': savedAddresses.map((a) => a.toMap()).toList(),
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
  bool get isDurian =>
      cleanName.toLowerCase().contains('durian') ||
      category.toLowerCase().contains('durian');
  bool get isCutFruit =>
      category.toLowerCase().contains('potong') ||
      category.toLowerCase().contains('pack');
  bool get isMadeToOrderJuice => isJuice && stock <= 0;
  bool get isPreOrderParcel => isParcel && stock <= 0;
  bool get needsCatalogWatermark => imgUrl.contains('assets/catalog/');

  CatalogProduct withBranchOverride({double? priceOverride, double? stockOverride}) {
    return CatalogProduct(
      id: id,
      name: name,
      category: category,
      unit: unit,
      price: (priceOverride != null && priceOverride > 0) ? priceOverride : price,
      stock: stockOverride ?? stock,
      imgUrl: imgUrl,
      origPrice: origPrice,
      bundleQty: bundleQty,
      bundlePrice: bundlePrice,
      isDynamicPrice: isDynamicPrice,
      description: description,
    );
  }

  /// Mengecualikan data barang/bahan/kemasan internal agar TIDAK pernah masuk katalog pelanggan
  /// (selaras dengan `web/index.html` line 9584: `p.category !== '📦 Bahan & Perlengkapan'`).
  bool get isSupplyOrPackaging {
    final cat = category.toLowerCase();
    final nm = name.toLowerCase();
    if (cat.contains('bahan') ||
        cat.contains('perlengkapan') ||
        cat.contains('kemasan') ||
        cat.contains('packaging') ||
        cat.contains('plastik') ||
        cat.contains('stiker') ||
        cat.contains('kardus') ||
        cat.contains('peralatan') ||
        cat.contains('operasional') ||
        cat.contains('inventaris')) {
      return true;
    }
    if (cat.trim().isEmpty &&
        (nm.contains('plastik') ||
            nm.contains('lakban') ||
            nm.contains('stiker') ||
            nm.contains('nota ') ||
            nm.contains('kardus') ||
            nm.contains('cup ') ||
            nm.contains('sedotan'))) {
      return true;
    }
    return false;
  }

  /// Selaras dengan filter web: bukan bahan/barang, dan stok > 0 (kecuali Jus / Parsel PO).
  bool get isVisibleInCatalog =>
      !isSupplyOrPackaging && (stock > 0 || isParcel || isJuice);

  /// Klasifikasi mood warna kategori (Alan-inspired).
  String get moodKey {
    if (isPromo) return 'promo';
    if (isDurian) return 'durian';
    if (isJuice) return 'jus';
    if (isCutFruit) return 'potong';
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
