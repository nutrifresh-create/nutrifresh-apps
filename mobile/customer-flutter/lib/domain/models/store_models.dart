import 'dart:math';

import '../../core/utils/qris_engine.dart';

/// Cabang gerai NutriFresh dari `store_settings.branches`.
class StoreBranch {
  const StoreBranch({
    required this.id,
    required this.name,
    this.address = '',
    this.lat = -7.705366,
    this.lng = 109.014959,
    this.waNumber = '',
    this.deliveryChannel = 'ojol',
    this.shippingBaseFee = 5000,
    this.shippingBaseKm = 2.0,
    this.shippingPerKmFee = 2500,
    this.maxDeliveryKm = 10.0,
    this.freeShippingMinOrder = 0,
    this.freeShippingMaxKm = 5.0,
    this.active = true,
  });

  final String id;
  final String name;
  final String address;
  final double lat;
  final double lng;
  final String waNumber;
  final String deliveryChannel; // 'staff' | 'ojol'
  final int shippingBaseFee;
  final double shippingBaseKm;
  final int shippingPerKmFee;
  final double maxDeliveryKm;
  final int freeShippingMinOrder;
  final double freeShippingMaxKm;
  final bool active;

  String get shortName => name
      .replaceAll(RegExp(r'^NutriFresh\s*[-–|]?\s*', caseSensitive: false), '')
      .trim()
      .isEmpty
      ? name
      : name
          .replaceAll(RegExp(r'^NutriFresh\s*[-–|]?\s*', caseSensitive: false), '')
          .trim();

  double distanceKmFrom(double targetLat, double targetLng) {
    const r = 6371.0;
    final dLat = (targetLat - lat) * pi / 180.0;
    final dLon = (targetLng - lng) * pi / 180.0;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat * pi / 180.0) *
            cos(targetLat * pi / 180.0) *
            sin(dLon / 2) *
            sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  /// Estimasi ongkir jalan raya (Haversine × 1.28, pembulatan kelipatan Rp 500 selaras `web/index.html`).
  ShippingQuote estimateShipping(
    double roadKm,
    int orderSubtotal, {
    int globalFreeMinOrder = 0,
  }) {
    if (deliveryChannel == 'ojol') {
      return ShippingQuote(
        fee: 0,
        distanceKm: roadKm,
        isOutOfRange: false,
        label: 'Ongkir Maxim / Ojol dibayar ke driver',
        isOjol: true,
      );
    }
    if (maxDeliveryKm > 0 && roadKm > maxDeliveryKm) {
      return ShippingQuote(
        fee: 0,
        distanceKm: roadKm,
        isOutOfRange: true,
        label: 'Di luar jangkauan kurir toko (${roadKm.toStringAsFixed(1)} km)',
        isOjol: false,
      );
    }
    final effFreeMin =
        freeShippingMinOrder > 0 ? freeShippingMinOrder : globalFreeMinOrder;
    if (effFreeMin > 0 &&
        orderSubtotal >= effFreeMin &&
        (freeShippingMaxKm <= 0 || roadKm <= freeShippingMaxKm)) {
      return ShippingQuote(
        fee: 0,
        distanceKm: roadKm,
        isOutOfRange: false,
        label: 'Gratis Ongkir (${roadKm.toStringAsFixed(1)} km)',
        isOjol: false,
      );
    }
    final extraKm = roadKm > shippingBaseKm ? (roadKm - shippingBaseKm).ceil() : 0;
    final rawFee = shippingBaseFee + (extraKm * shippingPerKmFee);
    final fee = rawFee <= 0 ? 0 : ((rawFee / 500.0).round() * 500);
    return ShippingQuote(
      fee: fee,
      distanceKm: roadKm,
      isOutOfRange: false,
      label: 'Ongkir Toko ± ${formatRupiah(fee)} (${roadKm.toStringAsFixed(1)} km)',
      isOjol: false,
    );
  }

  factory StoreBranch.fromMap(
    Map<String, dynamic> map, {
    String defaultChannel = 'ojol',
  }) {
    double toD(dynamic v, double fb) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? fb;
    int toI(dynamic v, int fb) =>
        v is num ? v.round() : (double.tryParse('$v')?.round() ?? fb);
    return StoreBranch(
      id: (map['id'] ?? 'cabang-1').toString().trim(),
      name: (map['name'] ?? 'NutriFresh Cilacap').toString().trim(),
      address: (map['address'] ?? '').toString().trim(),
      lat: toD(map['lat'], -7.705366),
      lng: toD(map['lng'], 109.014959),
      waNumber: (map['waNumber'] ?? map['wa_number'] ?? '').toString().trim(),
      deliveryChannel:
          (map['deliveryChannel'] ?? defaultChannel).toString().trim().toLowerCase(),
      shippingBaseFee: toI(map['shippingBaseFee'], 5000),
      shippingBaseKm: toD(map['shippingBaseKm'], 2.0),
      shippingPerKmFee: toI(map['shippingPerKmFee'], 2500),
      maxDeliveryKm: toD(map['maxDeliveryKm'], 10.0),
      freeShippingMinOrder: toI(map['freeShippingMinOrder'], 0),
      freeShippingMaxKm: toD(map['freeShippingMaxKm'], 5.0),
      active: map['active'] != false,
    );
  }
}

class ShippingQuote {
  const ShippingQuote({
    required this.fee,
    required this.distanceKm,
    required this.isOutOfRange,
    required this.label,
    required this.isOjol,
  });

  final int fee;
  final double distanceKm;
  final bool isOutOfRange;
  final String label;
  final bool isOjol;
}

class BroadcastPromo {
  const BroadcastPromo({
    required this.title,
    required this.body,
    this.id = '',
    this.imageUrl = '',
    this.active = true,
    this.startAt = '',
    this.expiresAt = '',
    this.sentAt = '',
  });

  final String id;
  final String title;
  final String body;
  final String imageUrl;
  final bool active;
  final String startAt;
  final String expiresAt;
  final String sentAt;

  /// Cek apakah popup promo sedang ON dan berada di dalam rentang waktu tayang aktif.
  bool get isCurrentlyActive {
    if (!active) return false;
    if (title.isEmpty && body.isEmpty) return false;
    final now = DateTime.now().toUtc();
    if (startAt.isNotEmpty) {
      final st = DateTime.tryParse(startAt)?.toUtc();
      if (st != null && now.isBefore(st)) return false;
    }
    if (expiresAt.isNotEmpty) {
      final ex = DateTime.tryParse(expiresAt)?.toUtc();
      if (ex != null && now.isAfter(ex)) return false;
    } else if (sentAt.isNotEmpty) {
      // Pengaman otomatis: broadcast lama tanpa expiresAt berhenti tampil setelah 7 hari.
      final s = DateTime.tryParse(sentAt)?.toUtc();
      if (s != null && now.difference(s).inDays >= 7) return false;
    }
    return true;
  }

  factory BroadcastPromo.fromMap(Map<String, dynamic> map) => BroadcastPromo(
        id: (map['id'] ?? '').toString().trim(),
        title: (map['title'] ?? '').toString().trim(),
        body: (map['body'] ?? '').toString().trim(),
        imageUrl: (map['imageUrl'] ?? map['imgUrl'] ?? '').toString().trim(),
        active: map['active'] != false,
        startAt: (map['startAt'] ?? map['start_at'] ?? '').toString().trim(),
        expiresAt: (map['expiresAt'] ?? map['expires_at'] ?? map['endDate'] ?? '').toString().trim(),
        sentAt: (map['sentAt'] ?? map['sent_at'] ?? '').toString().trim(),
      );
}

/// Konfigurasi min budget & preset per jenis parsel (selaras `web/index.html:15004`).
class ParcelTypeConfig {
  const ParcelTypeConfig({
    required this.typeKey,
    required this.label,
    required this.minBudget,
    required this.defaultBudget,
    required this.presets,
    this.fixedTierOnly = false,
  });

  final String typeKey;
  final String label;
  final int minBudget;
  final int defaultBudget;
  final List<int> presets;

  /// Bila `true`, pelanggan memilih harga dari tombol kelas harga resmi saja (tanpa ketik bebas).
  final bool fixedTierOnly;

  int snapBudget(int raw) {
    if (fixedTierOnly && presets.isNotEmpty) {
      if (presets.contains(raw)) return raw;
      return defaultBudget;
    }
    return raw >= minBudget ? raw : defaultBudget;
  }

  static const List<ParcelTypeConfig> all = [
    ParcelTypeConfig(
      typeKey: 'Parcel Keranjang',
      label: 'Keranjang',
      minBudget: 120000,
      defaultBudget: 120000,
      presets: [120000, 150000, 200000, 250000, 300000, 350000, 400000],
      fixedTierOnly: true,
    ),
    ParcelTypeConfig(
      typeKey: 'Parcel Piringan',
      label: 'Piringan',
      minBudget: 50000,
      defaultBudget: 50000,
      presets: [50000, 75000, 100000],
      fixedTierOnly: true,
    ),
    ParcelTypeConfig(
      typeKey: 'Parcel Box',
      label: 'Box',
      minBudget: 120000,
      defaultBudget: 120000,
      presets: [120000, 150000, 200000, 250000],
      fixedTierOnly: true,
    ),
    ParcelTypeConfig(
      typeKey: 'Buket Buah',
      label: 'Buket Buah',
      minBudget: 200000,
      defaultBudget: 200000,
      presets: [200000, 250000, 300000, 350000, 500000],
    ),
    ParcelTypeConfig(
      typeKey: 'Paket Buah Acara',
      label: 'Paket Acara',
      minBudget: 50000,
      defaultBudget: 75000,
      presets: [50000, 75000, 100000, 150000, 200000],
    ),
    ParcelTypeConfig(
      typeKey: 'Custom',
      label: 'Custom',
      minBudget: 50000,
      defaultBudget: 100000,
      presets: [50000, 100000, 150000, 200000, 250000],
    ),
  ];

  static ParcelTypeConfig forKey(String key) {
    final clean = key.trim().toLowerCase();
    for (final c in all) {
      if (c.typeKey.toLowerCase() == clean) return c;
    }
    if (clean.contains('piringan') || clean.contains('piring')) return all[1];
    if (clean.contains('box') || clean.contains('kotak')) return all[2];
    if (clean.contains('keranjang')) return all[0];
    if (clean.contains('buket')) return all[3];
    if (clean.contains('acara')) return all[4];
    return all.first;
  }
}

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
    this.actionTarget = '',
    this.kind = 'promo',
    this.active = true,
    this.autoOnlyWhenObral = false,
    this.startDate = '',
    this.endDate = '',
    this.hideTextOverlay = false,
    this.bgPosX = 50.0,
    this.bgPosY = 50.0,
    this.bgZoom = 100.0,
    this.cutoutScale = 108.0,
    this.cutoutOffsetY = 0.0,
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
  final String actionTarget;
  final String kind;
  final bool active;
  final bool autoOnlyWhenObral;
  final String startDate;
  final String endDate;
  final bool hideTextOverlay;
  final double bgPosX;
  final double bgPosY;
  final double bgZoom;
  final double cutoutScale;
  final double cutoutOffsetY;

  bool isVisibleNow({required bool hasObralStock, DateTime? now}) {
    if (!active) return false;
    if (autoOnlyWhenObral && !hasObralStock) return false;
    final ref = now ?? DateTime.now();
    if (startDate.isNotEmpty) {
      final sd = DateTime.tryParse(startDate);
      if (sd != null && ref.isBefore(sd)) return false;
    }
    if (endDate.isNotEmpty) {
      final ed = DateTime.tryParse(endDate);
      if (ed != null && ref.isAfter(ed.add(const Duration(days: 1)))) return false;
    }
    return true;
  }

  factory PromoBannerSlide.fromMap(Map<String, dynamic> map) {
    double toD(dynamic v, double fallback) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;
    final rawImg = (map['imgData'] ?? map['imgUrl'] ?? map['img'] ?? '')
        .toString()
        .trim();
    var mode = (map['visualMode'] ?? '').toString().trim().toLowerCase();
    if (mode != 'cutout' && mode != 'poster' && mode != 'bg_overlay') {
      if (rawImg.isNotEmpty && map['hideTextOverlay'] == true) {
        mode = 'poster';
      } else if (rawImg.isNotEmpty) {
        mode = 'bg_overlay';
      } else {
        mode = 'cutout';
      }
    }
    return PromoBannerSlide(
      title: (map['title'] ?? 'Buah Segar Pilihan').toString().trim(),
      subtitle: (map['desc'] ?? map['subtitle'] ?? 'Langsung dari gerai NutriFresh')
          .toString()
          .trim(),
      imageUrl: rawImg,
      badge: (map['badge'] ?? 'SPESIAL').toString().trim(),
      theme: (map['theme'] ?? 'green').toString().trim().toLowerCase(),
      visualMode: mode,
      ctaText: (map['ctaText'] ?? '').toString().trim(),
      promoChip: (map['promoChip'] ?? '').toString().trim(),
      actionType: (map['actionType'] ?? '').toString().trim().toLowerCase(),
      actionTarget: (map['actionTarget'] ?? '').toString().trim(),
      kind: (map['kind'] ?? 'promo').toString().trim().toLowerCase(),
      active: map['active'] != false,
      autoOnlyWhenObral: map['autoOnlyWhenObral'] == true,
      startDate: (map['startDate'] ?? '').toString().trim(),
      endDate: (map['endDate'] ?? '').toString().trim(),
      hideTextOverlay: mode == 'poster' || map['hideTextOverlay'] == true,
      bgPosX: toD(map['bgPosX'], 50.0).clamp(0.0, 100.0),
      bgPosY: toD(map['bgPosY'], 50.0).clamp(0.0, 100.0),
      bgZoom: toD(map['bgZoom'], 100.0).clamp(100.0, 180.0),
      cutoutScale: toD(map['cutoutScale'], 108.0).clamp(55.0, 165.0),
      cutoutOffsetY: toD(map['cutoutOffsetY'], 0.0).clamp(-30.0, 30.0),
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

  bool get isBri => bankName.toUpperCase().contains('BRI');
  bool get isMandiri => bankName.toUpperCase().contains('MANDIRI');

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
    this.transferActiveBank = 'bri',
    this.bankTransferInfo = '',
    this.qrisActiveBank = 'mandiri',
    this.qrisMandiriPayload = QrisEngine.defaultMandiriPayload,
    this.qrisBriPayload = QrisEngine.defaultBriPayload,
    this.qrisCustomPayload = '',
    this.catalogTicker = '',
    this.freeShippingMinOrder = 0,
    this.promoActive = true,
    this.showFlashSaleCard = true,
    this.bannerAutoplaySec = 5,
    this.showPointRewardsCatalog = true,
    this.pointsEnabled = true,
    this.pointsRpPerPoint = 1000,
    this.pointsRedeemUnit = 50,
    this.pointsRedeemRp = 1000,
    this.defaultDeliveryChannel = 'ojol',
    this.gmapsUrl = '',
    this.storeLat = -7.705366,
    this.storeLng = 109.014959,
    this.bannerSize = 'normal',
    this.googleMapsApiKey = '',
    this.tomtomApiKey = '',
    this.promoSlides = const [],
    this.branches = const [],
    this.latestBroadcastPromo,
    this.hasPortalPointConfig = false,
  });

  final String waNumber;
  final String shopAddress;
  final String shopHours;
  final String transferActiveBank;
  final String bankTransferInfo;
  final String qrisActiveBank;
  final String qrisMandiriPayload;
  final String qrisBriPayload;
  final String qrisCustomPayload;
  final String catalogTicker;
  final int freeShippingMinOrder;
  final bool promoActive;
  final bool showFlashSaleCard;
  final int bannerAutoplaySec;
  final bool showPointRewardsCatalog;
  final bool pointsEnabled;
  final int pointsRpPerPoint;
  final int pointsRedeemUnit;
  final int pointsRedeemRp;
  final String defaultDeliveryChannel;
  final String gmapsUrl;
  final double storeLat;
  final double storeLng;
  final String bannerSize; // 'compact' | 'normal' | 'large'
  final String googleMapsApiKey;
  final String tomtomApiKey;
  final List<PromoBannerSlide> promoSlides;
  final List<StoreBranch> branches;
  final BroadcastPromo? latestBroadcastPromo;
  final bool hasPortalPointConfig;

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

  /// Estimasi poin yang diperoleh dari nominal belanja (mengikuti `pointsRpPerPoint`).
  int estimateEarnedPoints(int totalRp) {
    if (!pointsEnabled || totalRp <= 0) return 0;
    final per = pointsRpPerPoint > 0 ? pointsRpPerPoint : 1000;
    return totalRp ~/ per;
  }

  /// Nilai tukar rupiah mengikuti aturan POS/Web (`floor(pts / pointsRedeemUnit) * pointsRedeemRp`).
  /// Contoh: 219 poin dengan aturan 50 poin = Rp 1.000 -> Rp 4.000.
  int worthRpForPoints(int points) {
    final unit = pointsRedeemUnit > 0 ? pointsRedeemUnit : 50;
    final val = pointsRedeemRp > 0 ? pointsRedeemRp : 1000;
    if (points <= 0) return 0;
    return (points ~/ unit) * val;
  }

  /// Nilai rupiah kasar per 1 poin.
  int get pointValueRp =>
      pointsRedeemUnit > 0 ? (pointsRedeemRp ~/ pointsRedeemUnit) : 20;

  String get cleanWaDigits {
    final d = waNumber.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '6289508011241';
    if (d.startsWith('0')) return '62${d.substring(1)}';
    if (d.startsWith('8')) return '62$d';
    return d;
  }

  List<StoreBranch> get effectiveBranches {
    final act = branches.where((b) => b.active).toList(growable: false);
    if (act.isNotEmpty) return act;
    return [
      StoreBranch(
        id: 'cabang-1',
        name: 'NutriFresh Cilacap',
        address: shopAddress,
        lat: storeLat,
        lng: storeLng,
        waNumber: waNumber,
        deliveryChannel: defaultDeliveryChannel,
        freeShippingMinOrder: freeShippingMinOrder,
      ),
    ];
  }

  /// Mengembalikan payload QRIS yang sedang aktif di pengaturan POS (mendukung Mandiri, BRI, & Custom).
  String get activeQrisPayload {
    if (qrisActiveBank == 'custom' && qrisCustomPayload.isNotEmpty) {
      return qrisCustomPayload;
    }
    if (qrisActiveBank == 'bri') return qrisBriPayload;
    return qrisMandiriPayload;
  }

  String get activeQrisBankLabel {
    if (qrisActiveBank == 'custom' && qrisCustomPayload.isNotEmpty) {
      return 'QRIS Toko';
    }
    return qrisActiveBank == 'bri' ? 'Bank BRI' : 'Bank Mandiri';
  }

  /// Parsing dinamis `bankTransferInfo` dari POS (bila diatur), dengan fallback rekening resmi BRI & Mandiri.
  List<BankTransferAccount> get bankAccounts {
    final raw = bankTransferInfo.trim();
    if (raw.isEmpty) return BankTransferAccount.defaults;
    final lines = raw
        .split(RegExp(r'[\n;|]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final parsed = <BankTransferAccount>[];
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
        BankTransferAccount(
          bankName: before.isNotEmpty ? before : 'Rekening Toko',
          accountNumber: digits,
          formattedNumber: formatted,
          accountHolder: holder.isNotEmpty ? holder : 'NUTRIFRESH',
        ),
      );
    }
    return parsed.isNotEmpty ? parsed : BankTransferAccount.defaults;
  }

  /// Mengembalikan 1 rekening transfer yang aktif diatur di Pengaturan POS (sama seperti QRIS).
  BankTransferAccount get activeBankAccount {
    final list = bankAccounts;
    final wantMandiri = transferActiveBank.trim().toLowerCase() == 'mandiri';
    for (final acc in list) {
      if (wantMandiri && acc.isMandiri) return acc;
      if (!wantMandiri && acc.isBri) return acc;
    }
    if (list.length == 1) return list.first;
    return wantMandiri
        ? BankTransferAccount.defaults[1]
        : BankTransferAccount.defaults[0];
  }

  /// Pertahankan overlay `pointConfig` & `paymentInfo` saat `refreshCatalog()` memuat ulang `store_settings`.
  StoreSettings preserveOverlaysFrom(StoreSettings prev) {
    return StoreSettings(
      waNumber: waNumber.isNotEmpty ? waNumber : prev.waNumber,
      shopAddress: shopAddress,
      shopHours: shopHours,
      transferActiveBank: transferActiveBank,
      bankTransferInfo:
          bankTransferInfo.isNotEmpty ? bankTransferInfo : prev.bankTransferInfo,
      qrisActiveBank: qrisActiveBank,
      qrisMandiriPayload: qrisMandiriPayload,
      qrisBriPayload: qrisBriPayload,
      qrisCustomPayload:
          qrisCustomPayload.isNotEmpty ? qrisCustomPayload : prev.qrisCustomPayload,
      catalogTicker: catalogTicker,
      freeShippingMinOrder: freeShippingMinOrder,
      promoActive: promoActive,
      showFlashSaleCard: showFlashSaleCard,
      bannerAutoplaySec: bannerAutoplaySec,
      showPointRewardsCatalog: showPointRewardsCatalog,
      pointsEnabled: pointsEnabled,
      pointsRpPerPoint:
          prev.hasPortalPointConfig ? prev.pointsRpPerPoint : pointsRpPerPoint,
      pointsRedeemUnit:
          prev.hasPortalPointConfig ? prev.pointsRedeemUnit : pointsRedeemUnit,
      pointsRedeemRp:
          prev.hasPortalPointConfig ? prev.pointsRedeemRp : pointsRedeemRp,
      defaultDeliveryChannel: defaultDeliveryChannel,
      gmapsUrl: gmapsUrl,
      storeLat: storeLat,
      storeLng: storeLng,
      bannerSize: bannerSize,
      googleMapsApiKey: googleMapsApiKey,
      tomtomApiKey: tomtomApiKey,
      promoSlides: promoSlides,
      branches: branches,
      latestBroadcastPromo: latestBroadcastPromo,
      hasPortalPointConfig: prev.hasPortalPointConfig,
    );
  }

  StoreSettings mergePaymentInfo(Map<String, dynamic> payInfo) {
    if (payInfo.isEmpty) return this;
    final pBank = (payInfo['qrisActiveBank'] ?? '').toString().trim().toLowerCase();
    final pMandiri = (payInfo['qrisMandiriPayload'] ?? '').toString().trim();
    final pBri = (payInfo['qrisBriPayload'] ?? '').toString().trim();
    final pPrimary = (payInfo['qrisPayload'] ?? '').toString().trim();
    final pPrimaryBank = pPrimary.isNotEmpty ? QrisEngine.detectBankKey(pPrimary) : '';
    final resolvedBank = (pBank == 'bri' || pBank == 'mandiri' || pBank == 'custom')
        ? pBank
        : (pPrimaryBank == 'bri' || pPrimaryBank == 'mandiri' || pPrimaryBank == 'custom'
            ? pPrimaryBank
            : qrisActiveBank);
    final pTransfer = (payInfo['transferActiveBank'] ?? '').toString().trim().toLowerCase();
    final resolvedTransfer =
        (pTransfer == 'bri' || pTransfer == 'mandiri') ? pTransfer : transferActiveBank;
    return StoreSettings(
      waNumber: (payInfo['waNumber'] ?? '').toString().trim().isNotEmpty
          ? (payInfo['waNumber']).toString().trim()
          : waNumber,
      shopAddress: shopAddress,
      shopHours: shopHours,
      transferActiveBank: resolvedTransfer,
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
      qrisCustomPayload:
          pPrimaryBank == 'custom' ? pPrimary : qrisCustomPayload,
      catalogTicker: catalogTicker,
      freeShippingMinOrder: freeShippingMinOrder,
      promoActive: promoActive,
      showFlashSaleCard: showFlashSaleCard,
      bannerAutoplaySec: bannerAutoplaySec,
      showPointRewardsCatalog: showPointRewardsCatalog,
      pointsEnabled: pointsEnabled,
      pointsRpPerPoint: pointsRpPerPoint,
      pointsRedeemUnit: pointsRedeemUnit,
      pointsRedeemRp: pointsRedeemRp,
      defaultDeliveryChannel: defaultDeliveryChannel,
      gmapsUrl: gmapsUrl,
      storeLat: storeLat,
      storeLng: storeLng,
      bannerSize: bannerSize,
      googleMapsApiKey: googleMapsApiKey,
      tomtomApiKey: tomtomApiKey,
      promoSlides: promoSlides,
      branches: branches,
      latestBroadcastPromo: latestBroadcastPromo,
      hasPortalPointConfig: hasPortalPointConfig,
    );
  }

  StoreSettings withPointConfig({
    int? rpPerPoint,
    int? redeemUnitPoints,
    int? redeemUnitRp,
  }) =>
      StoreSettings(
        waNumber: waNumber,
        shopAddress: shopAddress,
        shopHours: shopHours,
        transferActiveBank: transferActiveBank,
        bankTransferInfo: bankTransferInfo,
        qrisActiveBank: qrisActiveBank,
        qrisMandiriPayload: qrisMandiriPayload,
        qrisBriPayload: qrisBriPayload,
        qrisCustomPayload: qrisCustomPayload,
        catalogTicker: catalogTicker,
        freeShippingMinOrder: freeShippingMinOrder,
        promoActive: promoActive,
        showFlashSaleCard: showFlashSaleCard,
        bannerAutoplaySec: bannerAutoplaySec,
        showPointRewardsCatalog: showPointRewardsCatalog,
        pointsEnabled: pointsEnabled,
        pointsRpPerPoint: (rpPerPoint != null && rpPerPoint > 0)
            ? rpPerPoint
            : pointsRpPerPoint,
        pointsRedeemUnit: (redeemUnitPoints != null && redeemUnitPoints > 0)
            ? redeemUnitPoints
            : pointsRedeemUnit,
        pointsRedeemRp: (redeemUnitRp != null && redeemUnitRp > 0)
            ? redeemUnitRp
            : pointsRedeemRp,
        defaultDeliveryChannel: defaultDeliveryChannel,
        gmapsUrl: gmapsUrl,
        storeLat: storeLat,
        storeLng: storeLng,
        bannerSize: bannerSize,
        googleMapsApiKey: googleMapsApiKey,
        tomtomApiKey: tomtomApiKey,
        promoSlides: promoSlides,
        branches: branches,
        latestBroadcastPromo: latestBroadcastPromo,
        hasPortalPointConfig: true,
      );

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
    final defChan = (map['defaultDeliveryChannel'] ?? 'ojol')
        .toString()
        .trim()
        .toLowerCase();
    final brRaw = map['branches'];
    final brList = <StoreBranch>[];
    if (brRaw is List) {
      for (final item in brRaw) {
        if (item is Map) {
          brList.add(
            StoreBranch.fromMap(
              Map<String, dynamic>.from(item),
              defaultChannel: defChan,
            ),
          );
        }
      }
    }
    BroadcastPromo? bc;
    if (map['latestBroadcastPromo'] is Map) {
      final parsed = BroadcastPromo.fromMap(
        Map<String, dynamic>.from(map['latestBroadcastPromo'] as Map),
      );
      if (parsed.title.isNotEmpty || parsed.body.isNotEmpty) bc = parsed;
    }
    double toD(dynamic v, double fb) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? fb;
    int toI(dynamic v, int fb) =>
        v is num ? v.round() : (double.tryParse('$v')?.round() ?? fb);
    String firstNonEmpty(dynamic a, String b) {
      final sa = (a ?? '').toString().trim();
      return sa.isNotEmpty ? sa : b;
    }

    final primaryQris = (map['qrisPayload'] ?? '').toString().trim();
    final primaryBank =
        primaryQris.isNotEmpty ? QrisEngine.detectBankKey(primaryQris) : '';
    final mandiri = firstNonEmpty(
      map['qrisMandiriPayload'],
      primaryBank == 'mandiri' ? primaryQris : '',
    );
    final bri = firstNonEmpty(
      map['qrisBriPayload'],
      primaryBank == 'bri' ? primaryQris : '',
    );
    final customQris = primaryBank == 'custom' ? primaryQris : '';
    final rawActive = (map['qrisActiveBank'] ?? '').toString().trim().toLowerCase();
    final activeBank = (rawActive == 'bri' || rawActive == 'mandiri' || rawActive == 'custom')
        ? rawActive
        : (primaryBank == 'bri' || primaryBank == 'custom' ? primaryBank : 'mandiri');

    final rawTransfer = (map['transferActiveBank'] ?? '').toString().trim().toLowerCase();
    final activeTransferBank = rawTransfer == 'mandiri' ? 'mandiri' : 'bri';

    return StoreSettings(
      waNumber: (map['waNumber'] ?? '').toString().trim(),
      shopAddress: (map['shopAddress'] ?? map['storeAddress'] ?? 'Gerai NutriFresh Cilacap')
          .toString()
          .trim(),
      shopHours: (map['shopHours'] ?? '07.00 - 21.00 WIB').toString().trim(),
      transferActiveBank: activeTransferBank,
      bankTransferInfo: (map['bankTransferInfo'] ?? '').toString().trim(),
      qrisActiveBank: activeBank,
      qrisMandiriPayload:
          mandiri.isNotEmpty ? mandiri : QrisEngine.defaultMandiriPayload,
      qrisBriPayload: bri.isNotEmpty ? bri : QrisEngine.defaultBriPayload,
      qrisCustomPayload: customQris,
      catalogTicker: (map['catalogTicker'] ?? '').toString().trim(),
      freeShippingMinOrder: toI(map['freeShippingMinOrder'], 0),
      promoActive: map['promoActive'] != false,
      showFlashSaleCard: map['showFlashSaleCard'] != false,
      bannerAutoplaySec: toI(map['bannerAutoplaySec'], 5).clamp(2, 20),
      showPointRewardsCatalog: map['showPointRewardsCatalog'] != false,
      pointsEnabled: map['pointsEnabled'] != false,
      pointsRpPerPoint: toI(map['pointsRpPerPoint'], 1000).clamp(100, 1000000),
      pointsRedeemUnit: toI(map['pointsRedeemUnit'] ?? map['redeemUnitPoints'], 50)
          .clamp(1, 100000),
      pointsRedeemRp:
          toI(map['pointsRedeemRp'] ?? map['redeemUnitRp'], 1000).clamp(100, 1000000),
      defaultDeliveryChannel: defChan,
      gmapsUrl: (map['gmapsUrl'] ?? '').toString().trim(),
      storeLat: toD(map['storeLat'], -7.705366),
      storeLng: toD(map['storeLng'], 109.014959),
      bannerSize: () {
        final sz = (map['bannerSize'] ?? 'normal').toString().trim().toLowerCase();
        return (sz == 'compact' || sz == 'large') ? sz : 'normal';
      }(),
      googleMapsApiKey: (map['googleMapsApiKey'] ?? '').toString().trim(),
      tomtomApiKey: (map['tomtomApiKey'] ?? map['tomtom_api_key'] ?? '').toString().trim(),
      promoSlides: slides,
      branches: brList,
      latestBroadcastPromo: bc,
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
    final uLow = unit.toLowerCase();
    if (uLow == 'gram') {
      if (qty >= 1000) {
        final kg = qty / 1000.0;
        final text = kg == kg.roundToDouble() ? kg.toInt().toString() : kg.toStringAsFixed(2).replaceAll('.', ',');
        return '$text Kg';
      }
      return '${qty.round()} gr';
    }
    if (uLow == 'ml') {
      if (qty >= 1000) {
        final l = qty / 1000.0;
        final text = l == l.roundToDouble() ? l.toInt().toString() : l.toStringAsFixed(2).replaceAll('.', ',');
        return '$text L';
      }
      return '${qty.round()} ml';
    }
    return '${qty.round()} $unit';
  }

  CartItem copyWith({
    double? price,
    double? qty,
    String? imgUrl,
    int? bundleQty,
    double? bundlePrice,
    String? weightPref,
    String? itemNote,
  }) {
    return CartItem(
      productId: productId,
      name: name,
      category: category,
      unit: unit,
      price: price ?? this.price,
      qty: qty ?? this.qty,
      imgUrl: imgUrl ?? this.imgUrl,
      bundleQty: bundleQty ?? this.bundleQty,
      bundlePrice: bundlePrice ?? this.bundlePrice,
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
        'requestedQty': qty,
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

  String get qtyLabel {
    final uLow = unit.toLowerCase();
    if (uLow == 'gram') {
      return qty >= 1000
          ? '${(qty / 1000).toStringAsFixed(1).replaceAll('.0', '').replaceAll('.', ',')} Kg'
          : '${qty.round()} gr';
    }
    if (uLow == 'ml') {
      return qty >= 1000
          ? '${(qty / 1000).toStringAsFixed(1).replaceAll('.0', '').replaceAll('.', ',')} L'
          : '${qty.round()} ml';
    }
    return '${qty.round()} $unit';
  }

  factory OrderLineItem.fromMap(Map<String, dynamic> map) {
    final q = map['qty'] is num
        ? (map['qty'] as num).toDouble()
        : double.tryParse('${map['qty'] ?? 0}') ?? 0.0;
    final pr = map['price'] is num
        ? (map['price'] as num).round()
        : (double.tryParse('${map['price'] ?? 0}')?.round() ?? 0);
    final sub = map['subtotal'] is num
        ? (map['subtotal'] as num).round()
        : (double.tryParse('${map['subtotal'] ?? 0}')?.round() ?? 0);
    final u = (map['unit'] ?? 'Gram').toString();
    final uLow = u.toLowerCase();
    final computed = sub > 0
        ? sub
        : ((uLow == 'gram' || uLow == 'ml')
            ? ((pr * q) / 1000).round()
            : (pr * q).round());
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
    this.courierLat,
    this.courierLng,
    this.courierUpdatedAt = '',
    this.customerLat,
    this.customerLng,
    this.trackingUrl = '',
    this.voidReason = '',
    this.voucherCode = '',
    this.discountRp = 0,
    this.statusUpdatedAt = '',
    this.branchId = '',
    this.dpAmount = 0,
    this.ojolProvider = '',
    this.deliveryDate = '',
    this.deliveryTime = '',
    this.destinations = const [],
    this.rawParcelItems = const [],
    this.customerConfirmedAt = '',
    this.courierArrivedManualAt = '',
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
  final double? courierLat;
  final double? courierLng;
  final String courierUpdatedAt;
  final double? customerLat;
  final double? customerLng;
  final String trackingUrl;
  final String voidReason;
  final String voucherCode;
  final int discountRp;
  final String statusUpdatedAt;
  final String branchId;
  final int dpAmount;
  final String ojolProvider;
  final String deliveryDate;
  final String deliveryTime;
  final List<Map<String, dynamic>> destinations;
  final List<Map<String, dynamic>> rawParcelItems;
  final String customerConfirmedAt;
  final String courierArrivedManualAt;

  int get grandTotal => total + shippingFee;

  bool get isOjolDelivery {
    final s = status.toLowerCase();
    final d = deliveryMode.toLowerCase();
    return s.contains('ojol') || d.contains('ojol') || d.contains('maxim');
  }

  /// Tombol "Pesanan Sudah Saya Terima" hanya tampil saat driver Ojol/kurir benar-benar mengantar.
  bool get canConfirmOjolReceived {
    if (isDoneOrCancelled || customerConfirmedAt.isNotEmpty) return false;
    final s = status.trim();
    return s == 'Diantar Ojol' || s == 'Dikirim';
  }

  bool get isCourierDelivery => status.toLowerCase().contains('diantar kurir');
  bool get isParcelPo =>
      orderCode.toUpperCase().startsWith('PO-') ||
      lineItems.any((e) => e.name.toLowerCase().contains('parcel'));
  bool get isDoneOrCancelled => isCompleted || isCancelled;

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
      (status == 'Menunggu Pembayaran' ||
          status == 'Menunggu Konfirmasi' ||
          status == 'Menunggu Persetujuan');

  /// Langkah progres pesanan 0..4 selaras `send-push` & `web/index.html`.
  int get progressStepIndex {
    final s = status.toLowerCase();
    if (s == 'selesai' || s.startsWith('terkirim') || s.startsWith('pesanan diterima')) {
      return 4;
    }
    if (s.contains('diantar') ||
        s.contains('siap diambil') ||
        s.contains('siap ambil') ||
        s.contains('siap kirim') ||
        s.contains('disetujui')) {
      return 3;
    }
    if (s.contains('pembayaran') ||
        s.contains('persetujuan') ||
        s.contains('konfirmasi') ||
        s.contains('verifikasi')) {
      return 2;
    }
    if (s.contains('sedang ditimbang') || s.contains('dirakit')) {
      return 1;
    }
    return 0;
  }

  factory OnlineOrderSummary.fromMap(Map<String, dynamic> map) {
    int toI(dynamic v) =>
        v is num ? v.round() : (double.tryParse('$v')?.round() ?? 0);
    final nested = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : const <String, dynamic>{};
    // FIX C4: cek camelCase top-level `map['weighedItems']` dulu karena `nf_customer_get_orders` flat JSON!
    final weighedRaw =
        map['weighedItems'] ?? map['weighed_items'] ?? nested['weighedItems'];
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
    final destsRaw = map['destinations'] ?? nested['destinations'];
    final dests = destsRaw is List
        ? destsRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false)
        : const <Map<String, dynamic>>[];
    final rawParcels = map['parcelItems'] ?? nested['parcelItems'] ?? itemsRaw;
    final parcelItems = rawParcels is List
        ? rawParcels
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false)
        : const <Map<String, dynamic>>[];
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
      total: toI(rawTotal),
      shippingFee: toI(rawShip),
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
      weighPhotoUrl: (map['parcelPhotoUrl'] ?? map['weighPhotoUrl'] ?? map['weigh_photo_url'] ?? nested['parcelPhotoUrl'] ?? nested['weighPhotoUrl'] ?? '').toString().trim(),
      paymentProofUrl: (map['paymentProofUrl'] ?? map['payment_proof_url'] ?? nested['paymentProofUrl'] ?? '').toString().trim(),
      deliveryProofUrl: (map['deliveryProofUrl'] ?? map['delivery_proof_url'] ?? nested['deliveryProofUrl'] ?? '').toString().trim(),
      courierName: (map['courierName'] ?? map['courier_name'] ?? nested['courierName'] ?? '').toString().trim(),
      courierLat: () {
        final v = map['courierLiveLat'] ??
            nested['courierLiveLat'] ??
            map['courierLat'] ??
            map['courier_lat'] ??
            nested['courierLat'];
        return v is num ? v.toDouble() : double.tryParse('$v');
      }(),
      courierLng: () {
        final v = map['courierLiveLng'] ??
            nested['courierLiveLng'] ??
            map['courierLng'] ??
            map['courier_lng'] ??
            nested['courierLng'];
        return v is num ? v.toDouble() : double.tryParse('$v');
      }(),
      courierUpdatedAt: (map['courierLiveAt'] ??
              nested['courierLiveAt'] ??
              map['courierUpdatedAt'] ??
              map['courier_updated_at'] ??
              nested['courierUpdatedAt'] ??
              '')
          .toString(),
      customerLat: () {
        final v = map['customerLat'] ?? map['customer_lat'] ?? nested['customerLat'] ?? nested['lat'];
        return v is num ? v.toDouble() : double.tryParse('$v');
      }(),
      customerLng: () {
        final v = map['customerLng'] ?? map['customer_lng'] ?? nested['customerLng'] ?? nested['lng'];
        return v is num ? v.toDouble() : double.tryParse('$v');
      }(),
      trackingUrl: (map['trackingUrl'] ?? map['tracking_url'] ?? nested['trackingUrl'] ?? '').toString().trim(),
      voidReason: (map['voidReason'] ?? map['void_reason'] ?? nested['voidReason'] ?? '').toString().trim(),
      voucherCode: (map['voucherCode'] ?? map['voucher_code'] ?? nested['voucherCode'] ?? '').toString().trim(),
      discountRp: toI(
        map['voucherDiscountRp'] ??
            map['voucher_discount_rp'] ??
            nested['voucherDiscountRp'] ??
            map['discountRp'] ??
            map['discount_rp'] ??
            nested['discountRp'] ??
            0,
      ),
      statusUpdatedAt: (map['statusUpdatedAt'] ?? map['status_updated_at'] ?? '').toString(),
      branchId: (map['branchId'] ?? map['branch_id'] ?? nested['branchId'] ?? '').toString().trim(),
      dpAmount: toI(map['dpAmount'] ?? map['dp_amount'] ?? nested['dpAmount'] ?? 0),
      ojolProvider: (map['ojolProvider'] ?? nested['ojolProvider'] ?? '').toString().trim(),
      deliveryDate: (map['deliveryDate'] ?? map['firstDeliveryDate'] ?? nested['deliveryDate'] ?? '').toString().trim(),
      deliveryTime: (map['deliveryTime'] ?? map['firstDeliveryTime'] ?? nested['deliveryTime'] ?? '').toString().trim(),
      destinations: dests,
      rawParcelItems: parcelItems,
      customerConfirmedAt: (map['customerConfirmedAt'] ?? map['customer_confirmed_at'] ?? nested['customerConfirmedAt'] ?? '').toString().trim(),
      courierArrivedManualAt: (map['courierArrivedManualAt'] ?? map['courier_arrived_manual_at'] ?? nested['courierArrivedManualAt'] ?? '').toString().trim(),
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
    this.balanceAfter,
    this.createdAt = '',
  });

  final String id;
  final int delta;
  final String reason;
  final int? balanceAfter;
  final String createdAt;

  factory PointLedgerEntry.fromMap(Map<String, dynamic> map) {
    final rawDelta = map['deltaPoints'] ??
        map['delta_points'] ??
        map['delta'] ??
        map['points'] ??
        map['change'] ??
        0;
    final rawBal = map['balanceAfter'] ?? map['balance_after'];
    return PointLedgerEntry(
      id: (map['id'] ?? '').toString(),
      delta: rawDelta is num ? rawDelta.round() : int.tryParse('$rawDelta') ?? 0,
      reason: (map['note'] ?? map['reason'] ?? map['title'] ?? 'Transaksi Poin')
          .toString(),
      balanceAfter: rawBal is num ? rawBal.round() : int.tryParse('$rawBal'),
      createdAt: (map['createdAt'] ?? map['created_at'] ?? '').toString(),
    );
  }
}

/// Voucher milik Member (`nf_member_get_portal`) atau kode promo manual (`nf_promo_codes`).
class MemberVoucher {
  const MemberVoucher({
    required this.voucherCode,
    required this.title,
    required this.discountRp,
    this.id = '',
    this.status = 'active',
    this.minSpend = 0,
    this.expiresAt = '',
    this.rewardType = 'voucher_rp',
    this.source = 'member_voucher',
  });

  final String id;
  final String voucherCode;
  final String title;
  final int discountRp;
  final String status;
  final int minSpend;
  final String expiresAt;
  final String rewardType; // 'voucher_rp' | 'free_product'
  final String source; // 'member_voucher' | 'promo_code'

  bool get isActive => status.toLowerCase() == 'active';
  bool get isPromoCode => source == 'promo_code';
  bool get isFreeProduct => rewardType == 'free_product';

  factory MemberVoucher.fromMap(Map<String, dynamic> map) {
    final disc = map['discount_rp'] ?? map['discountRp'] ?? 0;
    final ms = map['min_spend'] ?? map['minSpend'] ?? 0;
    return MemberVoucher(
      id: (map['id'] ?? '').toString(),
      voucherCode: (map['voucher_code'] ?? map['voucherCode'] ?? '').toString(),
      title: (map['title'] ?? 'Voucher Belanja').toString(),
      discountRp: disc is num ? disc.round() : (double.tryParse('$disc')?.round() ?? 0),
      status: (map['status'] ?? 'active').toString(),
      minSpend: ms is num ? ms.round() : (double.tryParse('$ms')?.round() ?? 0),
      expiresAt: (map['expires_at'] ?? map['expiresAt'] ?? '').toString(),
      rewardType: (map['reward_type'] ?? map['rewardType'] ?? 'voucher_rp').toString(),
      source: (map['source'] ?? 'member_voucher').toString(),
    );
  }
}

/// Riwayat notifikasi dalam aplikasi (perubahan status pesanan, promo broadcast, & info toko).
class AppNotificationItem {
  const AppNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.type = 'order', // 'order' | 'promo' | 'info'
    this.refCode = '',
    this.read = false,
  });

  final String id;
  final String title;
  final String body;
  final String createdAt;
  final String type;
  final String refCode;
  final bool read;

  AppNotificationItem copyWith({bool? read}) => AppNotificationItem(
        id: id,
        title: title,
        body: body,
        createdAt: createdAt,
        type: type,
        refCode: refCode,
        read: read ?? this.read,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'body': body,
        'createdAt': createdAt,
        'type': type,
        'refCode': refCode,
        'read': read,
      };

  factory AppNotificationItem.fromMap(Map<String, dynamic> map) =>
      AppNotificationItem(
        id: (map['id'] ?? '').toString(),
        title: (map['title'] ?? '').toString(),
        body: (map['body'] ?? '').toString(),
        createdAt: (map['createdAt'] ?? '').toString(),
        type: (map['type'] ?? 'order').toString(),
        refCode: (map['refCode'] ?? '').toString(),
        read: map['read'] == true,
      );
}

/// Rating & ulasan buah per pesanan selesai (sinkron server bila RPC tersedia + tersimpan lokal).
class OrderReview {
  const OrderReview({
    required this.orderCode,
    required this.rating,
    this.tags = const [],
    this.comment = '',
    this.productNames = const [],
    this.reviewerName = 'Pelanggan',
    required this.createdAt,
  });

  final String orderCode;
  final int rating; // 1..5
  final List<String> tags;
  final String comment;
  final List<String> productNames;
  final String reviewerName;
  final String createdAt;

  Map<String, dynamic> toMap() => {
        'orderCode': orderCode,
        'rating': rating,
        'tags': tags,
        'comment': comment,
        'productNames': productNames,
        'reviewerName': reviewerName,
        'createdAt': createdAt,
      };

  factory OrderReview.fromMap(Map<String, dynamic> map) => OrderReview(
        orderCode: (map['orderCode'] ?? map['order_code'] ?? '').toString(),
        rating: (map['rating'] is num) ? (map['rating'] as num).round().clamp(1, 5) : 5,
        tags: (map['tags'] as List? ?? const []).map((e) => '$e').toList(),
        comment: (map['comment'] ?? '').toString(),
        productNames:
            (map['productNames'] as List? ?? const []).map((e) => '$e').toList(),
        reviewerName: (map['reviewerName'] ?? 'Pelanggan').toString(),
        createdAt: (map['createdAt'] ?? map['created_at'] ?? '').toString(),
      );
}
