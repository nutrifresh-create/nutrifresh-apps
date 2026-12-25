import '../../core/utils/terbilang.dart';
import 'pos_models.dart';

/// Supplier buah & bahan (`nf_suppliers`).
class PosSupplier {
  const PosSupplier({
    required this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.note = '',
    this.picName = '',
    this.bankName = '',
    this.bankAccount = '',
    this.bankHolder = '',
    this.commodities = '',
    this.archived = false,
    this.rawData = const {},
  });

  final String id;
  final String name;
  final String phone;
  final String address;
  final String note;
  final String picName;
  final String bankName;
  final String bankAccount;
  final String bankHolder;
  final String commodities;
  final bool archived;
  final Map<String, dynamic> rawData;

  bool get hasDetailStrip =>
      picName.isNotEmpty ||
      address.isNotEmpty ||
      bankAccount.isNotEmpty ||
      phone.isNotEmpty ||
      commodities.isNotEmpty;

  factory PosSupplier.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosSupplier(
      id: asStr(m['id']),
      name: asStr(m['name'], 'Supplier Umum'),
      phone: normalizePhoneId(asStr(m['phone'])),
      address: asStr(m['address']),
      note: asStr(m['note']),
      picName: asStr(m['picName'], asStr(m['pic_name'])),
      bankName: asStr(m['bankName'], asStr(m['bank_name'])),
      bankAccount: asStr(m['bankAccount'], asStr(m['bank_account'])),
      bankHolder: asStr(m['bankHolder'], asStr(m['bank_holder'])),
      commodities: asStr(m['commodity'], asStr(m['commodities'])),
      archived: m['archived'] == true,
      rawData: m,
    );
  }
}

/// Satu baris barang di dalam faktur kulakan Smart Purchase (`nf_purchases.data.items[]`).
class PosPurchaseItem {
  const PosPurchaseItem({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.mode, // 'universal' | 'import' | 'local' | 'regular'
    required this.baseQty,
    required this.unitCost,
    required this.subtotal,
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

  PosPurchaseItem copyWith({
    double? baseQty,
    double? unitCost,
    int? subtotal,
    String? detailNote,
    double? grossBaseQty,
    double? tareBaseQty,
    double? rejectBaseQty,
    bool? includesCrate,
  }) =>
      PosPurchaseItem(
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

  factory PosPurchaseItem.fromJson(Map<String, dynamic> m) => PosPurchaseItem(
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
        includesCrate: m['includesCrate'] == true,
      );
}

/// Faktur Kulakan / Restok (`nf_purchases`).
class PosPurchase {
  const PosPurchase({
    required this.id,
    required this.date,
    required this.branchId,
    required this.supplierName,
    required this.productId,
    required this.productName,
    required this.qty,
    required this.unit,
    required this.unitCost,
    required this.totalCost,
    required this.paymentStatus,
    this.staffName = 'Staf',
    this.invoiceNo = '-',
    this.cashFromDrawer = 0,
    this.transferByOwner = 0,
    this.tempoAmount = 0,
    this.dueDate = '-',
    this.invoicePhotoUrl = '',
    this.paymentProofUrl = '',
    this.rejectPhotoUrl = '',
    this.rejectNote = '',
    this.status = 'active',
    this.pricingStatus = 'completed',
    this.verifiedBy = '',
    this.verifiedAt,
    this.voidReason = '',
    this.paidDate,
    this.items = const [],
    this.rawData = const {},
  });

  final String id;
  final DateTime date;
  final String branchId;
  final String staffName;
  final String supplierName;
  final String invoiceNo;
  final String productId;
  final String productName;
  final double qty;
  final String unit;
  final double unitCost;
  final int totalCost;
  final int cashFromDrawer;
  final int transferByOwner;
  final int tempoAmount;
  final String paymentStatus; // 'Lunas' | 'Tempo'
  final String dueDate;
  final String invoicePhotoUrl;
  final String paymentProofUrl;
  final String rejectPhotoUrl;
  final String rejectNote;
  final String status; // 'active' | 'voided'
  final String pricingStatus; // 'pending_owner' | 'completed'
  final String verifiedBy;
  final DateTime? verifiedAt;
  final String voidReason;
  final DateTime? paidDate;
  final List<PosPurchaseItem> items;
  final Map<String, dynamic> rawData;

  bool get isVoided => status == 'voided';
  bool get isPendingOwner =>
      !isVoided &&
      (pricingStatus == 'pending_owner' || paymentStatus.toLowerCase().contains('menunggu'));
  bool get hasUnweighedCrate => effectiveItems.any((it) => it.includesCrate);

  /// Daftar item efektif (mendukung faktur multi-item Smart Purchase maupun restok tunggal lama).
  List<PosPurchaseItem> get effectiveItems {
    if (items.isNotEmpty) return items;
    if (productId.isEmpty || qty <= 0) return const [];
    return [
      PosPurchaseItem(
        productId: productId,
        productName: productName,
        unit: unit,
        mode: 'regular',
        baseQty: qty,
        unitCost: unitCost,
        subtotal: totalCost,
      ),
    ];
  }

  factory PosPurchase.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawItems = m['items'];
    final items = <PosPurchaseItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) items.add(PosPurchaseItem.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    return PosPurchase(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['purchase_date']),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      staffName: asStr(m['staffName'], 'Staf'),
      supplierName: asStr(m['supplierName'], asStr(m['supplier_name'], 'Supplier Umum')),
      invoiceNo: asStr(m['invoiceNo'], '-'),
      productId: asStr(m['productId'], asStr(m['product_id'])),
      productName: asStr(m['productName'], 'Kulakan'),
      qty: asDouble(m['qty']),
      unit: asStr(m['unit'], 'Gram'),
      unitCost: asDouble(m['unitCost']),
      totalCost: asInt(m['totalCost'], asInt(m['total_cost'])),
      cashFromDrawer: asInt(m['cashFromDrawer']),
      transferByOwner: asInt(m['transferByOwner']),
      tempoAmount: asInt(m['tempoAmount']),
      paymentStatus: asStr(m['paymentStatus'], asStr(m['payment_status'], 'Lunas')),
      dueDate: asStr(m['dueDate'], asStr(m['due_date'], '-')),
      invoicePhotoUrl: asStr(m['invoicePhotoUrl']),
      paymentProofUrl: asStr(m['paymentProofUrl']),
      rejectPhotoUrl: asStr(m['rejectPhotoUrl']),
      rejectNote: asStr(m['rejectNote']),
      status: asStr(m['status'], 'active'),
      pricingStatus: asStr(
        m['pricingStatus'],
        asStr(m['paymentStatus'], asStr(m['payment_status'])).toLowerCase().contains('menunggu')
            ? 'pending_owner'
            : 'completed',
      ),
      verifiedBy: asStr(m['verifiedBy']),
      verifiedAt: m['verifiedAt'] != null ? asDateTime(m['verifiedAt']) : null,
      voidReason: asStr(m['voidReason']),
      paidDate: m['paidDate'] != null ? asDateTime(m['paidDate']) : null,
      items: items,
      rawData: m,
    );
  }
}

/// Catatan Buah Rusak / Susut / Waste (`nf_waste_logs`).
class PosWasteLog {
  const PosWasteLog({
    required this.id,
    required this.date,
    required this.branchId,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.qty,
    required this.lossCost,
    required this.reason,
    this.actionType = '',
    this.logCategory = '',
    this.voidReason = '',
    this.staffName = 'Staf',
    this.status = 'active',
    this.recipeSnapshot = const [],
    this.rawData = const {},
  });

  final String id;
  final DateTime date;
  final String branchId;
  final String productId;
  final String productName;
  final String unit;
  final double qty;
  final int lossCost;
  final String reason;
  final String actionType;
  final String logCategory; // '' | 'prive_owner' | 'kitchen_production' | 'waste'
  final String voidReason;
  final String staffName;
  final String status; // 'active' | 'voided'
  final List<PosRecipeIngredient> recipeSnapshot;
  final Map<String, dynamic> rawData;

  bool get isVoided => status == 'voided';
  bool get isDurian => isDurianText(productName);
  bool get isPriveOwner {
    final lc = logCategory.toLowerCase();
    final act = '${actionType.toLowerCase()} ${reason.toLowerCase()}';
    return lc == 'prive_owner' || act.contains('prive') || act.contains('ke rumah');
  }
  bool get isKitchenProduction {
    final lc = logCategory.toLowerCase();
    final act = '${actionType.toLowerCase()} ${reason.toLowerCase()}';
    return lc == 'kitchen_production' ||
        act.contains('dapur jus') ||
        act.contains('produksi jus') ||
        act.contains('produksi buah potong') ||
        act.contains('rakit parsel') ||
        act.contains('promo obral');
  }
  bool get isTrueWaste => !isVoided && !isPriveOwner && !isKitchenProduction;
  String get displayReason => actionType.trim().isNotEmpty ? actionType.trim() : reason;

  factory PosWasteLog.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawRec = m['recipeComponents'] ??
        m['recipeSnapshot'] ??
        m['juiceRecipe'] ??
        m['parcelRecipe'] ??
        m['cutFruitRecipe'];
    final recipe = <PosRecipeIngredient>[];
    if (rawRec is List) {
      for (final r in rawRec) {
        if (r is Map) {
          recipe.add(PosRecipeIngredient.fromJson(Map<String, dynamic>.from(r)));
        }
      }
    }
    final act = asStr(m['actionType']);
    final rsn = asStr(m['reason'], act.isNotEmpty ? act : 'Busuk / Rusak');
    return PosWasteLog(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['waste_date']),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      productId: asStr(m['productId'], asStr(m['product_id'])),
      productName: asStr(m['productName'], asStr(m['product_name'], 'Produk')),
      unit: asStr(m['unit'], 'Gram'),
      qty: asDouble(m['qty']),
      lossCost: asInt(m['totalLoss'], asInt(m['loss_cost'], asInt(m['lossCost']))),
      reason: rsn,
      actionType: act,
      logCategory: asStr(m['logCategory']),
      voidReason: asStr(m['voidReason']),
      staffName: asStr(m['staffName'], asStr(m['cashier'], 'Staf')),
      status: asStr(m['status'], 'active'),
      recipeSnapshot: recipe,
      rawData: m,
    );
  }
}

/// Pemakaian Bahan & Perlengkapan (`nf_supply_usages`).
class PosSupplyUsage {
  const PosSupplyUsage({
    required this.id,
    required this.date,
    required this.branchId,
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.qty,
    this.note = '',
    this.staffName = 'Staf',
    this.status = 'active',
    this.voidReason = '',
    this.rawData = const {},
  });

  final String id;
  final DateTime date;
  final String branchId;
  final String itemId;
  final String itemName;
  final String unit;
  final double qty;
  final String note;
  final String staffName;
  final String status;
  final String voidReason;
  final Map<String, dynamic> rawData;

  bool get isVoided => status == 'voided';

  factory PosSupplyUsage.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosSupplyUsage(
      id: asStr(m['id']),
      date: asDateTime(m['date'] ?? m['usage_date']),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      itemId: asStr(m['itemId'], asStr(m['item_id'], asStr(m['productId']))),
      itemName: asStr(m['itemName'], asStr(m['item_name'], asStr(m['productName'], 'Bahan'))),
      unit: asStr(m['unit'], 'Pcs'),
      qty: asDouble(m['qty']),
      note: asStr(m['note'], asStr(m['reason'])),
      staffName: asStr(m['staffName'], asStr(m['cashier'], 'Staf')),
      status: asStr(m['status'], 'active'),
      voidReason: asStr(m['voidReason']),
      rawData: m,
    );
  }
}

/// Baris Kartu Stok / Mutasi Server (`nf_stock_movements` / `nf_get_stock_card`).
class PosStockMovement {
  const PosStockMovement({
    required this.id,
    required this.createdAt,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.stockBefore,
    required this.deltaQty,
    required this.stockAfter,
    required this.reason,
    this.refId = '',
    this.actor = 'Sistem',
    this.branchId = 'cabang-1',
  });

  final String id;
  final DateTime createdAt;
  final String productId;
  final String productName;
  final String unit;
  final double stockBefore;
  final double deltaQty;
  final double stockAfter;
  final String reason;
  final String refId;
  final String actor;
  final String branchId;

  factory PosStockMovement.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosStockMovement(
      id: asStr(m['id'], '${asStr(m['created_at'])}_${asStr(m['product_id'])}'),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
      productId: asStr(m['product_id'], asStr(m['productId'])),
      productName: asStr(m['product_name'], asStr(m['productName'], asStr(m['product_id']))),
      unit: asStr(m['unit'], 'Gram'),
      stockBefore: asDouble(m['stock_before'], asDouble(m['stockBefore'])),
      deltaQty: asDouble(m['delta_qty'], asDouble(m['deltaQty'])),
      stockAfter: asDouble(m['stock_after'], asDouble(m['stockAfter'])),
      reason: asStr(m['reason'], 'Penyesuaian'),
      refId: asStr(m['ref_id'], asStr(m['refId'])),
      actor: asStr(m['actor'], 'Sistem'),
      branchId: asStr(m['branch_id'], asStr(m['branchId'], 'cabang-1')),
    );
  }
}

/// Item di dalam Mutasi Stok Antar Cabang (`nf_stock_transfers`).
class PosStockTransferItem {
  const PosStockTransferItem({
    required this.productId,
    required this.name,
    required this.unit,
    required this.qty,
    this.cost = 0,
  });

  final String productId;
  final String name;
  final String unit;
  final double qty;
  final double cost;

  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'productId': productId,
        'name': name,
        'unit': unit,
        'qty': qty.round(),
        'receivedQty': qty.round(),
        'received_qty': qty.round(),
        'cost': cost.round(),
      };

  factory PosStockTransferItem.fromJson(Map<String, dynamic> m) =>
      PosStockTransferItem(
        productId: asStr(m['product_id'], asStr(m['productId'])),
        name: asStr(m['name'], asStr(m['productName'], 'Produk')),
        unit: asStr(m['unit'], 'Gram'),
        qty: asDouble(
          m['receivedQty'] ?? m['received_qty'] ?? m['qty'],
          asDouble(m['qty']),
        ),
        cost: asDouble(m['cost']),
      );
}

/// Dokumen Mutasi Stok Antar Cabang (`nf_stock_transfers`).
class PosStockTransfer {
  const PosStockTransfer({
    required this.id,
    required this.transferCode,
    required this.fromBranchId,
    required this.toBranchId,
    required this.status, // requested | in_transit | received | cancelled
    required this.items,
    required this.createdAt,
    this.receivedItems = const [],
    this.note = '',
    this.createdBy = 'Kasir',
    this.sentBy = '',
    this.receivedBy = '',
    this.totalCostValue = 0,
    this.shrinkageCount = 0,
  });

  final String id;
  final String transferCode;
  final String fromBranchId;
  final String toBranchId;
  final String status;
  final List<PosStockTransferItem> items;
  final List<PosStockTransferItem> receivedItems;
  final String note;
  final String createdBy;
  final String sentBy;
  final String receivedBy;
  final int totalCostValue;
  final int shrinkageCount;
  final DateTime createdAt;

  bool get isRequested => status == 'requested';
  bool get isInTransit => status == 'in_transit';
  bool get isReceived => status == 'received';
  bool get isCancelled => status == 'cancelled';

  factory PosStockTransfer.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    List<PosStockTransferItem> parseList(dynamic v) {
      if (v is! List) return const [];
      return v
          .whereType<Map>()
          .map((e) => PosStockTransferItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    final id = asStr(m['id']);
    return PosStockTransfer(
      id: id,
      transferCode: asStr(m['transfer_code'], asStr(m['transferCode'], id)),
      fromBranchId: asStr(m['from_branch_id'], asStr(m['fromBranchId'], 'cabang-1')),
      toBranchId: asStr(m['to_branch_id'], asStr(m['toBranchId'], 'cabang-2')),
      status: asStr(m['status'], 'in_transit'),
      items: parseList(m['items']),
      receivedItems: parseList(m['received_items'] ?? m['receivedItems']),
      note: asStr(m['note']),
      createdBy: asStr(m['created_by'], asStr(m['createdBy'], 'Kasir')),
      sentBy: asStr(m['sent_by'], asStr(m['sentBy'])),
      receivedBy: asStr(m['received_by'], asStr(m['receivedBy'])),
      totalCostValue: asInt(m['total_cost_value'], asInt(m['totalCostValue'])),
      shrinkageCount: asInt(m['shrinkage_count'], asInt(m['shrinkageCount'])),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
    );
  }
}

/// Barang yang dibawa & dikembalikan pada Event CFD (`nf_cfd_sessions.data.items[]`).
class PosCfdItem {
  const PosCfdItem({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.unitCost,
    required this.unitPrice,
    required this.broughtQty,
    this.returnedQty = 0,
  });

  final String productId;
  final String productName;
  final String unit;
  final double unitCost;
  final double unitPrice;
  final double broughtQty;
  final double returnedQty;

  double get soldQty => (broughtQty - returnedQty).clamp(0, broughtQty);

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productName': productName,
        'unit': unit,
        'unitCost': unitCost.round(),
        'unitPrice': unitPrice.round(),
        'broughtQty': broughtQty.round(),
        'returnedQty': returnedQty.round(),
        'soldQty': soldQty.round(),
      };

  factory PosCfdItem.fromJson(Map<String, dynamic> m) => PosCfdItem(
        productId: asStr(m['productId']),
        productName: asStr(m['productName'], 'Buah'),
        unit: asStr(m['unit'], 'Gram'),
        unitCost: asDouble(m['unitCost']),
        unitPrice: asDouble(m['unitPrice']),
        broughtQty: asDouble(m['broughtQty']),
        returnedQty: asDouble(m['returnedQty']),
      );
}

/// Sesi Event Car Free Day / Bazar (`nf_cfd_sessions`).
class PosCfdSession {
  const PosCfdSession({
    required this.id,
    required this.branchId,
    required this.title,
    required this.eventDate,
    required this.crew,
    required this.status, // active | closed
    required this.items,
    this.cashTotal = 0,
    this.qrisTotal = 0,
    this.expenseTotal = 0,
    this.estHpp = 0,
    this.estRevenue = 0,
    this.netProfit = 0,
    this.closeNote = '',
    this.departedAt,
    this.closedAt,
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String title;
  final String eventDate;
  final String crew;
  final String status;
  final List<PosCfdItem> items;
  final int cashTotal;
  final int qrisTotal;
  final int expenseTotal;
  final int estHpp;
  final int estRevenue;
  final int netProfit;
  final String closeNote;
  final DateTime? departedAt;
  final DateTime? closedAt;
  final Map<String, dynamic> rawData;

  bool get isActive => status == 'active';
  int get grossSales => cashTotal + qrisTotal;

  factory PosCfdSession.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    final rawItems = m['items'];
    final items = <PosCfdItem>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) items.add(PosCfdItem.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    return PosCfdSession(
      id: asStr(m['id']),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      title: asStr(m['title'], 'Event CFD'),
      eventDate: asStr(m['eventDate'], asStr(m['event_date'])),
      crew: asStr(m['crew'], 'Tim CFD'),
      status: asStr(m['status'], 'active'),
      items: items,
      cashTotal: asInt(m['cashTotal'], asInt(m['cash_total'])),
      qrisTotal: asInt(m['qrisTotal'], asInt(m['qris_total'])),
      expenseTotal: asInt(m['expenseTotal'], asInt(m['expense_total'])),
      estHpp: asInt(m['estHpp'], asInt(m['est_hpp'])),
      estRevenue: asInt(m['estRevenue']),
      netProfit: asInt(m['netProfit'], asInt(m['net_profit'])),
      closeNote: asStr(m['closeNote']),
      departedAt: m['departedAt'] != null ? asDateTime(m['departedAt']) : null,
      closedAt: m['closedAt'] != null ? asDateTime(m['closedAt']) : null,
      rawData: m,
    );
  }
}

/// Catatan Titip (Keep) & Garansi / Retur Durian (`nf_durian_holds`).
class PosDurianHold {
  const PosDurianHold({
    required this.id,
    required this.branchId,
    required this.holdType, // keep | retur
    required this.customerName,
    required this.customerPhone,
    required this.itemLabel,
    required this.totalPrice,
    required this.paymentStatus,
    required this.status, // active | picked_up
    required this.createdAt,
    this.weightGram = 0,
    this.pickupEst = '-',
    this.note = '',
    this.createdBy = 'Staf',
    this.resolvedBy = '',
    this.resolvedAt,
    this.rawData = const {},
  });

  final String id;
  final String branchId;
  final String holdType;
  final String customerName;
  final String customerPhone;
  final String itemLabel;
  final int weightGram;
  final int totalPrice;
  final String paymentStatus;
  final String status;
  final String pickupEst;
  final String note;
  final DateTime createdAt;
  final String createdBy;
  final String resolvedBy;
  final DateTime? resolvedAt;
  final Map<String, dynamic> rawData;

  bool get isActive => status == 'active';
  bool get isRetur => holdType == 'retur';

  factory PosDurianHold.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosDurianHold(
      id: asStr(m['id']),
      branchId: asStr(m['branchId'], asStr(m['branch_id'], 'cabang-1')),
      holdType: asStr(m['holdType'], asStr(m['hold_type'], 'keep')),
      customerName: asStr(m['customerName'], asStr(m['customer_name'], 'Pelanggan')),
      customerPhone: normalizePhoneId(asStr(m['customerPhone'], asStr(m['customer_phone']))),
      itemLabel: asStr(m['itemLabel'], asStr(m['item_label'], 'Durian')),
      weightGram: asInt(m['weightGram'], asInt(m['weight_gram'])),
      totalPrice: asInt(m['totalPrice'], asInt(m['total_price'])),
      paymentStatus: asStr(m['paymentStatus'], asStr(m['payment_status'], 'Lunas')),
      status: asStr(m['status'], 'active'),
      pickupEst: asStr(m['pickupEst'], asStr(m['pickup_est'], '-')),
      note: asStr(m['note']),
      createdAt: asDateTime(m['createdAt'] ?? m['created_at']),
      createdBy: asStr(m['createdBy'], 'Staf'),
      resolvedBy: asStr(m['resolvedBy']),
      resolvedAt: m['resolvedAt'] != null ? asDateTime(m['resolvedAt']) : null,
      rawData: m,
    );
  }
}

/// Jejak Audit Penting Khusus Strict Owner (`nf_audit_logs`).
class PosAuditLog {
  const PosAuditLog({
    required this.id,
    required this.createdAt,
    required this.action,
    required this.entityType,
    required this.entityId,
    required this.summary,
    required this.reason,
    required this.actorName,
    required this.actorRole,
    this.actorEmail = '',
    this.branchId = 'cabang-1',
  });

  final String id;
  final DateTime createdAt;
  final String action;
  final String entityType;
  final String entityId;
  final String summary;
  final String reason;
  final String actorName;
  final String actorRole;
  final String actorEmail;
  final String branchId;

  factory PosAuditLog.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosAuditLog(
      id: asStr(m['id'], '${asStr(m['created_at'])}_${asStr(m['action'])}'),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
      action: asStr(m['action'], 'INFO'),
      entityType: asStr(m['entity_type'], asStr(m['entityType'], 'system')),
      entityId: asStr(m['entity_id'], asStr(m['entityId'])),
      summary: asStr(m['summary']),
      reason: asStr(m['reason'], '-'),
      actorName: asStr(m['actor_name'], asStr(m['actorName'], 'Sistem')),
      actorRole: asStr(m['actor_role'], asStr(m['actorRole'])),
      actorEmail: asStr(m['actor_email'], asStr(m['actorEmail'])),
      branchId: asStr(m['branch_id'], asStr(m['branchId'], 'cabang-1')),
    );
  }
}

/// Valuasi Aset Stok Real-Time (selaras Web POS: Total Modal Stok & Potensi Omset Jual).
class PosStockValuation {
  const PosStockValuation({
    required this.totalModalValue,
    required this.totalPotentialRevenue,
    required this.activeSkuCount,
    required this.positiveStockSkuCount,
    required this.minusSkuCount,
  });

  final int totalModalValue;
  final int totalPotentialRevenue;
  final int activeSkuCount;
  final int positiveStockSkuCount;
  final int minusSkuCount;

  int get potentialGrossProfit => (totalPotentialRevenue - totalModalValue).clamp(0, 999999999999);

  static PosStockValuation compute(List<PosProduct> products) {
    var modal = 0.0;
    var revenue = 0.0;
    var activeCount = 0;
    var posCount = 0;
    var minusCount = 0;
    for (final p in products) {
      if (!p.active) continue;
      activeCount++;
      if (p.stock < 0) {
        minusCount++;
        continue;
      }
      if (p.stock <= 0) continue;
      posCount++;
      final div = unitDivisor(p.unit);
      final units = p.stock / div;
      modal += units * p.cost;
      if (!p.isHiddenInternal) {
        revenue += units * p.price;
      }
    }
    return PosStockValuation(
      totalModalValue: modal.round(),
      totalPotentialRevenue: revenue.round(),
      activeSkuCount: activeCount,
      positiveStockSkuCount: posCount,
      minusSkuCount: minusCount,
    );
  }
}

/// Baris Rekap Laporan Buah Keluar-Masuk per Produk.
class PosStockFlowRow {
  const PosStockFlowRow({
    required this.productId,
    required this.name,
    required this.category,
    required this.unit,
    required this.inKulak,
    required this.outSold,
    required this.outWaste,
    required this.outOther,
    required this.currentStock,
  });

  final String productId;
  final String name;
  final String category;
  final String unit;
  final double inKulak;
  final double outSold;
  final double outWaste;
  final double outOther;
  final double currentStock;

  double get netPeriod => inKulak - outSold - outWaste - outOther;
  bool get hasMove => inKulak > 0 || outSold > 0 || outWaste > 0 || outOther > 0;
  bool get isMinus => currentStock < 0;
}

/// Ringkasan Keuangan Periode (memperbaiki Web Bug #4: Prive & Kulakan Cash tidak double-count Laba Bersih!).
class PosFinancialSummary {
  const PosFinancialSummary({
    required this.txCount,
    required this.omsetGross,
    required this.totalHpp,
    required this.platformFees,
    required this.grossProfit,
    required this.operatingExpenses,
    required this.wasteLossCost,
    required this.priveTotal,
    required this.kulakanCashTotal,
    required this.cashInManualTotal,
    required this.netProfit,
    required this.cashSales,
    required this.qrisSales,
    required this.transferSales,
    required this.piutangUnpaid,
    required this.cfdGross,
    required this.cfdNetProfit,
  });

  final int txCount;
  final int omsetGross;
  final int totalHpp;
  final int platformFees;
  final int grossProfit;
  final int operatingExpenses;
  final int wasteLossCost;
  final int priveTotal;
  final int kulakanCashTotal;
  final int cashInManualTotal;
  final int netProfit;
  final int cashSales;
  final int qrisSales;
  final int transferSales;
  final int piutangUnpaid;
  final int cfdGross;
  final int cfdNetProfit;

  static PosFinancialSummary compute({
    required List<PosTransaction> txs,
    required List<PosExpense> expenses,
    required List<PosWasteLog> wasteLogs,
    required List<PosCfdSession> cfdSessions,
  }) {
    var txCount = 0;
    var omset = 0;
    var hpp = 0;
    var fees = 0;
    var cash = 0;
    var qris = 0;
    var tf = 0;
    var piutang = 0;

    for (final t in txs) {
      if (t.isCancelled) continue;
      txCount++;
      omset += t.total;
      hpp += t.totalCost;
      fees += t.platformFee;
      cash += t.effectiveCashInShift;
      qris += t.effectiveQris;
      tf += t.effectiveTransfer;
      if (t.isUnpaidPiutang) piutang += t.netDue;
    }

    var opExp = 0;
    var prive = 0;
    var kulakCash = 0;
    var cashIn = 0;
    for (final e in expenses) {
      if (e.isVoided) continue;
      if (e.isCashIn) {
        cashIn += e.amount;
      } else if (e.isPrive) {
        prive += e.amount;
      } else if (e.isKulakanCash) {
        kulakCash += e.amount;
      } else {
        opExp += e.amount;
      }
    }

    var wasteLoss = 0;
    for (final w in wasteLogs) {
      if (w.isTrueWaste) wasteLoss += w.lossCost;
    }

    var cfdGross = 0;
    var cfdNet = 0;
    for (final c in cfdSessions) {
      if (!c.isActive) {
        cfdGross += c.grossSales;
        cfdNet += c.netProfit;
      }
    }

    final grossP = omset - hpp - fees;
    // Laba Bersih = Laba Kotor + Laba Bersih CFD - Beban Operasional Murni - Kerugian Buah Rusak
    // (Prive Owner & Kulakan Cash TIDAK mengurangi Laba Bersih agar tidak double-count dengan HPP!)
    final netP = grossP + cfdNet - opExp - wasteLoss;

    return PosFinancialSummary(
      txCount: txCount,
      omsetGross: omset,
      totalHpp: hpp,
      platformFees: fees,
      grossProfit: grossP,
      operatingExpenses: opExp,
      wasteLossCost: wasteLoss,
      priveTotal: prive,
      kulakanCashTotal: kulakCash,
      cashInManualTotal: cashIn,
      netProfit: netP,
      cashSales: cash,
      qrisSales: qris,
      transferSales: tf,
      piutangUnpaid: piutang,
      cfdGross: cfdGross,
      cfdNetProfit: cfdNet,
    );
  }
}

/// Rentang tanggal laporan dalam waktu WIB (disimpan sebagai UTC boundary akurat).
class PosReportPeriod {
  const PosReportPeriod({
    required this.key, // today | yesterday | 7days | month | custom
    required this.label,
    required this.startUtc,
    required this.endUtc,
  });

  final String key;
  final String label;
  final DateTime startUtc;
  final DateTime endUtc;

  bool contains(DateTime dt) {
    final u = dt.toUtc();
    return !u.isBefore(startUtc) && !u.isAfter(endUtc);
  }

  static PosReportPeriod fromKey(
    String key, {
    DateTime? customStartWib,
    DateTime? customEndWib,
  }) {
    final now = nowWib();
    DateTime wibMidnightUtc(int y, int m, int d) =>
        DateTime.utc(y, m, d).subtract(const Duration(hours: 7));
    DateTime wibEndOfDayUtc(int y, int m, int d) =>
        DateTime.utc(y, m, d, 23, 59, 59, 999).subtract(const Duration(hours: 7));

    switch (key) {
      case 'yesterday':
        final y = now.subtract(const Duration(days: 1));
        return PosReportPeriod(
          key: 'yesterday',
          label: 'Kemarin',
          startUtc: wibMidnightUtc(y.year, y.month, y.day),
          endUtc: wibEndOfDayUtc(y.year, y.month, y.day),
        );
      case '7days':
        final s = now.subtract(const Duration(days: 6));
        return PosReportPeriod(
          key: '7days',
          label: '7 Hari',
          startUtc: wibMidnightUtc(s.year, s.month, s.day),
          endUtc: wibEndOfDayUtc(now.year, now.month, now.day),
        );
      case 'month':
        return PosReportPeriod(
          key: 'month',
          label: 'Bulan Ini',
          startUtc: wibMidnightUtc(now.year, now.month, 1),
          endUtc: wibEndOfDayUtc(now.year, now.month, now.day),
        );
      case 'all':
        return PosReportPeriod(
          key: 'all',
          label: 'Semua',
          startUtc: wibMidnightUtc(2020, 1, 1),
          endUtc: wibEndOfDayUtc(now.year, now.month, now.day),
        );
      case 'custom':
        final s = customStartWib ?? now;
        final e = customEndWib ?? now;
        return PosReportPeriod(
          key: 'custom',
          label: '${s.day}/${s.month}–${e.day}/${e.month}',
          startUtc: wibMidnightUtc(s.year, s.month, s.day),
          endUtc: wibEndOfDayUtc(e.year, e.month, e.day),
        );
      default:
        return PosReportPeriod(
          key: 'today',
          label: 'Hari Ini',
          startUtc: wibMidnightUtc(now.year, now.month, now.day),
          endUtc: wibEndOfDayUtc(now.year, now.month, now.day),
        );
    }
  }
}

// ============================================================================
// GELOMBANG 5: VOUCHER PROMO, HADIAH POIN & ANTREAN WA BROADCAST
// ============================================================================

/// Kode Voucher Promo manual (`nf_admin_list_promo_codes` / `nf_promo_codes`).
class PosPromoCode {
  const PosPromoCode({
    required this.id,
    required this.code,
    required this.title,
    this.description = '',
    required this.discountRp,
    this.minSpend = 0,
    this.maxUses = 0,
    this.usedCount = 0,
    this.expiresAt = '',
    this.active = true,
  });

  final String id;
  final String code;
  final String title;
  final String description;
  final int discountRp;
  final int minSpend;
  final int maxUses;
  final int usedCount;
  final String expiresAt;
  final bool active;

  factory PosPromoCode.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosPromoCode(
      id: asStr(m['id']),
      code: asStr(m['code']).toUpperCase(),
      title: asStr(m['title'], 'Promo Voucher'),
      description: asStr(m['description']),
      discountRp: asInt(m['discount_rp'], asInt(m['discountRp'])),
      minSpend: asInt(m['min_spend'], asInt(m['minSpend'])),
      maxUses: asInt(m['max_uses'], asInt(m['maxUses'])),
      usedCount: asInt(m['used_count'], asInt(m['usedCount'])),
      expiresAt: asStr(m['expires_at'], asStr(m['expiresAt'])),
      active: m.containsKey('active') ? asBool(m['active'], true) : true,
    );
  }
}

/// Katalog Hadiah Tukar Poin Member (`nf_point_rewards`).
class PosPointReward {
  const PosPointReward({
    required this.id,
    required this.title,
    this.description = '',
    this.rewardType = 'voucher_rp', // voucher_rp | free_product
    required this.pointsCost,
    this.discountRp = 0,
    this.productId = '',
    this.productName = '',
    this.minSpend = 0,
    this.validDays = 30,
    this.active = true,
  });

  final String id;
  final String title;
  final String description;
  final String rewardType;
  final int pointsCost;
  final int discountRp;
  final String productId;
  final String productName;
  final int minSpend;
  final int validDays;
  final bool active;

  factory PosPointReward.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosPointReward(
      id: asStr(m['id']),
      title: asStr(m['title'], 'Hadiah Poin'),
      description: asStr(m['description']),
      rewardType: asStr(m['reward_type'], asStr(m['rewardType'], 'voucher_rp')),
      pointsCost: asInt(m['points_cost'], asInt(m['pointsCost'], 100)).clamp(1, 9999999),
      discountRp: asInt(m['discount_rp'], asInt(m['discountRp'])),
      productId: asStr(m['product_id'], asStr(m['productId'])),
      productName: asStr(m['product_name'], asStr(m['productName'])),
      minSpend: asInt(m['min_spend'], asInt(m['minSpend'])),
      validDays: asInt(m['valid_days'], asInt(m['validDays'], 30)).clamp(1, 3650),
      active: m.containsKey('active') ? asBool(m['active'], true) : true,
    );
  }
}

/// Antrean Pengiriman WA Auto-Sender (`nf_wa_broadcast_queue`).
class PosWaBroadcastItem {
  const PosWaBroadcastItem({
    required this.id,
    required this.campaignId,
    required this.phone,
    required this.customerName,
    required this.messageText,
    required this.status, // pending | sent | failed | cancelled
    required this.createdAt,
    this.points = 0,
    this.imageUrl = '',
    this.errorMsg = '',
    this.createdBy = '',
    this.sentAt,
  });

  final String id;
  final String campaignId;
  final String phone;
  final String customerName;
  final int points;
  final String messageText;
  final String imageUrl;
  final String status;
  final String errorMsg;
  final String createdBy;
  final DateTime createdAt;
  final DateTime? sentAt;

  bool get isPending => status == 'pending';
  bool get isSent => status == 'sent';

  factory PosWaBroadcastItem.fromRow(Map<String, dynamic> raw) {
    final m = unwrapNfRow(raw);
    return PosWaBroadcastItem(
      id: asStr(m['id']),
      campaignId: asStr(m['campaign_id'], asStr(m['campaignId'])),
      phone: normalizePhoneId(asStr(m['phone'])),
      customerName: asStr(m['customer_name'], asStr(m['customerName'], 'Pelanggan')),
      points: asInt(m['points']),
      messageText: asStr(m['message_text'], asStr(m['messageText'])),
      imageUrl: asStr(m['image_url'], asStr(m['imageUrl'])),
      status: asStr(m['status'], 'pending'),
      errorMsg: asStr(m['error_msg'], asStr(m['errorMsg'])),
      createdBy: asStr(m['created_by'], asStr(m['createdBy'])),
      createdAt: asDateTime(m['created_at'] ?? m['createdAt']),
      sentAt: (m['sent_at'] ?? m['sentAt']) != null ? asDateTime(m['sent_at'] ?? m['sentAt']) : null,
    );
  }
}


/// Daftar lengkap 11 izin aksi rinci POS yang disinkronkan real-time dari NutriFresh Office (`nf_office_config.data.customRoles`).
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

/// Izin bawaan kompatibel mundur: untuk Kasir & staf biasa, `kasir_on_phone` default MATI agar login di HP
/// langsung fokus pada Mode Operasional (Pesanan & Stok) tanpa mengganggu meja PC Kasir.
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

/// Definisi Jabatan/Role POS dari `nf_office_config.data.customRoles`.
class PosCustomRole {
  const PosCustomRole({
    required this.name,
    required this.tabs,
    required this.permissions,
  });

  final String name;
  final List<String> tabs;
  final List<String> permissions;

  bool allowsTab(String tabKey) {
    final k = tabKey.trim().toLowerCase();
    return tabs.any((t) => t.trim().toLowerCase() == k);
  }

  bool allowsPermission(String permKey) {
    final k = permKey.trim().toLowerCase();
    return permissions.any((p) => p.trim().toLowerCase() == k);
  }

  factory PosCustomRole.fromMap(Map<String, dynamic> m) {
    final roleName = asStr(m['name'], 'Staf');
    final rawTabs = m['tabs'] is List ? (m['tabs'] as List) : const [];
    final tabs = rawTabs
        .map((e) => '$e'.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    final hasExplicitPerms = m.containsKey('permissions') && m['permissions'] is List;
    final perms = hasExplicitPerms
        ? (m['permissions'] as List)
            .map((e) => '$e'.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : defaultPosPermissionsForRoleName(roleName);
    return PosCustomRole(
      name: roleName,
      tabs: tabs,
      permissions: perms,
    );
  }
}
