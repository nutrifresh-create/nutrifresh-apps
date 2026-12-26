/// Normalisasi nomor HP Indonesia -> `628...` untuk QR, server, & WA.
String normalizeIdPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return '';
  if (d.startsWith('0')) return '62${d.substring(1)}';
  if (d.startsWith('8')) return '62$d';
  return d;
}

/// Format nomor HP tampilan ramah lokal (`628...` -> `08...`).
String formatLocalPhoneDisplay(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('62')) return '0${d.substring(2)}';
  return d.isNotEmpty ? d : raw;
}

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
    this.emailVerified = false,
    this.address = '',
    this.addressNote = '',
    this.birthDate = '',
    this.salutation = '',
    this.waVerified = false,
    this.points = 0,
    this.tier = 'Fresh',
    this.visits = 0,
    this.totalSpend = 0,
    this.hasPin = true,
    this.memberCode = '',
    this.savedAddresses = const [],
  });

  final String id;
  final String phone;
  final String name;
  final String email;
  final bool emailVerified;
  final String address;
  final String addressNote;
  final String birthDate;
  final String salutation;
  final bool waVerified;
  final int points;
  final String tier;
  final int visits;
  final int totalSpend;
  final bool hasPin;
  final String memberCode;
  final List<SavedAddress> savedAddresses;

  String get displayPhone => formatLocalPhoneDisplay(phone);

  /// QR Member konsisten dengan POS (`memberCode` kustom atau `MEM-628...`).
  String get qrCodeData {
    if (memberCode.trim().isNotEmpty) return memberCode.trim();
    final norm = normalizeIdPhone(phone);
    if (norm.isNotEmpty) return 'MEM-$norm';
    return id.isNotEmpty ? 'MEM-$id' : '';
  }

  factory MemberAccount.fromMap(Map<String, dynamic> map) {
    int toI(dynamic v) =>
        v is num ? v.round() : (double.tryParse('$v')?.round() ?? 0);
    final pts = toI(map['points']);
    final visits = toI(map['visits'] ?? map['visit_count']);
    final spend = toI(map['totalSpend'] ?? map['total_spend']);
    final tierRaw = (map['tier'] ?? 'Fresh').toString().trim();
    final tier = tierRaw.isEmpty ? 'Fresh' : tierRaw;
    final rawHasPin = map['hasPin'] ?? map['has_pin'];
    final hasPin = rawHasPin is bool ? rawHasPin : true;
    final memCode =
        (map['memberCode'] ?? map['member_code'] ?? '').toString().trim();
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
    final birthDate =
        (map['birthDate'] ?? map['birth_date'] ?? '').toString().trim();
    final salutation = (map['salutation'] ?? '').toString().trim();
    final waVerified =
        map['waVerified'] == true || map['wa_verified'] == true;
    final emailVerified =
        map['emailVerified'] == true || map['email_verified'] == true;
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
      emailVerified: emailVerified,
      address: singleAddr,
      addressNote: singleNote,
      birthDate: birthDate,
      salutation: salutation,
      waVerified: waVerified,
      points: pts,
      tier: tier,
      visits: visits,
      totalSpend: spend,
      hasPin: hasPin,
      memberCode: memCode,
      savedAddresses: parsedAddrs,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'phone': phone,
        'name': name,
        'email': email,
        'emailVerified': emailVerified,
        'address': address,
        'addressNote': addressNote,
        'birthDate': birthDate,
        'salutation': salutation,
        'waVerified': waVerified,
        'points': points,
        'tier': tier,
        'visits': visits,
        'totalSpend': totalSpend,
        'hasPin': hasPin,
        'memberCode': memberCode,
        'savedAddresses': savedAddresses.map((a) => a.toMap()).toList(),
      };
}

/// Model produk publik dari `nf_inventory_public` / `nf_inventory` (tanpa kolom internal `cost`).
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
    this.isObralFlag = false,
    this.explicitDiscountPercent = 0,
    this.description = '',
    this.isParcelTierVariant = false,
    this.parcelParentKey = '',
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
  final bool isObralFlag;
  final int explicitDiscountPercent;
  final String description;
  final bool isParcelTierVariant;
  final String parcelParentKey;

  static final RegExp _durianRe = RegExp(
    r'durian|duren|bawor|musang\s*king|duri\s*hitam|montong|manohara|ochee|black\s*thorn',
    caseSensitive: false,
  );

  factory CatalogProduct.fromMap(Map<String, dynamic> map) {
    double toD(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;
    int toI(dynamic v) =>
        v is num ? v.round() : (double.tryParse('$v')?.round() ?? 0);

    final nested = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : const <String, dynamic>{};

    var rawUnit = (map['unit'] ?? nested['unit'] ?? 'Gram').toString().trim();
    if (rawUnit.toLowerCase() == 'kg') rawUnit = 'Gram';

    return CatalogProduct(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? nested['name'] ?? 'Buah Segar').toString(),
      category: (map['category'] ?? nested['category'] ?? 'Buah').toString(),
      unit: rawUnit.isEmpty ? 'Gram' : rawUnit,
      price: toD(map['price'] ?? nested['price']),
      stock: toD(map['stock'] ?? nested['stock']),
      imgUrl: (map['img_url'] ?? map['imgUrl'] ?? nested['img'] ?? '').toString(),
      origPrice: toD(map['origPrice'] ?? nested['origPrice'] ?? nested['originalPrice']),
      bundleQty: toI(map['bundleQty'] ?? nested['bundleQty']),
      bundlePrice: toD(map['bundlePrice'] ?? nested['bundlePrice']),
      isDynamicPrice: map['isDynamicPrice'] == true || nested['isDynamicPrice'] == true,
      isObralFlag: map['isObral'] == true || nested['isObral'] == true,
      explicitDiscountPercent: toI(map['discountPercent'] ?? nested['discountPercent']),
      description: (map['desc'] ?? nested['desc'] ?? nested['description'] ?? '')
          .toString()
          .trim(),
      isParcelTierVariant: map['parcelTierVariant'] == true ||
          nested['parcelTierVariant'] == true,
      parcelParentKey: (map['parcelParentKey'] ?? nested['parcelParentKey'] ?? '')
          .toString()
          .trim(),
    );
  }

  Map<String, dynamic> toCacheMap() => {
        'id': id,
        'name': name,
        'category': category,
        'unit': unit,
        'price': price,
        'stock': stock,
        'img_url': imgUrl,
        'origPrice': origPrice,
        'bundleQty': bundleQty,
        'bundlePrice': bundlePrice,
        'isDynamicPrice': isDynamicPrice,
        'isObral': isObralFlag,
        'discountPercent': explicitDiscountPercent,
        'desc': description,
        'parcelTierVariant': isParcelTierVariant,
        'parcelParentKey': parcelParentKey,
      };

  String get cleanName => name.replaceAll('[OBRAL]', '').trim();

  /// Harga tampilan: untuk Durian/produk `isDynamicPrice` dengan harga 0, fallback ke Rp 50.000 (selaras Web).
  double get effectiveDisplayPrice =>
      (isDynamicPrice && price <= 0) ? 50000.0 : price;

  bool get isPromo =>
      isObralFlag ||
      name.toUpperCase().contains('[OBRAL]') ||
      (origPrice > price && price > 0);

  int get discountPercent {
    if (explicitDiscountPercent > 0) return explicitDiscountPercent.clamp(1, 95);
    if (origPrice > price && origPrice > 0) {
      return (((origPrice - price) / origPrice) * 100).round().clamp(1, 95);
    }
    return 0;
  }

  bool get isJuice => category.toLowerCase().contains('jus');
  bool get isParcel =>
      category.toLowerCase().contains('parsel') ||
      category.toLowerCase().contains('parcel');
  bool get isDurian => _durianRe.hasMatch(cleanName) || _durianRe.hasMatch(category);
  bool get isCutFruit =>
      category.toLowerCase().contains('potong') ||
      category.toLowerCase().contains('pack');
  bool get isMadeToOrderJuice => isJuice && stock <= 0;
  bool get isPreOrderParcel => isParcel && stock <= 0;
  bool get isMlUnit => unit.toLowerCase() == 'ml';
  bool get isWeightOrVolumeUnit => unit.toLowerCase() == 'gram' || isMlUnit;
  bool get needsCatalogWatermark => imgUrl.contains('assets/catalog/');

  CatalogProduct withBranchOverride({
    double? priceOverride,
    double? promoPriceOverride,
    double? stockOverride,
  }) {
    final nextPrice = (promoPriceOverride != null && promoPriceOverride > 0)
        ? promoPriceOverride
        : ((priceOverride != null && priceOverride > 0) ? priceOverride : price);
    final nextOrig = (promoPriceOverride != null &&
            promoPriceOverride > 0 &&
            (priceOverride ?? price) > promoPriceOverride)
        ? (priceOverride ?? price)
        : origPrice;
    return CatalogProduct(
      id: id,
      name: name,
      category: category,
      unit: unit,
      price: nextPrice,
      stock: stockOverride ?? stock,
      imgUrl: imgUrl,
      origPrice: nextOrig,
      bundleQty: bundleQty,
      bundlePrice: bundlePrice,
      isDynamicPrice: isDynamicPrice,
      isObralFlag: isObralFlag || (promoPriceOverride != null && promoPriceOverride > 0),
      explicitDiscountPercent: explicitDiscountPercent,
      description: description,
      isParcelTierVariant: isParcelTierVariant,
      parcelParentKey: parcelParentKey,
    );
  }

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

  bool get isVisibleInCatalog =>
      !isSupplyOrPackaging &&
      (!isParcelTierVariant || stock > 0) &&
      (stock > 0 || isParcel || isJuice);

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

  String get displayPriceUnit {
    final u = unit.toLowerCase();
    if (u == 'gram') return 'Kg';
    if (u == 'ml') return 'Liter';
    return unit;
  }

  String get displayCategory => category
      .replaceAll(RegExp(r'[^\w\s&/,()-]'), '')
      .trim()
      .isEmpty
      ? 'Buah Segar'
      : category.replaceAll(RegExp(r'[^\w\s&/,()-]'), '').trim();

  String get displayStock {
    if (isJuice) return 'Made to Order';
    if (isParcel) return stock > 0 ? 'Ready ${stock.round()} $unit' : 'Pre-Order';
    if (stock <= 0) return 'Stok Habis';
    final u = unit.toLowerCase();
    if (u == 'gram') {
      if (stock >= 1000) {
        final kg = stock / 1000.0;
        return '${kg.toStringAsFixed(kg == kg.roundToDouble() ? 0 : 1).replaceAll('.', ',')} Kg';
      }
      return '${stock.round()} gr';
    }
    if (u == 'ml') {
      if (stock >= 1000) {
        final l = stock / 1000.0;
        return '${l.toStringAsFixed(l == l.roundToDouble() ? 0 : 1).replaceAll('.', ',')} L';
      }
      return '${stock.round()} ml';
    }
    return '${stock.round()} $unit';
  }

  double get defaultOrderQty => isWeightOrVolumeUnit ? 500 : 1;
}
