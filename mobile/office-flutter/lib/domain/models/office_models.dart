import '../../core/config/office_config.dart';
import '../../core/utils/terbilang.dart';

/// Seluruh daftar 11 kode hak akses menu Office (1:1 dengan `web/office.html`).
const List<String> kAllOfficeMenuKeys = [
  'ringkasan',
  'kewajiban',
  'aset',
  'hrd',
  'absensi_foto',
  'jadwal_shift',
  'cuti_pinjaman',
  'pengumuman',
  'payroll',
  'karyawan',
  'export_excel',
];

const Map<String, List<String>> kDefaultOfficeMenuAccess = {
  'owner': kAllOfficeMenuKeys,
  'bendahara': ['ringkasan', 'kewajiban', 'aset', 'payroll', 'export_excel'],
  'hr': [
    'hrd',
    'absensi_foto',
    'jadwal_shift',
    'cuti_pinjaman',
    'pengumuman',
    'payroll',
    'karyawan',
    'export_excel',
  ],
};

/// Daftar lengkap 11 izin aksi rinci (granular) pada aplikasi NutriFresh POS.
const List<String> kAllPosPermissionKeys = [
  'kasir_on_phone',
  'edit_price',
  'manage_obral',
  'manage_products',
  'opening_stock',
  'stock_opname_waste',
  'void_return',
  'manual_discount_cart',
  'manage_crm',
  'manage_store_settings',
  'export_reports',
];

const Map<String, String> kPosPermissionLabels = {
  'kasir_on_phone': 'Tab Kasir & Shift di HP',
  'edit_price': 'Edit Harga Jual',
  'manage_obral': 'Promo Obral & Grade B',
  'manage_products': 'Kelola Master Produk',
  'opening_stock': 'Input Saldo Awal Stok',
  'stock_opname_waste': 'Stock Opname & Waste',
  'void_return': 'VOID Nota & Retur',
  'manual_discount_cart': 'Diskon Manual Kasir',
  'manage_crm': 'Kelola Member & Promo',
  'manage_store_settings': 'Pengaturan Toko & Broadcast',
  'export_reports': 'Ekspor Excel Laporan',
};

/// Izin aksi bawaan untuk kompatibilitas mundur bila data role lama belum memiliki field `permissions`.
/// Catatan: untuk Kasir & staf non-Owner, `kasir_on_phone` default MATI agar login HP tidak mengganggu PC/Tablet Kasir.
List<String> defaultPosPermissionsForRoleName(String roleName) {
  final low = roleName.toLowerCase();
  if (low.contains('owner') ||
      low.contains('pemilik') ||
      low.contains('kepala') ||
      low.contains('manager') ||
      low.contains('manajer') ||
      low.contains('supervisor') ||
      low.contains('admin toko')) {
    return List<String>.from(kAllPosPermissionKeys);
  }
  if (low.contains('kasir')) {
    return const ['stock_opname_waste', 'manual_discount_cart'];
  }
  if (low.contains('operasional') ||
      low.contains('lapak') ||
      low.contains('dapur') ||
      low.contains('gudang')) {
    return const ['stock_opname_waste'];
  }
  if (low.contains('bendahara') ||
      low.contains('keuangan') ||
      low.contains('hr') ||
      low.contains('sdm')) {
    return const ['export_reports'];
  }
  return const [];
}

/// 7 Jabatan POS bawaan (1:1 Web + matriks 11 izin aksi rinci POS Flutter).
const List<OfficeCustomRole> kDefaultPosRoles = [
  OfficeCustomRole(
    name: 'Kasir & Operasional',
    tabs: ['absensi', 'kasir', 'pesanan', 'stok', 'laporan', 'pengaturan'],
    permissions: ['stock_opname_waste', 'manual_discount_cart'],
  ),
  OfficeCustomRole(
    name: 'Kepala Toko',
    tabs: ['absensi', 'kasir', 'pesanan', 'stok', 'laporan', 'karyawan_absensi', 'member_promo', 'pengaturan'],
    permissions: kAllPosPermissionKeys,
  ),
  OfficeCustomRole(
    name: 'Operasional / Lapak Buah',
    tabs: ['absensi', 'stok'],
    permissions: ['stock_opname_waste'],
  ),
  OfficeCustomRole(
    name: 'Dapur Jus & Buah Potong',
    tabs: ['absensi', 'stok'],
    permissions: ['stock_opname_waste'],
  ),
  OfficeCustomRole(
    name: 'Kurir Pengantaran',
    tabs: ['absensi', 'pesanan'],
    permissions: [],
  ),
  OfficeCustomRole(
    name: 'Bendahara',
    tabs: ['absensi', 'laporan'],
    permissions: ['export_reports'],
  ),
  OfficeCustomRole(
    name: 'HR / Admin SDM',
    tabs: ['absensi', 'laporan'],
    permissions: ['export_reports'],
  ),
];

/// Peta teks role/jabatan karyawan -> daftar peran Office (`owner`, `bendahara`, `hr`).
List<String> resolveOfficeRolesFromText(String roleText, {bool isOwnerFlag = false}) {
  final out = <String>{};
  if (isOwnerFlag) out.add('owner');
  final low = roleText.toLowerCase();
  if (low.contains('owner') || low.contains('pemilik')) out.add('owner');
  if (low.contains('bendahara') || low.contains('keuangan') || low.contains('finance')) {
    out.add('bendahara');
  }
  if (RegExp(r'\bhr\b|\bhrd\b|sdm|personalia').hasMatch(low)) {
    out.add('hr');
  }
  return out.toList();
}

/// Model Cabang Toko NutriFresh.
class OfficeBranch {
  const OfficeBranch({
    required this.id,
    required this.name,
    this.address = '',
    this.waNumber = '',
  });

  final String id;
  final String name;
  final String address;
  final String waNumber;

  factory OfficeBranch.fromMap(Map<String, dynamic> m) => OfficeBranch(
        id: asStr(m['id'], OfficeConfig.defaultBranchId),
        name: asStr(m['name'], asStr(m['id'], 'Cabang Utama')),
        address: asStr(m['address']),
        waNumber: asStr(m['waNumber'], asStr(m['wa_number'])),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (address.isNotEmpty) 'address': address,
        if (waNumber.isNotEmpty) 'waNumber': waNumber,
      };

  Map<String, dynamic> toMap() => toJson();
}

class OfficeCustomRole {
  const OfficeCustomRole({
    required this.name,
    required this.tabs,
    this.permissions = const [],
  });
  final String name;
  final List<String> tabs;
  final List<String> permissions;

  factory OfficeCustomRole.fromMap(Map<String, dynamic> m) {
    final roleName = asStr(m['name'], 'Staf');
    final hasExplicitPerms = m.containsKey('permissions') && m['permissions'] is List;
    final parsedPerms = hasExplicitPerms
        ? asList(m['permissions'])
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : defaultPosPermissionsForRoleName(roleName);
    return OfficeCustomRole(
      name: roleName,
      tabs: asList(m['tabs']).map((e) => '$e').where((e) => e.isNotEmpty).toList(),
      permissions: parsedPerms,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'tabs': tabs,
        'permissions': permissions,
      };
  Map<String, dynamic> toMap() => toJson();
}

/// Profil akun Google yang sedang login ke NutriFresh Office.
class OfficeProfile {
  const OfficeProfile({
    required this.email,
    required this.name,
    required this.employeeId,
    required this.roleLabel,
    required this.verifiedRoles,
    required this.branch,
    required this.isOwner,
    this.ownerConfigured = true,
  });

  final String email;
  final String name;
  final String employeeId;
  final String roleLabel;
  final List<String> verifiedRoles; // subset of ['owner', 'bendahara', 'hr']
  final String branch;
  final bool isOwner;
  final bool ownerConfigured;

  bool get isAuthorizedForOffice => verifiedRoles.isNotEmpty;
  bool get hasBendahara => verifiedRoles.contains('bendahara');
  bool get hasHr => verifiedRoles.contains('hr');

  String get primaryRole {
    if (isOwner || verifiedRoles.contains('owner')) return 'owner';
    if (verifiedRoles.contains('bendahara')) return 'bendahara';
    if (verifiedRoles.contains('hr')) return 'hr';
    return 'none';
  }
}

/// Pengaturan Toko (`nf_settings/store_settings`).
class OfficeStoreSettings {
  const OfficeStoreSettings({
    this.storeName = 'NutriFresh Buah & Parsel',
    this.waNumber = '6281338082277',
    this.shopHours = '07:00 - 21:00 WIB',
    this.shopAddress = 'Jl. Rinjani, Perumahan Pertamina, Sidanegara, Cilacap Tengah',
    this.gmapsUrl = '',
    this.defaultDeliveryChannel = 'ojol',
    this.freeShippingMinOrder = 0,
    this.bankTransferInfo = '',
    this.storeLat = -7.7165,
    this.storeLng = 109.0155,
    this.storeRadiusMeters = 50,
    this.shift1Start = '07:00',
    this.shift1End = '14:30',
    this.shift2Start = '14:00',
    this.shift2End = '21:30',
    this.lateToleranceMinutes = 10,
    this.ownerEmail = '',
    this.googleMapsApiKey = '',
    this.tomtomApiKey = '',
    this.branches = const [
      OfficeBranch(id: 'cabang-1', name: 'Cabang 1 - Cilacap Tengah'),
    ],
    this.customRoles = kDefaultPosRoles,
    this.hasExplicitCustomRoles = false,
    this.rawData = const {},
  });

  final String storeName;
  final String waNumber;
  final String shopHours;
  final String shopAddress;
  final String gmapsUrl;
  final String defaultDeliveryChannel;
  final int freeShippingMinOrder;
  final String bankTransferInfo;
  final double storeLat;
  final double storeLng;
  final int storeRadiusMeters;
  final String shift1Start;
  final String shift1End;
  final String shift2Start;
  final String shift2End;
  final int lateToleranceMinutes;
  final String ownerEmail;
  final String googleMapsApiKey;
  final String tomtomApiKey;
  final List<OfficeBranch> branches;
  final List<OfficeCustomRole> customRoles;
  final bool hasExplicitCustomRoles;
  final Map<String, dynamic> rawData;

  /// Normalisasi kanal pengiriman resmi NutriFresh (`ojol` | `staff`).
  static String normalizeDeliveryChannel(String raw) {
    final s = raw.trim().toLowerCase();
    if (s == 'staff' || s == 'kurir_toko') return 'staff';
    return 'ojol';
  }

  factory OfficeStoreSettings.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : row;
    final rawBranches = asList(d['branches']);
    final parsedBranches = rawBranches
        .map((e) => OfficeBranch.fromMap(asMap(e)))
        .where((b) => b.id.isNotEmpty)
        .toList();
    final rawRoles = asList(d['customRoles']);
    final parsedRoles = rawRoles
        .map((e) => OfficeCustomRole.fromMap(asMap(e)))
        .where((r) => r.name.isNotEmpty)
        .toList();

    return OfficeStoreSettings(
      storeName: asStr(d['storeName'], 'NutriFresh Buah & Parsel'),
      waNumber: asStr(d['waNumber'], '6281338082277'),
      shopHours: asStr(d['shopHours'], asStr(d['openHours'], '07:00 - 21:00 WIB')),
      shopAddress: asStr(d['shopAddress'], asStr(d['storeAddress'])),
      gmapsUrl: asStr(d['gmapsUrl'], asStr(d['storeMapsUrl'])),
      defaultDeliveryChannel: normalizeDeliveryChannel(asStr(d['defaultDeliveryChannel'], 'ojol')),
      freeShippingMinOrder: asInt(d['freeShippingMinOrder']),
      bankTransferInfo: asStr(d['bankTransferInfo']),
      storeLat: asDouble(d['storeLat'], -7.7165),
      storeLng: asDouble(d['storeLng'], 109.0155),
      storeRadiusMeters: asInt(d['storeRadiusMeters'], 50),
      shift1Start: asStr(d['shift1Start'], '07:00'),
      shift1End: asStr(d['shift1End'], '14:30'),
      shift2Start: asStr(d['shift2Start'], '14:00'),
      shift2End: asStr(d['shift2End'], '21:30'),
      lateToleranceMinutes: asInt(d['lateToleranceMinutes'], 10),
      ownerEmail: asStr(d['ownerEmail']),
      googleMapsApiKey: asStr(d['googleMapsApiKey']),
      tomtomApiKey: asStr(d['tomtomApiKey']),
      branches: parsedBranches.isEmpty
          ? const [OfficeBranch(id: 'cabang-1', name: 'Cabang 1 - Cilacap Tengah')]
          : parsedBranches,
      customRoles: parsedRoles.isEmpty ? kDefaultPosRoles : parsedRoles,
      hasExplicitCustomRoles: parsedRoles.isNotEmpty,
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Konfigurasi Office (`nf_office_config/main_config`).
class OfficeConfigModel {
  const OfficeConfigModel({
    this.overtimeRate = 15000,
    this.lateDeductionRate = 10000,
    this.menuAccess = kDefaultOfficeMenuAccess,
    this.customRoles = kDefaultPosRoles,
    this.hasExplicitCustomRoles = false,
    this.rawData = const {},
  });

  final int overtimeRate;
  final int lateDeductionRate;
  final Map<String, List<String>> menuAccess;
  final List<OfficeCustomRole> customRoles;
  final bool hasExplicitCustomRoles;
  final Map<String, dynamic> rawData;

  static List<String> _migrateLegacyHrKeys(List<String> keys) {
    final set = keys.toSet();
    const splitHrKeys = ['absensi_foto', 'jadwal_shift', 'cuti_pinjaman', 'pengumuman'];
    if (set.contains('hrd') && !splitHrKeys.any(set.contains)) {
      set.addAll(splitHrKeys);
    }
    return set.toList();
  }

  factory OfficeConfigModel.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : row;
    final rawAccess = asMap(d['officeMenuAccess']);
    final bendaharaKeys = rawAccess['bendahara'] is List
        ? _migrateLegacyHrKeys(asList(rawAccess['bendahara']).map((e) => '$e').toList())
        : List<String>.from(kDefaultOfficeMenuAccess['bendahara']!);
    final hrKeys = rawAccess['hr'] is List
        ? _migrateLegacyHrKeys(asList(rawAccess['hr']).map((e) => '$e').toList())
        : List<String>.from(kDefaultOfficeMenuAccess['hr']!);
    final access = <String, List<String>>{
      'owner': List<String>.from(kAllOfficeMenuKeys),
      'bendahara': bendaharaKeys,
      'hr': hrKeys,
    };
    final rawRoles = asList(d['customRoles']);
    final roles = rawRoles
        .map((e) => OfficeCustomRole.fromMap(asMap(e)))
        .where((r) => r.name.isNotEmpty)
        .toList();

    return OfficeConfigModel(
      overtimeRate: asInt(d['overtimeRate'], 15000),
      lateDeductionRate: asInt(d['lateDeductionRate'], 10000),
      menuAccess: access,
      customRoles: roles.isEmpty ? kDefaultPosRoles : roles,
      hasExplicitCustomRoles: roles.isNotEmpty,
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Buku Kas Perusahaan (`nf_office_cashbook`).
class OfficeCashbookEntry {
  const OfficeCashbookEntry({
    required this.id,
    required this.branchId,
    required this.date,
    required this.kind,
    required this.category,
    required this.note,
    required this.amount,
    this.entryGroup = 'OPERASIONAL',
    this.status = 'active',
    this.voidReason = '',
    this.voidedBy = '',
    this.assetId = '',
    this.sourceType = '',
    this.updatedBy = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String date; // YYYY-MM-DD
  final String kind; // SETORAN_TOKO | BEBAN_PERUSAHAAN | PIUTANG_KARYAWAN | PELUNASAN_PIUTANG | KE_CADANGAN | DARI_CADANGAN
  final String category;
  final String note;
  final int amount;
  final String entryGroup; // OPERASIONAL | MODAL_OWNER | PRIVE_OWNER | CAPEX_ASET | PIUTANG_KARYAWAN | PELUNASAN_PIUTANG | PELUNASAN_HUTANG_SUPPLIER
  final String status; // active | voided
  final String voidReason;
  final String voidedBy;
  final String assetId;
  final String sourceType; // pos_shift | tempo_settlement | ''
  final String updatedBy;
  final Map<String, dynamic> rawData;

  bool get isVoided => status.toLowerCase() == 'voided' || status.toUpperCase() == 'VOID';
  bool get isFromPos => sourceType == 'pos_shift' || sourceType == 'tempo_settlement';
  bool get isPrive =>
      entryGroup == 'PRIVE_OWNER' ||
      category.toLowerCase().contains('prive') ||
      category.toLowerCase().contains('tarik untung');
  bool get isCapex => entryGroup == 'CAPEX_ASET';
  bool get isModalOwner => entryGroup == 'MODAL_OWNER';
  bool get isDebtSettlement =>
      entryGroup == 'PELUNASAN_PIUTANG' ||
      entryGroup == 'PELUNASAN_HUTANG_SUPPLIER' ||
      kind == 'PELUNASAN_PIUTANG';
  String get ym => wibYearMonthOf(date);

  bool get isInflowToMainCash =>
      kind == 'SETORAN_TOKO' || kind == 'PELUNASAN_PIUTANG' || kind == 'DARI_CADANGAN';

  /// Klasifikasi grup kas 1:1 dengan `classifyCashbookGroup(row)` di `web/office-classic.html:5706-5717`.
  static String inferEntryGroup({
    required String id,
    required String kind,
    required String category,
    String explicitGroup = '',
  }) {
    if (explicitGroup.trim().isNotEmpty) return explicitGroup.trim();
    if (kind == 'PIUTANG_KARYAWAN') return 'PIUTANG_KARYAWAN';
    if (kind == 'PELUNASAN_PIUTANG') return 'PELUNASAN_PIUTANG';
    final cat = category.toLowerCase();
    if (id.startsWith('ASTCB-') || cat.contains('pembelian aset')) return 'CAPEX_ASET';
    if (cat.contains('pelunasan tempo') || cat.contains('hutang supplier')) {
      return 'PELUNASAN_HUTANG_SUPPLIER';
    }
    if (cat.contains('pelunasan piutang') || cat.contains('cicilan pinjaman')) {
      return 'PELUNASAN_PIUTANG';
    }
    if (cat.contains('modal awal') || cat.contains('suntik owner') || cat.contains('modal owner')) {
      return 'MODAL_OWNER';
    }
    if (cat.contains('prive') || cat.contains('tarik untung')) return 'PRIVE_OWNER';
    return 'OPERASIONAL';
  }

  factory OfficeCashbookEntry.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    final id = asStr(row['id'], asStr(d['id']));
    final kind = asStr(row['kind'], asStr(d['kind'], 'BEBAN_PERUSAHAAN'));
    final cat = asStr(row['category'], asStr(d['category']));
    final rawGrp = asStr(d['entryGroup'], asStr(d['entry_group']));
    final inferredGrp = inferEntryGroup(
      id: id,
      kind: kind,
      category: cat,
      explicitGroup: rawGrp,
    );
    return OfficeCashbookEntry(
      id: id,
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      date: asStr(row['entry_date'], asStr(d['date'], todayStrWib())),
      kind: kind,
      category: cat,
      note: asStr(row['note'], asStr(d['note'])),
      amount: asInt(row['amount'], asInt(d['amount'])),
      entryGroup: inferredGrp,
      status: asStr(d['status'], 'active'),
      voidReason: asStr(d['voidReason'], asStr(d['void_reason'])),
      voidedBy: asStr(d['voidedBy'], asStr(d['voided_by'])),
      assetId: asStr(d['assetId'], asStr(d['asset_id'])),
      sourceType: asStr(d['sourceType'], asStr(d['source_type'])),
      updatedBy: asStr(d['updatedBy'], asStr(d['updated_by'])),
      rawData: Map<String, dynamic>.from(d),
    );
  }

  Map<String, dynamic> toDataJson() => {
        ...rawData,
        'id': id,
        'branchId': branchId,
        'date': date,
        'kind': kind,
        'category': category,
        'note': note,
        'amount': amount,
        'entryGroup': entryGroup,
        'status': status,
        if (voidReason.isNotEmpty) 'voidReason': voidReason,
        if (voidedBy.isNotEmpty) 'voidedBy': voidedBy,
        if (assetId.isNotEmpty) 'assetId': assetId,
        if (sourceType.isNotEmpty) 'sourceType': sourceType,
        if (updatedBy.isNotEmpty) 'updatedBy': updatedBy,
      };
}

/// Agregasi saldo kas perusahaan dari RPC `nf_get_office_cash_summary` atau fallback lokal.
class OfficeCashSummary {
  const OfficeCashSummary({
    this.mainCash = 0,
    this.reserveCash = 0,
    this.employeeReceivable = 0,
    this.totalActiveRows = 0,
    this.fromServer = false,
    this.branchFilter = 'ALL',
  });

  final int mainCash;
  final int reserveCash;
  final int employeeReceivable;
  final int totalActiveRows;
  final bool fromServer;
  final String branchFilter;

  int get totalCash => mainCash + reserveCash;
}

/// Entri Hutang Supplier / Piutang Mitra / Piutang Pelanggan (`nf_office_debts`).
class OfficeDebt {
  const OfficeDebt({
    required this.id,
    required this.branchId,
    required this.debtType,
    required this.party,
    required this.dueDate,
    required this.amount,
    required this.status,
    this.note = '',
    this.sourceType = '',
    this.sourceRef = '',
    this.voidReason = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String debtType; // HUTANG_SUPPLIER | PIUTANG_TAGIHAN | PIUTANG_PELANGGAN
  final String party;
  final String dueDate;
  final int amount;
  final String status; // Belum Lunas | Lunas | VOID
  final String note;
  final String sourceType; // pos_purchase | ''
  final String sourceRef; // purchaseId POS
  final String voidReason;
  final Map<String, dynamic> rawData;

  bool get isReceivable =>
      debtType == 'PIUTANG_TAGIHAN' || debtType == 'PIUTANG_PELANGGAN';
  bool get isPayable => debtType == 'HUTANG_SUPPLIER';
  bool get isVoided => status.toLowerCase() == 'voided' || status.toUpperCase() == 'VOID';
  bool get isPaid => status.toLowerCase() == 'lunas';
  bool get isUnpaidActive => !isVoided && !isPaid;
  bool get isFromPosPurchase => sourceType == 'pos_purchase' && sourceRef.isNotEmpty;

  factory OfficeDebt.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeDebt(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      debtType: asStr(row['debt_type'], asStr(d['type'], 'HUTANG_SUPPLIER')),
      party: asStr(row['party'], asStr(d['party'])),
      dueDate: asStr(row['due_date'], asStr(d['dueDate'])),
      amount: asInt(row['amount'], asInt(d['amount'])),
      status: asStr(row['status'], asStr(d['status'], 'Belum Lunas')),
      note: asStr(row['note'], asStr(d['note'])),
      sourceType: asStr(d['sourceType'], asStr(d['source_type'])),
      sourceRef: asStr(d['sourceRef'], asStr(d['source_ref'])),
      voidReason: asStr(d['voidReason'], asStr(d['void_reason'])),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Hasil kalkulasi penyusutan garis lurus 1 aset pada bulan `ym`.
class OfficeAssetDep {
  const OfficeAssetDep({
    required this.monthly,
    required this.accumulated,
    required this.bookValue,
    required this.activeMonths,
    required this.lifeMonths,
  });

  final int monthly;
  final int accumulated;
  final int bookValue;
  final int activeMonths;
  final int lifeMonths;

  double get progressRatio => lifeMonths > 0 ? (activeMonths / lifeMonths).clamp(0.0, 1.0) : 0.0;
}

/// Entri Aset & Penyusutan (`nf_office_assets`).
class OfficeAsset {
  const OfficeAsset({
    required this.id,
    required this.branchId,
    required this.name,
    required this.purchaseDate,
    required this.lifeMonths,
    required this.cost,
    this.salvage = 0,
    this.status = 'active',
    this.voidReason = '',
    this.cashbookId = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String name;
  final String purchaseDate; // YYYY-MM-DD
  final int lifeMonths;
  final int cost;
  final int salvage;
  final String status;
  final String voidReason;
  final String cashbookId;
  final Map<String, dynamic> rawData;

  bool get isVoided => status.toLowerCase() == 'voided' || status.toUpperCase() == 'VOID';

  /// Rumus penyusutan garis lurus 1:1 dengan `calcAssetDepreciationForMonth(asset, ym)` di `web/office.html`.
  OfficeAssetDep calcDepreciationForMonth(String ym) {
    final safeLife = lifeMonths < 1 ? 1 : lifeMonths;
    final safeSalvage = salvage > cost ? cost : (salvage < 0 ? 0 : salvage);
    final depreciable = (cost - safeSalvage).clamp(0, cost);
    final monthlyDep = (depreciable / safeLife).round();

    final startYm = purchaseDate.length >= 7 ? purchaseDate.substring(0, 7) : ym;
    if (ym.compareTo(startYm) < 0) {
      return OfficeAssetDep(
        monthly: 0,
        accumulated: 0,
        bookValue: cost > safeSalvage ? cost : safeSalvage,
        activeMonths: 0,
        lifeMonths: safeLife,
      );
    }

    final cp = ym.split('-');
    final sp = startYm.split('-');
    final cy = cp.isNotEmpty ? int.tryParse(cp[0]) ?? 2026 : 2026;
    final cm = cp.length >= 2 ? int.tryParse(cp[1]) ?? 1 : 1;
    final sy = sp.isNotEmpty ? int.tryParse(sp[0]) ?? cy : cy;
    final sm = sp.length >= 2 ? int.tryParse(sp[1]) ?? cm : cm;

    final rawPassed = (cy - sy) * 12 + (cm - sm) + 1;
    final monthsPassed = rawPassed < 1 ? 1 : rawPassed;
    final activeMonths = monthsPassed > safeLife ? safeLife : monthsPassed;
    final accum = (activeMonths * monthlyDep).clamp(0, depreciable);
    final bookVal = (cost - accum).clamp(safeSalvage, cost);
    final monthlyThis = monthsPassed <= safeLife ? monthlyDep : 0;

    return OfficeAssetDep(
      monthly: monthlyThis,
      accumulated: accum,
      bookValue: bookVal,
      activeMonths: activeMonths,
      lifeMonths: safeLife,
    );
  }

  factory OfficeAsset.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeAsset(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      name: asStr(row['name'], asStr(d['name'])),
      purchaseDate: asStr(row['purchase_date'], asStr(d['purchaseDate'], todayStrWib())),
      lifeMonths: asInt(row['life_months'], asInt(d['lifeMonths'], 36)),
      cost: asInt(row['cost'], asInt(d['cost'])),
      salvage: asInt(row['salvage'], asInt(d['salvage'])),
      status: asStr(d['status'], 'active'),
      voidReason: asStr(d['voidReason'], asStr(d['void_reason'])),
      cashbookId: asStr(d['cashbookId'], asStr(d['cashbook_id'])),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Pengajuan HR (`nf_office_hr_requests`).
class OfficeHrRequest {
  const OfficeHrRequest({
    required this.id,
    required this.branchId,
    required this.empName,
    required this.reqType,
    required this.reqDate,
    required this.status,
    this.hours = 0,
    this.cashAmount = 0,
    this.note = '',
    this.disbursementStatus = '',
    this.disbursedBy = '',
    this.transferRef = '',
    this.employeeId = '',
    this.days = 1,
    this.swapWithEmpId = '',
    this.swapWithEmpName = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String empName;
  final String reqType; // Cuti | Izin | Sakit | Lembur | Kasbon | Tukar Shift
  final String reqDate;
  final String status; // Menunggu | Disetujui | Ditolak
  final double hours;
  final int cashAmount;
  final String note;
  final String disbursementStatus; // '' | Menunggu Transfer | Sudah Ditransfer
  final String disbursedBy;
  final String transferRef;
  final String employeeId;
  final int days;
  final String swapWithEmpId;
  final String swapWithEmpName;
  final Map<String, dynamic> rawData;

  bool get isPending => status == 'Menunggu';
  bool get isApproved => status == 'Disetujui';
  bool get isRejected => status == 'Ditolak';
  bool get isPendingKasbonDisbursement =>
      reqType == 'Kasbon' && isApproved && disbursementStatus != 'Sudah Ditransfer' && cashAmount > 0;
  String get ym => wibYearMonthOf(reqDate);
  String get durationLabel {
    final raw = asStr(rawData['durationLabel']);
    if (raw.isNotEmpty) return raw;
    if (reqType == 'Lembur') {
      final h = hours == hours.roundToDouble() ? '${hours.toInt()}' : hours.toStringAsFixed(1);
      return '$h Jam';
    }
    if (reqType == 'Kasbon') return formatRupiah(cashAmount);
    if (reqType == 'Tukar Shift') return swapWithEmpName.isNotEmpty ? 'Tukar dgn $swapWithEmpName' : '1 Hari';
    return '$days Hari';
  }
  double get requestedHours => asDouble(rawData['requestedHours']);
  String get approvedBy => asStr(rawData['approvedBy']);
  String get approvedByRole => asStr(rawData['approvedByRole']);
  String get branch => asStr(rawData['branch']);

  factory OfficeHrRequest.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    var parsedDays = d['days'] != null ? asInt(d['days'], 0) : 0;
    if (parsedDays <= 0) {
      final dl = asStr(d['durationLabel']);
      final m = RegExp(r'(\d+)\s*(?:hari|hr)\b', caseSensitive: false).firstMatch(dl);
      if (m != null) parsedDays = int.tryParse(m.group(1)!) ?? 1;
    }
    if (parsedDays <= 0) parsedDays = 1;
    return OfficeHrRequest(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      empName: asStr(row['emp_name'], asStr(d['empName'])),
      reqType: asStr(row['req_type'], asStr(d['type'])),
      reqDate: asStr(row['req_date'], asStr(d['date'])),
      status: asStr(row['status'], asStr(d['status'], 'Menunggu')),
      hours: asDouble(row['hours'], asDouble(d['hours'])),
      cashAmount: asInt(row['cash_amount'], asInt(d['cashAmount'])),
      note: asStr(row['note'], asStr(d['note'])),
      disbursementStatus: asStr(row['disbursement_status'], asStr(d['disbursementStatus'])),
      disbursedBy: asStr(row['disbursed_by'], asStr(d['disbursedBy'])),
      transferRef: asStr(row['transfer_ref'], asStr(d['transferRef'])),
      employeeId: asStr(d['employeeId'], asStr(d['employee_id'])),
      days: parsedDays,
      swapWithEmpId: asStr(d['swapWithEmpId']),
      swapWithEmpName: asStr(d['swapWithEmpName']),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Payroll Bulanan (`nf_office_payroll`).
class OfficePayrollEntry {
  const OfficePayrollEntry({
    required this.id,
    required this.branchId,
    required this.ym,
    required this.empName,
    this.baseSalary = 1500000,
    this.allowance = 0,
    this.isPaid = false,
    this.paymentStatus = 'Draft',
    this.submittedBy = '',
    this.paidBy = '',
    this.transferRef = '',
    this.netPay = 0,
    this.kasbonDeducted = 0,
    this.employeeId = '',
    this.rawData = const {},
  });

  final String id; // {ym}::{empName}
  final String branchId;
  final String ym;
  final String empName;
  final int baseSalary;
  final int allowance;
  final bool isPaid;
  final String paymentStatus; // Draft | Diajukan | Dibayar
  final String submittedBy;
  final String paidBy;
  final String transferRef;
  final int netPay;
  final int kasbonDeducted;
  final String employeeId;
  final Map<String, dynamic> rawData;

  bool get isPendingBendahara => !isPaid && paymentStatus == 'Diajukan';

  factory OfficePayrollEntry.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficePayrollEntry(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      ym: asStr(row['ym'], asStr(d['ym'])),
      empName: asStr(row['emp_name'], asStr(d['empName'])),
      baseSalary: asInt(row['base_salary'], asInt(d['baseSalary'], asInt(d['base'], 1500000))),
      allowance: asInt(row['allowance'], asInt(d['allowance'])),
      isPaid: asBool(row['is_paid'], asBool(d['isPaid'])),
      paymentStatus: asStr(row['payment_status'], asStr(d['paymentStatus'], 'Draft')),
      submittedBy: asStr(row['submitted_by'], asStr(d['submittedBy'])),
      paidBy: asStr(row['paid_by'], asStr(d['paidBy'])),
      transferRef: asStr(row['transfer_ref'], asStr(d['transferRef'])),
      netPay: asInt(d['netPay']),
      kasbonDeducted: asInt(d['kasbonDeducted']),
      employeeId: asStr(d['employeeId']),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Master Karyawan (`nf_employees`).
class OfficeEmployee {
  const OfficeEmployee({
    required this.id,
    required this.branchId,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.branch,
    required this.status,
    this.roles = const [],
    this.employmentType = 'tetap',
    this.joinDate = '',
    this.address = '',
    this.emergencyContact = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String name;
  final String email;
  final String phone;
  final String role;
  final String branch;
  final String status; // Aktif | Non-Aktif
  final List<String> roles;
  final String employmentType; // tetap | magang
  final String joinDate;
  final String address;
  final String emergencyContact;
  final Map<String, dynamic> rawData;

  bool get isActive => status.trim().toLowerCase() != 'non-aktif';
  bool get isDeviceAccount =>
      name.toLowerCase().contains('perangkat kasir') || email.toLowerCase().startsWith('kasir.');
  bool get isIntern =>
      employmentType.toLowerCase() == 'magang' ||
      role.toLowerCase().contains('magang') ||
      role.toLowerCase().contains('pkl');

  factory OfficeEmployee.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    final roleStr = asStr(row['role'], asStr(d['role']));
    final rolesList = asList(d['roles']).map((e) => '$e').where((e) => e.isNotEmpty).toList();
    return OfficeEmployee(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      name: asStr(row['name'], asStr(d['name'])),
      email: asStr(row['email'], asStr(d['email'])).toLowerCase(),
      phone: asStr(row['phone'], asStr(d['phone'])),
      role: roleStr,
      branch: asStr(row['branch'], asStr(d['branch'], 'Cabang 1')),
      status: asStr(row['status'], asStr(d['status'], 'Aktif')),
      roles: rolesList.isNotEmpty
          ? rolesList
          : roleStr.split(RegExp(r'[,;|]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
      employmentType: asStr(d['employmentType'], 'tetap'),
      joinDate: asStr(d['joinDate']),
      address: asStr(d['address']),
      emergencyContact: asStr(d['emergencyContact']),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Pinjaman Karyawan (`nf_hr_loans`).
class OfficeLoan {
  const OfficeLoan({
    required this.id,
    required this.branchId,
    required this.employeeId,
    required this.employeeName,
    required this.loanDate,
    required this.totalAmount,
    required this.paidAmount,
    required this.monthlyInstallment,
    required this.status,
    this.note = '',
    this.disbursedBy = '',
    this.transferRef = '',
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String employeeId;
  final String employeeName;
  final String loanDate;
  final int totalAmount;
  final int paidAmount;
  final int monthlyInstallment;
  final String status; // Menunggu Pencairan | Aktif | Lunas
  final String note;
  final String disbursedBy;
  final String transferRef;
  final Map<String, dynamic> rawData;

  int get remaining => (totalAmount - paidAmount).clamp(0, totalAmount);
  bool get isPendingDisbursement => status == 'Menunggu Pencairan';

  factory OfficeLoan.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeLoan(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      employeeId: asStr(row['employee_id'], asStr(d['employeeId'])),
      employeeName: asStr(row['employee_name'], asStr(d['employeeName'])),
      loanDate: asStr(row['loan_date'], asStr(d['loanDate'], asStr(d['date'], todayStrWib()))),
      totalAmount: asInt(row['total_amount'], asInt(d['totalAmount'])),
      paidAmount: asInt(row['paid_amount'], asInt(d['paidAmount'])),
      monthlyInstallment: asInt(row['monthly_installment'], asInt(d['monthlyInstallment'])),
      status: asStr(row['status'], asStr(d['status'], 'Menunggu Pencairan')),
      note: asStr(row['note'], asStr(d['note'])),
      disbursedBy: asStr(row['disbursed_by'], asStr(d['disbursedBy'])),
      transferRef: asStr(row['transfer_ref'], asStr(d['transferRef'])),
      rawData: Map<String, dynamic>.from(d),
    );
  }
}

/// Entri Absensi (`nf_attendance`) — dipakai di HR & Payroll.
class OfficeAttendance {
  const OfficeAttendance({
    required this.id,
    required this.branchId,
    required this.dateStr,
    required this.employeeId,
    required this.employeeName,
    required this.shiftName,
    required this.clockInTime,
    required this.clockOutTime,
    required this.status,
    this.photoInUrl = '',
    this.photoOutUrl = '',
    this.durationText = '',
    this.distanceMeters,
    this.note = '',
  });

  final String id;
  final String branchId;
  final String dateStr;
  final String employeeId;
  final String employeeName;
  final String shiftName;
  final String clockInTime;
  final String clockOutTime;
  final String status;
  final String photoInUrl;
  final String photoOutUrl;
  final String durationText;
  final int? distanceMeters;
  final String note;

  bool get isLate => status.toLowerCase().contains('terlambat');
  String get distanceLabel => distanceMeters == null ? '- m' : '$distanceMeters m';
  String get ym => wibYearMonthOf(dateStr.isNotEmpty ? dateStr : clockInTime);

  factory OfficeAttendance.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    final rawDist = d['distanceMeters'] ?? row['distance_meters'];
    return OfficeAttendance(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      dateStr: asStr(row['date_str'], asStr(d['dateStr'])),
      employeeId: asStr(row['employee_id'], asStr(d['employeeId'])),
      employeeName: asStr(row['employee_name'], asStr(d['employeeName'])),
      shiftName: asStr(row['shift_name'], asStr(d['shiftName'])),
      clockInTime: asStr(row['clock_in_time'], asStr(d['clockInTime'])),
      clockOutTime: asStr(row['clock_out_time'], asStr(d['clockOutTime'])),
      status: asStr(row['status'], asStr(d['status'], 'Hadir')),
      photoInUrl: asStr(row['photo_in_url'], asStr(d['photoInUrl'])),
      photoOutUrl: asStr(row['photo_out_url'], asStr(d['photoOutUrl'])),
      durationText: asStr(d['durationText']),
      distanceMeters: rawDist == null ? null : asInt(rawDist),
      note: asStr(d['note']),
    );
  }
}

/// Entri Jadwal Shift (`nf_hr_schedules`).
class OfficeSchedule {
  const OfficeSchedule({
    required this.id,
    required this.branchId,
    required this.schedDate,
    required this.employeeId,
    required this.employeeName,
    required this.shiftName,
    this.note = '',
  });

  final String id;
  final String branchId;
  final String schedDate;
  final String employeeId;
  final String employeeName;
  final String shiftName;
  final String note;

  factory OfficeSchedule.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeSchedule(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      schedDate: asStr(row['sched_date'], asStr(d['schedDate'], asStr(d['date']))),
      employeeId: asStr(row['employee_id'], asStr(d['employeeId'])),
      employeeName: asStr(row['employee_name'], asStr(d['employeeName'])),
      shiftName: asStr(row['shift_name'], asStr(d['shiftName'])),
      note: asStr(row['note'], asStr(d['note'])),
    );
  }
}

/// Entri Pengumuman Tim (`nf_hr_announcements`).
class OfficeAnnouncement {
  const OfficeAnnouncement({
    required this.id,
    this.branchId = OfficeConfig.defaultBranchId,
    required this.title,
    required this.body,
    required this.priority,
    required this.active,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String branchId;
  final String title;
  final String body;
  final String priority; // info | urgent
  final bool active;
  final String createdBy;
  final String createdAt;

  factory OfficeAnnouncement.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeAnnouncement(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      title: asStr(row['title'], asStr(d['title'])),
      body: asStr(row['body'], asStr(d['body'])),
      priority: asStr(row['priority'], asStr(d['priority'], 'info')),
      active: asBool(row['active'], asBool(d['active'], true)),
      createdBy: asStr(row['created_by'], asStr(d['createdBy'])),
      createdAt: asStr(row['created_at'], asStr(d['createdAt'])),
    );
  }
}

/// Entri Jatah Cuti (`nf_hr_leave_quotas`) & Dzikir (`nf_hr_dzikir`).
class OfficeLeaveQuota {
  const OfficeLeaveQuota({
    required this.id,
    required this.year,
    required this.employeeId,
    required this.employeeName,
    required this.annualQuota,
    required this.usedDays,
  });

  final String id;
  final int year;
  final String employeeId;
  final String employeeName;
  final int annualQuota;
  final int usedDays;

  factory OfficeLeaveQuota.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeLeaveQuota(
      id: asStr(row['id'], asStr(d['id'])),
      year: asInt(row['year'], asInt(d['year'], nowWib().year)),
      employeeId: asStr(row['employee_id'], asStr(d['employeeId'])),
      employeeName: asStr(row['employee_name'], asStr(d['employeeName'])),
      annualQuota: asInt(row['annual_quota'], asInt(d['annualQuota'], 12)),
      usedDays: asInt(row['used_days'], asInt(d['usedDays'])),
    );
  }
}

class OfficeDzikir {
  const OfficeDzikir({
    required this.id,
    required this.dateStr,
    required this.employeeId,
    required this.employeeName,
    this.pagiAt = '',
    this.petangAt = '',
  });

  final String id;
  final String dateStr;
  final String employeeId;
  final String employeeName;
  final String pagiAt;
  final String petangAt;

  factory OfficeDzikir.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficeDzikir(
      id: asStr(row['id'], asStr(d['id'])),
      dateStr: asStr(row['date_str'], asStr(d['dateStr'])),
      employeeId: asStr(row['employee_id'], asStr(d['employeeId'])),
      employeeName: asStr(row['employee_name'], asStr(d['employeeName'])),
      pagiAt: asStr(row['pagi_at'], asStr(d['pagiAt'])),
      petangAt: asStr(row['petang_at'], asStr(d['petangAt'])),
    );
  }
}

// =========================================================================
// LIVE POS FEED MODELS (dibaca Office untuk Laba Rugi, Neraca & Nutri Durian)
// =========================================================================

class OfficePosTxItem {
  const OfficePosTxItem({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.qty,
    required this.price,
    required this.subtotal,
    required this.totalLineCost,
    this.isCustomPrice = false,
    this.itemDiscount = 0,
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final double qty;
  final int price;
  final int subtotal;
  final int totalLineCost;
  final bool isCustomPrice;
  final int itemDiscount;

  bool get isDurian => isDurianText(name, category);

  factory OfficePosTxItem.fromMap(Map<String, dynamic> m) {
    final qty = asDouble(m['qty'], 1);
    final unit = asStr(m['unit'], 'Pcs');
    final cost = asDouble(m['cost']);
    final fallbackCost = ((qty / unitDivisor(unit)) * cost).round();
    return OfficePosTxItem(
      id: asStr(m['id'], asStr(m['productId'])),
      name: asStr(m['name']),
      category: asStr(m['category']),
      unit: unit,
      qty: qty,
      price: asInt(m['price']),
      subtotal: asInt(m['subtotal']),
      totalLineCost: asInt(m['totalLineCost'], asInt(m['total_line_cost'], fallbackCost)),
      isCustomPrice: asBool(m['isCustomPrice'], asBool(m['customPrice'])),
      itemDiscount: asInt(m['itemDiscount'], asInt(m['discount'])),
    );
  }
}

class OfficePosTx {
  const OfficePosTx({
    required this.id,
    required this.branchId,
    required this.dateStr,
    required this.cashier,
    required this.paymentMethod,
    required this.customerName,
    required this.total,
    required this.totalCost,
    required this.platformFee,
    required this.status,
    required this.items,
    this.buyerMode = 'Umum',
    this.splitCash = 0,
    this.splitQris = 0,
    this.splitTransfer = 0,
    this.piutangStatus = '',
    this.piutangPaidMethod = '',
  });

  final String id;
  final String branchId;
  final String dateStr;
  final String cashier;
  final String paymentMethod;
  final String customerName;
  final int total;
  final int totalCost;
  final int platformFee;
  final String status;
  final List<OfficePosTxItem> items;
  final String buyerMode;
  final int splitCash;
  final int splitQris;
  final int splitTransfer;
  final String piutangStatus;
  final String piutangPaidMethod;

  bool get isCancelled => status.toLowerCase() == 'cancelled' || status.toLowerCase() == 'voided';
  String get ym => wibYearMonthOf(dateStr);

  factory OfficePosTx.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    final itemsList = asList(d['items'])
        .map((e) => OfficePosTxItem.fromMap(asMap(e)))
        .toList();
    final split = asMap(d['splitPayments']);
    final sumItemCost = itemsList.fold<int>(0, (s, it) => s + it.totalLineCost);
    return OfficePosTx(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      dateStr: asStr(row['tx_date'], asStr(d['date'])),
      cashier: asStr(row['cashier'], asStr(d['cashier'])),
      paymentMethod: asStr(row['payment_method'], asStr(d['paymentMethod'], 'Tunai')),
      customerName: asStr(row['customer_name'], asStr(d['customerName'], 'Pelanggan Umum')),
      total: asInt(row['total'], asInt(d['total'])),
      totalCost: asInt(d['totalCost'], asInt(d['total_cost'], sumItemCost)),
      platformFee: asInt(d['platformFee'], asInt(d['platform_fee'])),
      status: asStr(row['status'], asStr(d['status'], 'success')),
      items: itemsList,
      buyerMode: asStr(d['buyerMode'], asStr(d['buyerType'], 'Umum')),
      splitCash: asInt(split['cash']),
      splitQris: asInt(split['qris']),
      splitTransfer: asInt(split['transfer']),
      piutangStatus: asStr(d['piutangStatus']),
      piutangPaidMethod: asStr(d['piutangPaidMethod']),
    );
  }
}

class OfficePosWaste {
  const OfficePosWaste({
    required this.id,
    required this.branchId,
    required this.dateStr,
    required this.productName,
    required this.totalLoss,
    required this.status,
    required this.actionType,
    required this.logCategory,
  });

  final String id;
  final String branchId;
  final String dateStr;
  final String productName;
  final int totalLoss;
  final String status;
  final String actionType;
  final String logCategory;

  bool get isVoided => status.toLowerCase() == 'voided' || status.toLowerCase() == 'cancelled';

  /// Sesuai `web/office.html`: kecualikan produksi Dapur Jus, Rakit Parsel, Buah Potong, Promo, & Prive Owner!
  bool get isTrueWaste {
    if (isVoided) return false;
    final catLow = logCategory.toLowerCase();
    if (catLow == 'prive_owner' || catLow == 'kitchen_production') return false;
    final actLow = actionType.toLowerCase();
    if (actLow.contains('dapur jus') ||
        actLow.contains('produksi jus') ||
        actLow.contains('produksi buah potong') ||
        actLow.contains('rakit parsel') ||
        actLow.contains('promo') ||
        actLow.contains('prive')) {
      return false;
    }
    return true;
  }

  String get ym => wibYearMonthOf(dateStr);

  factory OfficePosWaste.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficePosWaste(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      dateStr: asStr(row['waste_date'], asStr(d['date'])),
      productName: asStr(row['product_name'], asStr(d['productName'])),
      totalLoss: asInt(row['loss_cost'], asInt(d['totalLoss'], asInt(d['lossCost']))),
      status: asStr(d['status'], 'active'),
      actionType: asStr(d['actionType'], asStr(d['reason'])),
      logCategory: asStr(d['logCategory']),
    );
  }
}

class OfficePosExpense {
  const OfficePosExpense({
    required this.id,
    required this.branchId,
    required this.dateStr,
    required this.description,
    required this.amount,
    required this.category,
    required this.status,
  });

  final String id;
  final String branchId;
  final String dateStr;
  final String description;
  final int amount;
  final String category;
  final String status;

  bool get isVoided => status.toLowerCase() == 'voided' || status.toLowerCase() == 'cancelled';

  /// Anti double-count: kecualikan `prive` dan `kulakan_cash` dari beban operasional POS!
  bool get isOperatingExpense {
    if (isVoided) return false;
    final c = category.toLowerCase();
    return c != 'prive' && c != 'kulakan_cash';
  }

  String get ym => wibYearMonthOf(dateStr);

  factory OfficePosExpense.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficePosExpense(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      dateStr: asStr(row['expense_date'], asStr(d['date'])),
      description: asStr(row['description'], asStr(d['description'])),
      amount: asInt(row['amount'], asInt(d['amount'])),
      category: asStr(d['category'], 'operasional'),
      status: asStr(d['status'], 'active'),
    );
  }
}

class OfficePosProduct {
  const OfficePosProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.price,
    required this.cost,
    required this.stock,
    required this.active,
    this.lowStockRequested = false,
    this.lowStockNote = '',
  });

  final String id;
  final String name;
  final String category;
  final String unit;
  final int price;
  final int cost;
  final double stock;
  final bool active;
  final bool lowStockRequested;
  final String lowStockNote;

  factory OfficePosProduct.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    return OfficePosProduct(
      id: asStr(row['id'], asStr(d['id'])),
      name: asStr(row['name'], asStr(d['name'])),
      category: asStr(row['category'], asStr(d['category'])),
      unit: asStr(row['unit'], asStr(d['unit'], 'Gram')),
      price: asInt(row['price'], asInt(d['price'])),
      cost: asInt(row['cost'], asInt(d['cost'])),
      stock: asDouble(row['stock'], asDouble(d['stock'])),
      active: asBool(row['active'], asBool(d['active'], true)),
      lowStockRequested: asBool(d['lowStockRequested']),
      lowStockNote: asStr(d['lowStockNote']),
    );
  }
}

class OfficeBranchStock {
  const OfficeBranchStock({
    required this.branchId,
    required this.productId,
    required this.stock,
    required this.cost,
    required this.active,
  });

  final String branchId;
  final String productId;
  final double stock;
  final int cost;
  final bool active;

  factory OfficeBranchStock.fromRow(Map<String, dynamic> row) => OfficeBranchStock(
        branchId: asStr(row['branch_id'], OfficeConfig.defaultBranchId),
        productId: asStr(row['product_id']),
        stock: asDouble(row['stock']),
        cost: asInt(row['cost']),
        active: asBool(row['active'], true),
      );
}

class OfficeStockTransfer {
  const OfficeStockTransfer({
    required this.id,
    required this.transferCode,
    required this.fromBranchId,
    required this.toBranchId,
    required this.status,
    required this.totalCostValue,
  });

  final String id;
  final String transferCode;
  final String fromBranchId;
  final String toBranchId;
  final String status; // requested | in_transit | received | cancelled
  final int totalCostValue;

  bool get isPending => status == 'in_transit' || status == 'requested';

  factory OfficeStockTransfer.fromRow(Map<String, dynamic> row) => OfficeStockTransfer(
        id: asStr(row['id']),
        transferCode: asStr(row['transfer_code']),
        fromBranchId: asStr(row['from_branch_id']),
        toBranchId: asStr(row['to_branch_id']),
        status: asStr(row['status']),
        totalCostValue: asInt(row['total_cost_value']),
      );
}

// =========================================================================
// COMPUTED SUMMARIES (DURIAN RECAP, MONTHLY FINANCIALS & BENDAHARA QUEUE)
// =========================================================================

class OfficeDurianItemRecap {
  const OfficeDurianItemRecap({
    required this.name,
    required this.unit,
    required this.qty,
    required this.omset,
    required this.cost,
    this.fee = 0,
  });

  final String name;
  final String unit;
  final double qty;
  final int omset;
  final int cost;
  final int fee;

  int get profit => omset - cost - fee;
}

/// Rincian 17-kolom per-item penjualan Durian (1:1 `buildDurianExportSheets` di `web/pos-ops-suite.js`).
class OfficeDurianSaleItemRow {
  const OfficeDurianSaleItemRow({
    required this.txId,
    required this.dateStr,
    required this.branchId,
    required this.cashier,
    required this.customerName,
    required this.buyerMode,
    required this.paymentMethod,
    required this.isMixed,
    required this.itemName,
    required this.unit,
    required this.qty,
    required this.unitPrice,
    required this.isCustomPrice,
    required this.itemDiscount,
    required this.itemNetOmset,
    required this.itemCost,
    required this.itemFee,
    required this.origTxTotal,
  });

  final String txId;
  final String dateStr;
  final String branchId;
  final String cashier;
  final String customerName;
  final String buyerMode;
  final String paymentMethod;
  final bool isMixed;
  final String itemName;
  final String unit;
  final double qty;
  final int unitPrice;
  final bool isCustomPrice;
  final int itemDiscount;
  final int itemNetOmset;
  final int itemCost;
  final int itemFee;
  final int origTxTotal;

  int get itemProfit => itemNetOmset - itemCost - itemFee;
}

class OfficeDurianTxRecap {
  const OfficeDurianTxRecap({
    required this.txId,
    required this.dateStr,
    required this.cashier,
    required this.customerName,
    required this.paymentMethod,
    required this.isMixed,
    required this.itemsSummary,
    required this.durianNet,
    required this.durianCost,
    required this.durianProfit,
  });

  final String txId;
  final String dateStr;
  final String cashier;
  final String customerName;
  final String paymentMethod;
  final bool isMixed;
  final String itemsSummary;
  final int durianNet;
  final int durianCost;
  final int durianProfit;
}

class OfficeDurianRecap {
  const OfficeDurianRecap({
    this.txCount = 0,
    this.mixedTxCount = 0,
    this.totalOmset = 0,
    this.totalCost = 0,
    this.totalFee = 0,
    this.totalProfit = 0,
    this.wasteLoss = 0,
    this.cashOmset = 0,
    this.qrisOmset = 0,
    this.transferOmset = 0,
    this.piutangOmset = 0,
    this.totalGrams = 0,
    this.totalPieces = 0,
    this.topItems = const [],
    this.txRows = const [],
    this.itemRows = const [],
  });

  final int txCount;
  final int mixedTxCount;
  final int totalOmset;
  final int totalCost;
  final int totalFee;
  final int totalProfit;
  final int wasteLoss;
  final int cashOmset;
  final int qrisOmset;
  final int transferOmset;
  final int piutangOmset;
  final double totalGrams;
  final double totalPieces;
  final List<OfficeDurianItemRecap> topItems;
  final List<OfficeDurianTxRecap> txRows;
  final List<OfficeDurianSaleItemRow> itemRows;

  int get profitAfterWaste => totalProfit - wasteLoss;

  /// Isolasi proporsional item durian dari nota campur (1:1 `computeDurianRecap` di `pos-ops-suite.js`).
  static OfficeDurianRecap compute(
    List<OfficePosTx> txs, {
    List<OfficePosWaste> wasteLogs = const [],
  }) {
    var txCount = 0;
    var mixedCount = 0;
    var totalOmset = 0;
    var totalCost = 0;
    var totalFee = 0;
    var totalProfit = 0;
    var cash = 0;
    var qris = 0;
    var tf = 0;
    var piutang = 0;
    var grams = 0.0;
    var pcs = 0.0;
    final byItem = <String, ({String name, String unit, double qty, int omset, int cost, int fee})>{};
    final rows = <OfficeDurianTxRecap>[];
    final itemRows = <OfficeDurianSaleItemRow>[];

    for (final tx in txs) {
      if (tx.isCancelled || tx.items.isEmpty) continue;
      final durItems = tx.items.where((i) => i.isDurian).toList();
      if (durItems.isEmpty) continue;

      txCount++;
      final isMixed = durItems.length < tx.items.length;
      if (isMixed) mixedCount++;

      final allSub = tx.items.fold<int>(0, (s, it) => s + it.subtotal);
      final durSub = durItems.fold<int>(0, (s, it) => s + it.subtotal);
      final share = allSub > 0 ? (durSub / allSub).clamp(0.0, 1.0) : 1.0;

      final durNet = isMixed ? (tx.total * share).round() : tx.total;
      final durCost = durItems.fold<int>(0, (s, it) => s + it.totalLineCost);
      final durFee = (tx.platformFee * share).round();
      final durProfit = durNet - durCost - durFee;

      totalOmset += durNet;
      totalCost += durCost;
      totalFee += durFee;
      totalProfit += durProfit;

      final mLow = tx.paymentMethod.toLowerCase();
      if (mLow.contains('split')) {
        final brkSum = tx.splitCash + tx.splitQris + tx.splitTransfer;
        if (brkSum > 0) {
          var sCash = (durNet * (tx.splitCash / brkSum)).round();
          var sQris = (durNet * (tx.splitQris / brkSum)).round();
          var sTf = (durNet * (tx.splitTransfer / brkSum)).round();
          final diff = durNet - (sCash + sQris + sTf);
          if (diff != 0) {
            if (sCash >= sQris && sCash >= sTf) {
              sCash += diff;
            } else if (sQris >= sTf) {
              sQris += diff;
            } else {
              sTf += diff;
            }
          }
          cash += sCash;
          qris += sQris;
          tf += sTf;
        } else {
          cash += durNet;
        }
      } else if (mLow.contains('qris')) {
        qris += durNet;
      } else if (mLow.contains('transfer') || mLow.contains('edc') || mLow.contains('debit')) {
        tf += durNet;
      } else if (mLow.contains('piutang')) {
        if (tx.piutangStatus.toLowerCase() == 'lunas') {
          final pm = tx.piutangPaidMethod.toLowerCase();
          if (pm.contains('qris')) {
            qris += durNet;
          } else if (pm.contains('tunai') || pm.contains('cash')) {
            cash += durNet;
          } else {
            tf += durNet;
          }
        } else {
          piutang += durNet;
        }
      } else {
        cash += durNet;
      }

      var allocOmset = 0;
      var allocFee = 0;
      for (var idx = 0; idx < durItems.length; idx++) {
        final it = durItems[idx];
        final isLast = idx == durItems.length - 1;
        if (it.unit.toLowerCase() == 'gram') {
          grams += it.qty;
        } else {
          pcs += it.qty;
        }
        final itemShare = durSub > 0 ? it.subtotal / durSub : (1.0 / durItems.length);
        final itemOmset = isLast ? (durNet - allocOmset) : (durNet * itemShare).round();
        final itemFee = isLast ? (durFee - allocFee) : (durFee * itemShare).round();
        allocOmset += itemOmset;
        allocFee += itemFee;

        final key = '${it.name}::${it.unit}';
        final prev = byItem[key];
        byItem[key] = (
          name: it.name,
          unit: it.unit,
          qty: (prev?.qty ?? 0) + it.qty,
          omset: (prev?.omset ?? 0) + itemOmset,
          cost: (prev?.cost ?? 0) + it.totalLineCost,
          fee: (prev?.fee ?? 0) + itemFee,
        );

        itemRows.add(OfficeDurianSaleItemRow(
          txId: tx.id,
          dateStr: tx.dateStr,
          branchId: tx.branchId,
          cashier: tx.cashier,
          customerName: tx.customerName,
          buyerMode: tx.buyerMode,
          paymentMethod: tx.paymentMethod,
          isMixed: isMixed,
          itemName: it.name,
          unit: it.unit,
          qty: it.qty,
          unitPrice: it.price,
          isCustomPrice: it.isCustomPrice,
          itemDiscount: it.itemDiscount,
          itemNetOmset: itemOmset,
          itemCost: it.totalLineCost,
          itemFee: itemFee,
          origTxTotal: tx.total,
        ));
      }

      rows.add(OfficeDurianTxRecap(
        txId: tx.id,
        dateStr: tx.dateStr,
        cashier: tx.cashier,
        customerName: tx.customerName,
        paymentMethod: tx.paymentMethod,
        isMixed: isMixed,
        itemsSummary: durItems.map((e) => '${e.name} (${formatQtyUnit(e.qty, e.unit)})').join(', '),
        durianNet: durNet,
        durianCost: durCost,
        durianProfit: durProfit,
      ));
    }

    var durianWasteLoss = 0;
    for (final w in wasteLogs) {
      if (w.isTrueWaste && isDurianText(w.productName)) {
        durianWasteLoss += w.totalLoss;
      }
    }

    final sortedItems = byItem.values
        .map((e) => OfficeDurianItemRecap(
              name: e.name,
              unit: e.unit,
              qty: e.qty,
              omset: e.omset,
              cost: e.cost,
              fee: e.fee,
            ))
        .toList()
      ..sort((a, b) => b.omset.compareTo(a.omset));

    return OfficeDurianRecap(
      txCount: txCount,
      mixedTxCount: mixedCount,
      totalOmset: totalOmset,
      totalCost: totalCost,
      totalFee: totalFee,
      totalProfit: totalProfit,
      wasteLoss: durianWasteLoss,
      cashOmset: cash,
      qrisOmset: qris,
      transferOmset: tf,
      piutangOmset: piutang,
      totalGrams: grams,
      totalPieces: pcs,
      topItems: sortedItems,
      txRows: rows,
      itemRows: itemRows,
    );
  }
}

/// Laporan Laba Rugi, Neraca Mini & Arus Kas Non-Laba bulanan (1:1 `computeMonthlyFinancials` di `web/office.html` + fix bug cabang).
class OfficeMonthlyFinancials {
  const OfficeMonthlyFinancials({
    required this.ym,
    required this.branchFilter,
    required this.txCount,
    required this.posOmset,
    required this.posOmsetTunai,
    required this.posOmsetQris,
    required this.posOmsetTransfer,
    required this.posHpp,
    required this.posWasteLoss,
    required this.grossProfitAfterWaste,
    required this.posPlatformFee,
    required this.posDrawerExp,
    required this.posOpsTotal,
    required this.monthOfficeOpExp,
    required this.monthDepTotal,
    required this.netProfit,
    required this.netMarginPct,
    required this.wasteRatioPct,
    required this.mainCash,
    required this.reserveCash,
    required this.empReceivable,
    required this.monthTransferIn,
    required this.monthModalIn,
    required this.monthCapex,
    required this.monthPrive,
    required this.stockCostVal,
    required this.stockRevVal,
    required this.totalBookVal,
    required this.unpaidRec,
    required this.unpaidPay,
    required this.netWorth,
    required this.expenseByCategory,
    required this.durianRecap,
  });

  final String ym;
  final String branchFilter;
  final int txCount;
  final int posOmset;
  final int posOmsetTunai;
  final int posOmsetQris;
  final int posOmsetTransfer;
  final int posHpp;
  final int posWasteLoss;
  final int grossProfitAfterWaste;
  final int posPlatformFee;
  final int posDrawerExp;
  final int posOpsTotal;
  final int monthOfficeOpExp;
  final int monthDepTotal;
  final int netProfit;
  final double netMarginPct;
  final double wasteRatioPct;
  final int mainCash;
  final int reserveCash;
  final int empReceivable;
  final int monthTransferIn;
  final int monthModalIn;
  final int monthCapex;
  final int monthPrive;
  final int stockCostVal;
  final int stockRevVal;
  final int totalBookVal;
  final int unpaidRec;
  final int unpaidPay;
  final int netWorth;
  final Map<String, int> expenseByCategory;
  final OfficeDurianRecap durianRecap;

  int get totalCash => mainCash + reserveCash;

  static OfficeMonthlyFinancials compute({
    required String ym,
    required String branchFilter,
    required List<OfficePosTx> transactions,
    required List<OfficePosWaste> wasteLogs,
    required List<OfficePosExpense> posExpenses,
    required List<OfficeCashbookEntry> cashbook,
    required List<OfficeDebt> debts,
    required List<OfficeAsset> assets,
    required List<OfficePosProduct> inventory,
    required List<OfficeBranchStock> branchInventory,
    OfficeCashSummary? serverCashSummary,
  }) {
    bool matchBranch(String b) => branchFilter == 'ALL' || b == branchFilter;

    // 1. Transaksi POS bulan aktif
    final monthTxs = transactions
        .where((t) => !t.isCancelled && t.ym == ym && matchBranch(t.branchId))
        .toList();
    var posOmset = 0;
    var omsetTunai = 0;
    var omsetQris = 0;
    var omsetTf = 0;
    var posHpp = 0;
    var posFee = 0;
    for (final tx in monthTxs) {
      posOmset += tx.total;
      posHpp += tx.totalCost;
      posFee += tx.platformFee;
      final mLow = tx.paymentMethod.toLowerCase();
      if (mLow.contains('split')) {
        final sSum = tx.splitCash + tx.splitQris + tx.splitTransfer;
        if (sSum > 0) {
          omsetTunai += tx.splitCash;
          omsetQris += tx.splitQris;
          omsetTf += tx.splitTransfer;
        } else {
          omsetTunai += tx.total;
        }
      } else if (mLow.contains('qris')) {
        omsetQris += tx.total;
      } else if (mLow.contains('transfer') || mLow.contains('edc') || mLow.contains('debit')) {
        omsetTf += tx.total;
      } else if (mLow.contains('piutang')) {
        if (tx.piutangStatus.toLowerCase() == 'lunas') {
          final pm = tx.piutangPaidMethod.toLowerCase();
          if (pm.contains('qris')) {
            omsetQris += tx.total;
          } else if (pm.contains('tunai') || pm.contains('cash')) {
            omsetTunai += tx.total;
          } else {
            omsetTf += tx.total;
          }
        }
      } else {
        omsetTunai += tx.total;
      }
    }

    // 2. Susut buah murni POS bulan aktif
    final monthWasteLogs = wasteLogs
        .where((w) => w.isTrueWaste && w.ym == ym && matchBranch(w.branchId))
        .toList();
    var posWasteLoss = 0;
    for (final w in monthWasteLogs) {
      posWasteLoss += w.totalLoss;
    }

    // 3. Biaya laci kasir POS operasional (kecualikan prive & kulakan_cash)
    var posDrawerExp = 0;
    for (final e in posExpenses) {
      if (e.isOperatingExpense && e.ym == ym && matchBranch(e.branchId)) {
        posDrawerExp += e.amount;
      }
    }

    // 4. Buku Kas Perusahaan (all-time balance fallback + rincian bulan aktif)
    var localMain = 0;
    var localReserve = 0;
    var localEmpRec = 0;
    var monthTransferIn = 0;
    var monthModalIn = 0;
    var monthCapex = 0;
    var monthPrive = 0;
    var monthOfficeOpExp = 0;
    final expByCat = <String, int>{};

    for (final cb in cashbook) {
      if (cb.isVoided || !matchBranch(cb.branchId)) continue;
      final amt = cb.amount;
      final inMonth = cb.ym == ym;
      switch (cb.kind) {
        case 'SETORAN_TOKO':
          localMain += amt;
          if (inMonth) {
            if (cb.isModalOwner) {
              monthModalIn += amt;
            } else {
              monthTransferIn += amt;
            }
          }
          break;
        case 'BEBAN_PERUSAHAAN':
        case 'KELUAR':
          localMain -= amt;
          if (inMonth) {
            final isStockOrSupplier = cb.isDebtSettlement ||
                cb.entryGroup == 'STOK' ||
                cb.sourceType == 'pos_purchase' ||
                cb.category.toLowerCase().contains('kulakan');
            if (cb.isCapex) {
              monthCapex += amt;
            } else if (cb.isPrive) {
              monthPrive += amt;
            } else if (!isStockOrSupplier) {
              monthOfficeOpExp += amt;
              final cat = cb.category.isNotEmpty ? cb.category : 'Beban Lainnya';
              expByCat[cat] = (expByCat[cat] ?? 0) + amt;
            }
          }
          break;
        case 'PRIVE':
        case 'PRIVE_OWNER':
          localMain -= amt;
          if (inMonth) {
            monthPrive += amt;
          }
          break;
        case 'KULAKAN_STOK':
        case 'PELUNASAN_HUTANG':
          localMain -= amt;
          break;
        case 'PIUTANG_KARYAWAN':
          localMain -= amt;
          localEmpRec += amt;
          break;
        case 'PELUNASAN_PIUTANG':
          localMain += amt;
          localEmpRec -= amt;
          break;
        case 'KE_CADANGAN':
          localMain -= amt;
          localReserve += amt;
          break;
        case 'DARI_CADANGAN':
          localReserve -= amt;
          localMain += amt;
          break;
      }
    }

    final useServerCash = serverCashSummary != null &&
        serverCashSummary.fromServer &&
        serverCashSummary.branchFilter == branchFilter;
    final mainCash = useServerCash ? serverCashSummary.mainCash : localMain;
    final reserveCash = useServerCash ? serverCashSummary.reserveCash : localReserve;
    final empReceivable = useServerCash ? serverCashSummary.employeeReceivable : localEmpRec;

    // 5. Aset & Penyusutan (fix Bug Web #2: konsisten filter cabang!)
    var monthDepTotal = 0;
    var totalBookVal = 0;
    for (final a in assets) {
      if (a.isVoided || !matchBranch(a.branchId)) continue;
      final dep = a.calcDepreciationForMonth(ym);
      monthDepTotal += dep.monthly;
      totalBookVal += dep.bookValue;
    }
    if (monthDepTotal > 0) {
      expByCat['Penyusutan Aset (Otomatis)'] = monthDepTotal;
    }

    // 6. Valuasi Stok (branch-aware saat memilih cabang spesifik!)
    var stockCostVal = 0;
    var stockRevVal = 0;
    if (branchFilter != 'ALL' && branchInventory.any((b) => b.branchId == branchFilter)) {
      final prodMap = {for (final p in inventory) p.id: p};
      for (final bs in branchInventory) {
        if (bs.branchId != branchFilter || !bs.active || bs.stock <= 0) continue;
        final p = prodMap[bs.productId];
        if (p == null || !p.active) continue;
        final div = unitDivisor(p.unit);
        final effCost = bs.cost > 0 ? bs.cost : p.cost;
        stockCostVal += ((bs.stock / div) * effCost).round();
        stockRevVal += ((bs.stock / div) * p.price).round();
      }
    } else {
      for (final p in inventory) {
        if (!p.active || p.stock <= 0) continue;
        final div = unitDivisor(p.unit);
        stockCostVal += ((p.stock / div) * p.cost).round();
        stockRevVal += ((p.stock / div) * p.price).round();
      }
    }

    // 7. Hutang & Piutang
    var unpaidRec = empReceivable > 0 ? empReceivable : 0;
    var unpaidPay = 0;
    for (final dbt in debts) {
      if (!dbt.isUnpaidActive || !matchBranch(dbt.branchId)) continue;
      if (dbt.isReceivable) {
        unpaidRec += dbt.amount;
      } else if (dbt.isPayable) {
        unpaidPay += dbt.amount;
      }
    }

    // 8. Laba Rugi & Kekayaan Bersih
    final grossAfterWaste = posOmset - posHpp - posWasteLoss;
    final posOpsTotal = posFee + posDrawerExp;
    final netProfit = grossAfterWaste - (posOpsTotal + monthOfficeOpExp + monthDepTotal);
    final netMarginPct = posOmset > 0 ? (netProfit / posOmset) * 100.0 : 0.0;
    final wasteRatioPct = posOmset > 0 ? (posWasteLoss / posOmset) * 100.0 : 0.0;
    final netWorth = (mainCash + reserveCash) + stockCostVal + totalBookVal + unpaidRec - unpaidPay;

    return OfficeMonthlyFinancials(
      ym: ym,
      branchFilter: branchFilter,
      txCount: monthTxs.length,
      posOmset: posOmset,
      posOmsetTunai: omsetTunai,
      posOmsetQris: omsetQris,
      posOmsetTransfer: omsetTf,
      posHpp: posHpp,
      posWasteLoss: posWasteLoss,
      grossProfitAfterWaste: grossAfterWaste,
      posPlatformFee: posFee,
      posDrawerExp: posDrawerExp,
      posOpsTotal: posOpsTotal,
      monthOfficeOpExp: monthOfficeOpExp,
      monthDepTotal: monthDepTotal,
      netProfit: netProfit,
      netMarginPct: netMarginPct,
      wasteRatioPct: wasteRatioPct,
      mainCash: mainCash,
      reserveCash: reserveCash,
      empReceivable: empReceivable,
      monthTransferIn: monthTransferIn,
      monthModalIn: monthModalIn,
      monthCapex: monthCapex,
      monthPrive: monthPrive,
      stockCostVal: stockCostVal,
      stockRevVal: stockRevVal,
      totalBookVal: totalBookVal,
      unpaidRec: unpaidRec,
      unpaidPay: unpaidPay,
      netWorth: netWorth,
      expenseByCategory: expByCat,
      durianRecap: OfficeDurianRecap.compute(monthTxs, wasteLogs: monthWasteLogs),
    );
  }
}

/// Item Antrean ACC & Transfer Bendahara (gabungan Payroll Diajukan + Kasbon Disetujui + Pinjaman Menunggu Pencairan).
class OfficeApprovalQueueItem {
  const OfficeApprovalQueueItem({
    required this.kind, // payroll | kasbon | loan
    required this.refId,
    required this.title,
    required this.subtitle,
    required this.amount,
    this.ym = '',
    this.empName = '',
  });

  final String kind;
  final String refId;
  final String title;
  final String subtitle;
  final int amount;
  final String ym;
  final String empName;
}

/// Hasil kalkulasi payroll per karyawan pada bulan berjalan (Pilar 4).
class OfficePayrollCalc {
  const OfficePayrollCalc({
    required this.employee,
    required this.ym,
    required this.hadir,
    required this.telat,
    required this.mangkir,
    required this.scheduledWork,
    required this.scheduledOff,
    required this.lemburJam,
    required this.kasbonRp,
    required this.baseSalary,
    required this.allowance,
    required this.overtimeRate,
    required this.lateDeductionRate,
    required this.overtimeBonus,
    required this.lateCut,
    required this.netPay,
    required this.isPaid,
    required this.paymentStatus,
    this.entry,
  });

  final OfficeEmployee employee;
  final String ym;
  final int hadir;
  final int telat;
  final int mangkir;
  final int scheduledWork;
  final int scheduledOff;
  final double lemburJam;
  final int kasbonRp;
  final int baseSalary;
  final int allowance;
  final int overtimeRate;
  final int lateDeductionRate;
  final int overtimeBonus;
  final int lateCut;
  final int netPay;
  final bool isPaid;
  final String paymentStatus; // Draft | Diajukan | Dibayar
  final OfficePayrollEntry? entry;

  String get key => '$ym::${employee.name}';
  String get paidBy => entry?.paidBy ?? '';
  String get submittedBy => entry?.submittedBy ?? '';
  String get transferRef => entry?.transferRef ?? '';
}

/// Statistik maintenance kuota database & foto bukti (`nf_get_storage_maintenance_stats`).
class OfficeStorageStats {
  const OfficeStorageStats({
    this.transactionsTotal = 0,
    this.inventoryTotal = 0,
    this.proofsTotal = 0,
    this.proofsOlder6m = 0,
    this.proofsOlder12m = 0,
    this.errorLogsTotal = 0,
  });

  final int transactionsTotal;
  final int inventoryTotal;
  final int proofsTotal;
  final int proofsOlder6m;
  final int proofsOlder12m;
  final int errorLogsTotal;

  factory OfficeStorageStats.fromMap(Map<String, dynamic> m) => OfficeStorageStats(
        transactionsTotal: asInt(m['transactions_total']),
        inventoryTotal: asInt(m['inventory_total']),
        proofsTotal: asInt(m['proofs_total']),
        proofsOlder6m: asInt(m['proofs_older_6m']),
        proofsOlder12m: asInt(m['proofs_older_12m']),
        errorLogsTotal: asInt(m['error_logs_total']),
      );
}

/// Entri log error aplikasi (`nf_error_logs`).
class OfficeErrorLog {
  const OfficeErrorLog({
    required this.createdAt,
    required this.page,
    required this.context,
    required this.message,
  });

  final String createdAt;
  final String page;
  final String context;
  final String message;

  factory OfficeErrorLog.fromRow(Map<String, dynamic> r) => OfficeErrorLog(
        createdAt: asStr(r['created_at']),
        page: asStr(r['page'], '-'),
        context: asStr(r['context'], '-'),
        message: asStr(r['message'], '-'),
      );
}


/// Item barang di dalam faktur kulakan POS (`nf_purchases.data.items[]`).
class OfficePurchaseItem {
  const OfficePurchaseItem({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.baseQty,
    required this.unitCost,
    required this.subtotal,
    this.mode = 'universal',
    this.detailNote = '',
    this.grossBaseQty = 0,
    this.tareBaseQty = 0,
    this.rejectBaseQty = 0,
    this.includesCrate = false,
  });

  final String productId;
  final String productName;
  final String unit;
  final String mode;
  final double baseQty;
  final double unitCost;
  final int subtotal;
  final String detailNote;
  final double grossBaseQty;
  final double tareBaseQty;
  final double rejectBaseQty;
  final bool includesCrate;

  double get effectiveGrossBaseQty =>
      grossBaseQty > 0 ? grossBaseQty : (baseQty + tareBaseQty + rejectBaseQty);

  String get priceUnitLabel => unit.toLowerCase() == 'gram' ? 'Kg' : unit;

  OfficePurchaseItem copyWith({
    double? baseQty,
    double? unitCost,
    int? subtotal,
    String? detailNote,
    double? grossBaseQty,
    double? tareBaseQty,
    double? rejectBaseQty,
    bool? includesCrate,
  }) =>
      OfficePurchaseItem(
        productId: productId,
        productName: productName,
        unit: unit,
        mode: mode,
        baseQty: baseQty ?? this.baseQty,
        unitCost: unitCost ?? this.unitCost,
        subtotal: subtotal ?? this.subtotal,
        detailNote: detailNote ?? this.detailNote,
        grossBaseQty: grossBaseQty ?? this.grossBaseQty,
        tareBaseQty: tareBaseQty ?? this.tareBaseQty,
        rejectBaseQty: rejectBaseQty ?? this.rejectBaseQty,
        includesCrate: includesCrate ?? this.includesCrate,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productName': productName,
        'unit': unit,
        'mode': mode,
        'baseQty': baseQty.round(),
        'unitCost': unitCost.round(),
        'subtotal': subtotal,
        'detailNote': detailNote,
        if (grossBaseQty > 0) 'grossBaseQty': grossBaseQty.round(),
        if (tareBaseQty > 0) 'tareBaseQty': tareBaseQty.round(),
        if (rejectBaseQty > 0) 'rejectBaseQty': rejectBaseQty.round(),
        if (includesCrate) 'includesCrate': true,
      };

  factory OfficePurchaseItem.fromJson(Map<String, dynamic> m) => OfficePurchaseItem(
        productId: asStr(m['productId'], asStr(m['product_id'])),
        productName: asStr(m['productName'], asStr(m['name'], 'Produk')),
        unit: asStr(m['unit'], 'Gram'),
        mode: asStr(m['mode'], 'universal'),
        baseQty: asDouble(m['baseQty'], asDouble(m['qty'])),
        unitCost: asDouble(m['unitCost']),
        subtotal: asInt(m['subtotal']),
        detailNote: asStr(m['detailNote']),
        grossBaseQty: asDouble(m['grossBaseQty']),
        tareBaseQty: asDouble(m['tareBaseQty']),
        rejectBaseQty: asDouble(m['rejectBaseQty']),
        includesCrate: asBool(m['includesCrate']),
      );
}

/// Faktur Kulakan / Bongkar Barang POS (`nf_purchases`) yang tampil di Office untuk verifikasi Owner.
class OfficePurchase {
  const OfficePurchase({
    required this.id,
    required this.branchId,
    required this.dateIso,
    required this.supplierName,
    required this.staffName,
    required this.invoiceNo,
    required this.productId,
    required this.productName,
    required this.qty,
    required this.unit,
    required this.unitCost,
    required this.totalCost,
    required this.paymentStatus,
    this.pricingStatus = 'completed',
    this.cashFromDrawer = 0,
    this.transferByOwner = 0,
    this.tempoAmount = 0,
    this.dueDate = '-',
    this.invoicePhotoUrl = '',
    this.paymentProofUrl = '',
    this.rejectPhotoUrl = '',
    this.rejectNote = '',
    this.status = 'active',
    this.verifiedBy = '',
    this.items = const [],
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String dateIso;
  final String supplierName;
  final String staffName;
  final String invoiceNo;
  final String productId;
  final String productName;
  final double qty;
  final String unit;
  final double unitCost;
  final int totalCost;
  final String paymentStatus;
  final String pricingStatus; // 'pending_owner' | 'completed'
  final int cashFromDrawer;
  final int transferByOwner;
  final int tempoAmount;
  final String dueDate;
  final String invoicePhotoUrl;
  final String paymentProofUrl;
  final String rejectPhotoUrl;
  final String rejectNote;
  final String status; // 'active' | 'voided'
  final String verifiedBy;
  final List<OfficePurchaseItem> items;
  final Map<String, dynamic> rawData;

  bool get isVoided => status == 'voided';
  bool get isPendingOwner =>
      !isVoided &&
      (pricingStatus == 'pending_owner' || paymentStatus.toLowerCase().contains('menunggu'));
  bool get hasUnweighedCrate => effectiveItems.any((it) => it.includesCrate);

  List<OfficePurchaseItem> get effectiveItems {
    if (items.isNotEmpty) return items;
    if (productId.isEmpty || qty <= 0) return const [];
    return [
      OfficePurchaseItem(
        productId: productId,
        productName: productName,
        unit: unit,
        baseQty: qty,
        unitCost: unitCost,
        subtotal: totalCost,
      ),
    ];
  }

  /// Hitung HPP Moving-Average baru secara akurat bila stok lama berbeda modal dengan kulakan baru.
  static double computeMovingAverageCost({
    required double currentStockBase,
    required double oldUnitCost,
    required double incomingBaseQty,
    required double incomingUnitCost,
    required String unit,
  }) {
    if (incomingUnitCost <= 0) return oldUnitCost;
    final div = unitDivisor(unit);
    final newQtyUnit = incomingBaseQty / div;
    final prevStockUnit = (currentStockBase - incomingBaseQty) / div;
    if (prevStockUnit <= 0 || oldUnitCost <= 0) return incomingUnitCost;
    return ((prevStockUnit * oldUnitCost) + (newQtyUnit * incomingUnitCost)) /
        (prevStockUnit + newQtyUnit);
  }

  factory OfficePurchase.fromRow(Map<String, dynamic> row) {
    final d = row['data'] is Map ? asMap(row['data']) : const <String, dynamic>{};
    final rawItems = d['items'];
    final parsedItems = <OfficePurchaseItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) parsedItems.add(OfficePurchaseItem.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    final paySt = asStr(d['paymentStatus'], asStr(row['payment_status'], 'Lunas'));
    return OfficePurchase(
      id: asStr(row['id'], asStr(d['id'])),
      branchId: asStr(row['branch_id'], asStr(d['branchId'], OfficeConfig.defaultBranchId)),
      dateIso: asStr(d['date'], asStr(row['purchase_date'])),
      supplierName: asStr(d['supplierName'], asStr(row['supplier_name'], 'Supplier Umum')),
      staffName: asStr(d['staffName'], 'Staf'),
      invoiceNo: asStr(d['invoiceNo'], '-'),
      productId: asStr(d['productId'], asStr(row['product_id'])),
      productName: asStr(d['productName'], 'Kulakan'),
      qty: asDouble(d['qty']),
      unit: asStr(d['unit'], 'Gram'),
      unitCost: asDouble(d['unitCost']),
      totalCost: asInt(d['totalCost'], asInt(row['total_cost'])),
      paymentStatus: paySt,
      pricingStatus: asStr(
        d['pricingStatus'],
        paySt.toLowerCase().contains('menunggu') ? 'pending_owner' : 'completed',
      ),
      cashFromDrawer: asInt(d['cashFromDrawer']),
      transferByOwner: asInt(d['transferByOwner']),
      tempoAmount: asInt(d['tempoAmount']),
      dueDate: asStr(d['dueDate'], asStr(row['due_date'], '-')),
      invoicePhotoUrl: asStr(d['invoicePhotoUrl']),
      paymentProofUrl: asStr(d['paymentProofUrl']),
      rejectPhotoUrl: asStr(d['rejectPhotoUrl']),
      rejectNote: asStr(d['rejectNote']),
      status: asStr(d['status'], 'active'),
      verifiedBy: asStr(d['verifiedBy']),
      items: parsedItems,
      rawData: d,
    );
  }
}
