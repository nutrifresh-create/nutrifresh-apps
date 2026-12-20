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
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double price;
  final double stock;
  final String imgUrl;

  factory CatalogProduct.fromMap(Map<String, dynamic> map) {
    double toDouble(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? 0.0;
    }

    final nested = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : const <String, dynamic>{};
    return CatalogProduct(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? nested['name'] ?? 'Buah Segar').toString(),
      category: (map['category'] ?? nested['category'] ?? 'Buah').toString(),
      unit: (map['unit'] ?? nested['unit'] ?? 'Gram').toString(),
      price: toDouble(map['price'] ?? nested['price']),
      stock: toDouble(map['stock'] ?? nested['stock']),
      imgUrl: (map['img_url'] ?? nested['img'] ?? '').toString(),
    );
  }

  String get displayPriceUnit {
    switch (unit.toLowerCase()) {
      case 'gram':
        return 'Kg';
      default:
        return unit;
    }
  }
}
