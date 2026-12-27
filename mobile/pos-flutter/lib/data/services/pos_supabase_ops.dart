part of 'pos_supabase_service.dart';

/// Layanan Supabase Gelombang 4: Stok Penuh, Smart Purchase, Waste, Dapur, Mutasi Cabang,
/// Event CFD, Keep/Garansi Durian, Retur/VOID Nota, Piutang, Kartu Stok & Audit Trail.
extension PosSupabaseOps on PosSupabaseService {
  // === FETCH OPERASIONAL & LAPORAN ===

  Future<List<PosPurchase>> fetchPurchases(String branchId, {int limit = 250}) async {
    try {
      final res = await _db
          .from('nf_purchases')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('purchase_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosPurchase.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosWasteLog>> fetchWasteLogs(String branchId, {int limit = 200}) async {
    try {
      final res = await _db
          .from('nf_waste_logs')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('waste_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosWasteLog.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosSupplyUsage>> fetchSupplyUsages(String branchId, {int limit = 150}) async {
    try {
      final res = await _db
          .from('nf_supply_usages')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('usage_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosSupplyUsage.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosShiftLog>> fetchShiftLogs(String branchId, {int limit = 80}) async {
    try {
      final res = await _db
          .from('nf_shift_logs')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('closed_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosShiftLog.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosSupplier>> fetchSuppliers() async {
    try {
      final res = await _db
          .from('nf_suppliers')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('name');
      return (res as List)
          .whereType<Map>()
          .map((e) => PosSupplier.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosStockTransfer>> fetchStockTransfers({int limit = 80}) async {
    try {
      final res = await _db
          .from('nf_stock_transfers')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosStockTransfer.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosCfdSession>> fetchCfdSessions(String branchId, {int limit = 40}) async {
    try {
      final res = await _db
          .from('nf_cfd_sessions')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('event_date', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosCfdSession.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosDurianHold>> fetchDurianHolds(String branchId, {int limit = 100}) async {
    try {
      final res = await _db
          .from('nf_durian_holds')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('branch_id', branchId)
          .order('updated_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosDurianHold.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<PosAuditLog>> fetchAuditLogs({int limit = 150}) async {
    try {
      final res = await _db
          .from('nf_audit_logs')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosAuditLog.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Kartu stok per produk via RPC `nf_get_stock_card`.
  Future<List<PosStockMovement>> fetchStockCardRpc(
    String productId, {
    int limit = 120,
  }) async {
    try {
      final res = await _db.rpc(
        'nf_get_stock_card',
        params: {
          'p_product_id': productId,
          'p_limit': limit.clamp(1, 300),
          'p_tenant_id': PosConfig.tenantId,
        },
      );
      if (res is List) {
        return res
            .whereType<Map>()
            .map((e) => PosStockMovement.fromRow(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Log mutasi buah keluar-masuk dari server via RPC `nf_get_stock_movements_report`.
  Future<({List<PosStockMovement> rows, bool missingRpc})> fetchStockMovementsReportRpc({
    DateTime? startUtc,
    DateTime? endUtc,
    String branchId = '',
    String productId = '',
    int limit = 500,
  }) async {
    try {
      final res = await _db.rpc(
        'nf_get_stock_movements_report',
        params: {
          'p_start': startUtc?.toUtc().toIso8601String(),
          'p_end': endUtc?.toUtc().toIso8601String(),
          'p_branch_id': branchId,
          'p_product_id': productId,
          'p_limit': limit.clamp(1, 1500),
          'p_tenant_id': PosConfig.tenantId,
        },
      );
      List<dynamic> rawList = const [];
      if (res is List) {
        rawList = res;
      } else if (res is Map && res['rows'] is List) {
        rawList = res['rows'] as List;
      }
      return (
        rows: rawList
            .whereType<Map>()
            .map((e) => PosStockMovement.fromRow(Map<String, dynamic>.from(e)))
            .toList(),
        missingRpc: false,
      );
    } catch (e) {
      final msg = '$e';
      final missing = msg.contains('PGRST202') ||
          msg.contains('42883') ||
          msg.contains('nf_get_stock_movements_report');
      return (rows: const <PosStockMovement>[], missingRpc: missing);
    }
  }

  // === UPLOAD MEDIA PRODUK / FAKTUR KULAKAN ===

  Future<String> uploadPosMedia(
    Uint8List bytes, {
    required String folder,
    required String filePrefix,
  }) async {
    final isBanner = folder == 'banners';
    final isProduct = folder == 'products';
    final compressed = await PosImageCompressor.compressForUpload(
      bytes,
      maxDimension: isProduct ? 800 : (isBanner ? 1080 : 960),
      initialQuality: isProduct ? 80 : 78,
      maxBytes: isBanner ? 320 * 1024 : (isProduct ? 180 * 1024 : 220 * 1024),
      preserveTransparency: isBanner,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final clean = filePrefix.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final path = '${PosConfig.tenantId}/$folder/${clean}_$ts.${compressed.ext}';
    await _db.storage.from(PosConfig.storageBucket).uploadBinary(
          path,
          compressed.bytes,
          fileOptions: FileOptions(contentType: compressed.contentType, upsert: true),
        );
    return _db.storage.from(PosConfig.storageBucket).getPublicUrl(path);
  }

  // === CRUD PRODUK (MENJAGA STOK MINUS & FOTO LAMA!) ===

  /// Simpan atau perbarui produk master + overlay cabang.
  /// - Memperbaiki Web Bug #2: saat edit produk existing (`isNew == false`), stok minus cabang
  ///   TIDAK pernah ditimpa 0! Perubahan stok selalu melewati `nf_adjust_stock_atomic`.
  /// - Memperbaiki Web Bug #7: foto `img_url` lama dipertahankan utuh bila user tidak mengunggah foto baru.
  Future<PosProduct> saveProductMaster({
    required PosProduct product,
    required bool isNew,
    required String branchId,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final merged = Map<String, dynamic>.from(product.rawData);
    merged['id'] = product.id;
    merged['name'] = product.name.trim();
    merged['category'] = product.category.trim();
    merged['unit'] = product.unit.trim().isEmpty ? 'Gram' : product.unit.trim();
    merged['barcode'] = product.barcode.trim();
    merged['price'] = product.price;
    merged['cost'] = product.cost;
    merged['minStock'] = product.minStock;
    merged['active'] = product.active;
    merged['img'] = product.imgUrl;
    merged['imgUrl'] = product.imgUrl;
    merged['isDynamicPrice'] = product.isDynamicPrice;
    merged['bundleQty'] = product.bundleQty;
    merged['bundlePrice'] = product.bundlePrice;
    merged['resellerPrice'] = product.resellerPrice;
    merged['employeePrice'] = product.employeePrice;
    merged['priceNote'] = product.priceNote;
    merged['isObral'] = product.isObral;
    merged['originalPrice'] = product.originalPrice;
    merged['lowStockRequested'] = product.lowStockRequested;
    merged['lowStockNote'] = product.lowStockNote;
    merged['lowStockRequestedBy'] = product.lowStockRequestedBy;
    merged['juiceRecipe'] = product.juiceRecipe.map((e) => e.toJson()).toList();
    merged['parcelRecipe'] = product.parcelRecipe.map((e) => e.toJson()).toList();
    if (isNew) {
      merged['stock'] = product.stock;
      merged['createdAt'] = nowIso;
    }
    merged['updatedAt'] = nowIso;

    if (isNew) {
      await _db.from('nf_inventory').upsert({
        'id': product.id,
        'tenant_id': PosConfig.tenantId,
        'name': merged['name'],
        'category': merged['category'],
        'unit': merged['unit'],
        'barcode': merged['barcode'],
        'price': product.price,
        'cost': product.cost,
        'stock': product.stock,
        'min_stock': product.minStock,
        'active': product.active,
        'img_url': product.imgUrl.isEmpty ? null : product.imgUrl,
        'data': merged,
        'updated_at': nowIso,
      });
      try {
        await _db.from('nf_branch_inventory').upsert({
          'id': '${branchId}__${product.id}',
          'tenant_id': PosConfig.tenantId,
          'branch_id': branchId,
          'product_id': product.id,
          'stock': product.stock,
          'min_stock': product.minStock,
          'cost': product.cost,
          'price_override': 0,
          'active': product.active,
          'updated_at': nowIso,
        });
      } catch (_) {}
    } else {
      // Edit produk existing: JANGAN timpa kolom `stock` agar saldo stok minus/live tetap akurat!
      await _db.from('nf_inventory').update({
        'name': merged['name'],
        'category': merged['category'],
        'unit': merged['unit'],
        'barcode': merged['barcode'],
        'price': product.price,
        'cost': product.cost,
        'min_stock': product.minStock,
        'active': product.active,
        'img_url': product.imgUrl.isEmpty ? null : product.imgUrl,
        'data': merged,
        'updated_at': nowIso,
      }).eq('tenant_id', PosConfig.tenantId).eq('id', product.id);

      try {
        await _db.from('nf_branch_inventory').update({
          'min_stock': product.minStock,
          'cost': product.cost,
          'active': product.active,
          'updated_at': nowIso,
        }).eq('tenant_id', PosConfig.tenantId)
            .eq('branch_id', branchId)
            .eq('product_id', product.id);
      } catch (_) {}
    }

    return product.copyWith(rawData: merged);
  }

  /// Hapus produk dari master `nf_inventory` & stok cabang `nf_branch_inventory`.
  Future<void> deleteProductMaster(String productId) async {
    try {
      await _db
          .from('nf_branch_inventory')
          .delete()
          .eq('tenant_id', PosConfig.tenantId)
          .eq('product_id', productId);
    } catch (_) {}
    await _db
        .from('nf_inventory')
        .delete()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', productId);
  }

  // === PENYESUAIAN STOK ATOMIK (SINGLE & BATCH) ===

  Future<Map<String, dynamic>> adjustStockAtomicRpc({
    required String productId,
    required double deltaQty,
    double? newUnitCost,
    required String reason,
    String? refId,
    required String actor,
    required String branchId,
    bool preventNegative = false,
    String sourceMode = 'display',
  }) async {
    final num cleanDelta = (deltaQty - deltaQty.round()).abs() < 0.0001
        ? deltaQty.round()
        : double.parse(deltaQty.toStringAsFixed(3));
    final res = await _db.rpc(
      'nf_adjust_stock_atomic',
      params: {
        'p_product_id': productId,
        'p_delta_qty': cleanDelta,
        'p_new_unit_cost': (newUnitCost != null && newUnitCost > 0) ? newUnitCost : null,
        'p_reason': reason,
        'p_ref_id': refId,
        'p_actor': actor,
        'p_prevent_negative': preventNegative,
        'p_tenant_id': PosConfig.tenantId,
        'p_branch_id': branchId,
        'p_source_mode': sourceMode,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<Map<String, dynamic>> moveToOlahanRpc({
    required String productId,
    required double olahanQty,
    double wasteQty = 0,
    required String reason,
    String? refId,
    required String actor,
    required String branchId,
  }) async {
    final res = await _db.rpc(
      'nf_move_to_olahan',
      params: {
        'p_product_id': productId,
        'p_olahan_qty': olahanQty,
        'p_waste_qty': wasteQty,
        'p_reason': reason,
        'p_ref_id': refId,
        'p_actor': actor,
        'p_branch_id': branchId,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<List<Map<String, dynamic>>> batchAdjustStockAtomicRpc({
    required List<Map<String, dynamic>> items,
    required String reason,
    String? refId,
    required String actor,
    required String branchId,
    bool preventNegative = false,
  }) async {
    final clean = items
        .map((it) {
          final rawDelta = asDouble(it['delta_qty'] ?? it['deltaQty']);
          final num cleanDelta = (rawDelta - rawDelta.round()).abs() < 0.0001
              ? rawDelta.round()
              : double.parse(rawDelta.toStringAsFixed(3));
          final srcMode = asStr(it['source_mode'] ?? it['sourceMode']);
          return <String, dynamic>{
            'product_id': asStr(it['product_id'], asStr(it['productId'])),
            'delta_qty': cleanDelta,
            if (asDouble(it['new_unit_cost'] ?? it['newUnitCost']) > 0)
              'new_unit_cost': asDouble(it['new_unit_cost'] ?? it['newUnitCost']),
            if (asStr(it['reason']).isNotEmpty) 'reason': asStr(it['reason']),
            if (srcMode.isNotEmpty) 'source_mode': srcMode,
          };
        })
        .toList();
    final res = await _db.rpc(
      'nf_batch_adjust_stock_atomic',
      params: {
        'p_items': clean,
        'p_reason': reason,
        'p_ref_id': refId,
        'p_actor': actor,
        'p_prevent_negative': preventNegative,
        'p_tenant_id': PosConfig.tenantId,
        'p_branch_id': branchId,
      },
    );
    if (res is List) {
      return res.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  // === FAKTUR KULAKAN / SMART PURCHASE ===

  Future<PosPurchase> savePurchaseRecord(PosPurchase rec) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = <String, dynamic>{
      ...rec.rawData,
      'id': rec.id,
      'date': rec.date.toUtc().toIso8601String(),
      'branchId': rec.branchId,
      'staffName': rec.staffName,
      'supplierName': rec.supplierName,
      'invoiceNo': rec.invoiceNo,
      'productId': rec.productId,
      'productName': rec.productName,
      'qty': rec.qty.round(),
      'unit': rec.unit,
      'unitCost': rec.unitCost.round(),
      'totalCost': rec.totalCost,
      'items': rec.items.map((e) => e.toJson()).toList(),
      'cashFromDrawer': rec.cashFromDrawer,
      'transferByOwner': rec.transferByOwner,
      'tempoAmount': rec.tempoAmount,
      'paymentStatus': rec.paymentStatus,
      'pricingStatus': rec.pricingStatus,
      if (rec.verifiedBy.isNotEmpty) 'verifiedBy': rec.verifiedBy,
      if (rec.verifiedAt != null) 'verifiedAt': rec.verifiedAt!.toUtc().toIso8601String(),
      'dueDate': rec.dueDate,
      'paidDate': (!rec.isPendingOwner && rec.tempoAmount == 0) ? (rec.paidDate?.toUtc().toIso8601String() ?? nowIso) : null,
      'invoicePhotoUrl': rec.invoicePhotoUrl,
      'paymentProofUrl': rec.paymentProofUrl,
      'rejectPhotoUrl': rec.rejectPhotoUrl,
      'rejectNote': rec.rejectNote,
      'status': rec.status,
      'updatedAt': nowIso,
    };
    await _db.from('nf_purchases').upsert({
      'id': rec.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': rec.branchId,
      'purchase_date': rec.date.toUtc().toIso8601String(),
      'supplier_name': rec.supplierName,
      'product_id': rec.productId,
      'total_cost': rec.totalCost,
      'payment_status': rec.paymentStatus,
      'due_date': rec.dueDate == '-' ? null : rec.dueDate,
      'data': data,
      'updated_at': nowIso,
    });
    return PosPurchase.fromRow({'id': rec.id, 'branch_id': rec.branchId, 'data': data});
  }

  Future<void> bridgeTempoPurchaseToOfficeRpc({
    required String purchaseId,
    required String supplierName,
    required int amount,
    required String dueDate,
    required String note,
    required String staffName,
    required String branchId,
  }) async {
    try {
      await _db.rpc(
        'nf_bridge_tempo_purchase_to_office',
        params: {
          'p_purchase_id': purchaseId,
          'p_supplier_name': supplierName,
          'p_amount': amount,
          'p_due_date': dueDate,
          'p_note': note,
          'p_staff_name': staffName,
          'p_tenant_id': PosConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  Future<void> bridgeSettleTempoSyncRpc({
    required String purchaseId,
    required String actorName,
    required String branchId,
  }) async {
    await _db.rpc(
      'nf_bridge_settle_tempo_sync',
      params: {
        'p_purchase_id': purchaseId,
        'p_actor_name': actorName,
        'p_tenant_id': PosConfig.tenantId,
        'p_branch_id': branchId,
      },
    );
  }

  Future<void> markPurchaseSettled(PosPurchase rec) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(rec.rawData);
    data['paymentStatus'] = 'Lunas';
    data['tempoAmount'] = 0;
    data['paidDate'] = nowIso;
    data['updatedAt'] = nowIso;
    await _db.from('nf_purchases').update({
      'payment_status': 'Lunas',
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', rec.id);
  }

  Future<void> markPurchaseVoided(PosPurchase rec, {required String reason, required String actor}) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(rec.rawData);
    data['status'] = 'voided';
    data['voidReason'] = reason;
    data['voidedBy'] = actor;
    data['voidedAt'] = nowIso;
    await _db.from('nf_purchases').update({
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', rec.id);

    // Sinkron VOID otomatis ke Hutang Supplier & Buku Kas NutriFresh Office (selaras Web POS!)
    try {
      final dbtId = 'DBT-${rec.id}';
      final dbtRows = await _db
          .from('nf_office_debts')
          .select('id, data')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', dbtId)
          .limit(1);
      if (dbtRows.isNotEmpty) {
        final rawDbt = Map<String, dynamic>.from(dbtRows.first);
        final dData = rawDbt['data'] is Map
            ? Map<String, dynamic>.from(rawDbt['data'] as Map)
            : <String, dynamic>{};
        dData['status'] = 'VOID';
        dData['voidReason'] = 'VOID Kulakan POS (${rec.id}): $reason';
        dData['voidedBy'] = actor;
        dData['voidedAt'] = nowIso;
        await _db.from('nf_office_debts').update({
          'status': 'VOID',
          'data': dData,
          'updated_at': nowIso,
        }).eq('tenant_id', PosConfig.tenantId).eq('id', dbtId);
      }
    } catch (_) {}

    try {
      final stlId = 'STL-PUR-${rec.id}';
      final stlRows = await _db
          .from('nf_office_cashbook')
          .select('id, data')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', stlId)
          .limit(1);
      if (stlRows.isNotEmpty) {
        final rawStl = Map<String, dynamic>.from(stlRows.first);
        final sData = rawStl['data'] is Map
            ? Map<String, dynamic>.from(rawStl['data'] as Map)
            : <String, dynamic>{};
        sData['status'] = 'voided';
        sData['voidReason'] = 'VOID Kulakan POS (${rec.id}): $reason';
        sData['voidedBy'] = actor;
        sData['voidedAt'] = nowIso;
        await _db.from('nf_office_cashbook').update({
          'data': sData,
          'updated_at': nowIso,
        }).eq('tenant_id', PosConfig.tenantId).eq('id', stlId);
      }
    } catch (_) {}
  }

  // === WASTE & PEMAKAIAN BAHAN ===

  Future<PosWasteLog> saveWasteLogRecord(PosWasteLog log) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final act = log.actionType.trim().isNotEmpty ? log.actionType.trim() : log.reason;
    final data = <String, dynamic>{
      ...log.rawData,
      'id': log.id,
      'date': log.date.toUtc().toIso8601String(),
      'branchId': log.branchId,
      'productId': log.productId,
      'productName': log.productName,
      'unit': log.unit,
      'qty': log.qty.round(),
      'totalLoss': log.lossCost,
      'lossCost': log.lossCost,
      'reason': log.reason,
      'actionType': act,
      if (log.logCategory.isNotEmpty) 'logCategory': log.logCategory,
      'staffName': log.staffName,
      'cashier': log.staffName,
      'status': log.status,
      if (log.recipeSnapshot.isNotEmpty) ...{
        'recipeSnapshot': log.recipeSnapshot.map((e) => e.toJson()).toList(),
        'recipeComponents': log.recipeSnapshot.map((e) => e.toJson()).toList(),
      },
      'updatedAt': nowIso,
    };
    await _db.from('nf_waste_logs').upsert({
      'id': log.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': log.branchId,
      'waste_date': log.date.toUtc().toIso8601String(),
      'product_id': log.productId,
      'product_name': log.productName,
      'qty': log.qty.round(),
      'loss_cost': log.lossCost,
      'data': data,
      'updated_at': nowIso,
    });
    return PosWasteLog.fromRow({'id': log.id, 'branch_id': log.branchId, 'data': data});
  }

  Future<void> markWasteLogVoided(PosWasteLog log, {required String reason, required String actor}) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(log.rawData);
    data['status'] = 'voided';
    data['voidReason'] = reason;
    data['voidedBy'] = actor;
    data['voidedAt'] = nowIso;
    await _db.from('nf_waste_logs').update({
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', log.id);
  }

  Future<PosSupplyUsage> saveSupplyUsageRecord(PosSupplyUsage u) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = {
      'id': u.id,
      'date': u.date.toUtc().toIso8601String(),
      'branchId': u.branchId,
      'itemId': u.itemId,
      'itemName': u.itemName,
      'unit': u.unit,
      'qty': u.qty.round(),
      'note': u.note,
      'staffName': u.staffName,
      'updatedAt': nowIso,
    };
    await _db.from('nf_supply_usages').upsert({
      'id': u.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': u.branchId,
      'usage_date': u.date.toUtc().toIso8601String(),
      'item_id': u.itemId,
      'item_name': u.itemName,
      'qty': u.qty.round(),
      'data': data,
      'updated_at': nowIso,
    });
    return u;
  }

  Future<void> markSupplyUsageVoided(
    PosSupplyUsage u, {
    required String reason,
    required String actor,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(u.rawData);
    data['id'] = u.id;
    data['status'] = 'voided';
    data['voidReason'] = reason;
    data['voidedBy'] = actor;
    data['voidedAt'] = nowIso;
    await _db.from('nf_supply_usages').update({
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', u.id);
  }

  /// Tandai Laporan Tutup Shift sebagai VOID + sinkron VOID setoran shift di Buku Kas Office (`CB-SHF-<id>`).
  Future<bool> markShiftLogVoided(
    PosShiftLog log, {
    required String reason,
    required String actor,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(
      log.rawData.isNotEmpty ? log.rawData : log.toDataJson(),
    );
    data['id'] = log.id;
    data['recordStatus'] = 'voided';
    data['voidReason'] = reason;
    data['voidedBy'] = actor;
    data['voidedAt'] = nowIso;
    await _db.from('nf_shift_logs').update({
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', log.id);

    var officeVoided = false;
    try {
      final cbId = 'CB-SHF-${log.id}';
      final cbRows = await _db
          .from('nf_office_cashbook')
          .select('id, data')
          .eq('tenant_id', PosConfig.tenantId)
          .eq('id', cbId)
          .limit(1);
      if (cbRows.isNotEmpty) {
        final rawCb = Map<String, dynamic>.from(cbRows.first);
        final cData = rawCb['data'] is Map
            ? Map<String, dynamic>.from(rawCb['data'] as Map)
            : <String, dynamic>{};
        cData['status'] = 'voided';
        cData['voidReason'] = 'VOID Tutup Kasir (${log.id}): $reason';
        cData['voidedBy'] = actor;
        cData['voidedAt'] = nowIso;
        await _db.from('nf_office_cashbook').update({
          'data': cData,
          'updated_at': nowIso,
        }).eq('tenant_id', PosConfig.tenantId).eq('id', cbId);
        officeVoided = true;
      }
    } catch (_) {}
    return officeVoided;
  }

  // === VOID EXPENSE, VOID NOTA, RETUR & PELUNASAN PIUTANG ===

  Future<void> markExpenseVoided(PosExpense exp, {required String reason, required String actor}) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(exp.rawData);
    data['id'] = exp.id;
    data['status'] = 'voided';
    data['voidReason'] = reason;
    data['voidedBy'] = actor;
    data['voidedAt'] = nowIso;
    await _db.from('nf_expenses').update({
      'data': data,
      'updated_at': nowIso,
    }).eq('tenant_id', PosConfig.tenantId).eq('id', exp.id);
  }

  Future<void> updateTransactionRecord(
    PosTransaction tx, {
    required Map<String, dynamic> patch,
    String? newStatus,
    int? newTotal,
    int? newProfit,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = Map<String, dynamic>.from(tx.rawData);
    data.addAll(patch);
    data['id'] = tx.id;
    data['updatedAt'] = nowIso;
    final row = <String, dynamic>{
      'data': data,
      'updated_at': nowIso,
      if (newStatus != null) 'status': newStatus,
      if (newTotal != null) 'total': newTotal,
      if (newProfit != null) 'profit': newProfit,
    };
    await _db
        .from('nf_transactions')
        .update(row)
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', tx.id);
  }

  Future<void> voidMemberTxRpc({
    required String memberPhone,
    required String txId,
    required int pointsRedeemed,
    required int pointsEarned,
    required String voucherId,
    required String actor,
  }) async {
    final norm = normalizePhoneId(memberPhone);
    if (norm.length < 10) return;
    try {
      await _db.rpc(
        'nf_pos_void_member_tx',
        params: {
          'p_member_phone': norm,
          'p_tx_id': txId,
          'p_points_redeemed': pointsRedeemed.clamp(0, 9999999),
          'p_points_earned': pointsEarned.clamp(0, 9999999),
          'p_voucher_id': voucherId,
          'p_actor': actor,
          'p_tenant_id': PosConfig.tenantId,
        },
      );
    } catch (_) {}
  }

  Future<void> bridgeSettlePiutangSyncRpc({
    required String txId,
    required String paidMethod,
    required String actorName,
  }) async {
    try {
      await _db.rpc(
        'nf_bridge_settle_piutang_sync',
        params: {
          'p_tx_id': txId,
          'p_paid_method': paidMethod,
          'p_actor_name': actorName,
          'p_tenant_id': PosConfig.tenantId,
        },
      );
    } catch (_) {}
  }

  // === MUTASI STOK ANTAR CABANG ===

  Future<Map<String, dynamic>> createStockTransferRpc({
    required String fromBranchId,
    required String toBranchId,
    required String mode, // send | request | instant
    required List<PosStockTransferItem> items,
    required String note,
    required String actor,
  }) async {
    final res = await _db.rpc(
      'nf_create_stock_transfer',
      params: {
        'p_from_branch_id': fromBranchId.trim().toLowerCase(),
        'p_to_branch_id': toBranchId.trim().toLowerCase(),
        'p_mode': mode.trim().toLowerCase(),
        'p_items': items.map((e) => e.toJson()).toList(),
        'p_note': note.trim(),
        'p_actor': actor,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<void> dispatchRequestedTransferRpc({
    required String transferId,
    required String actor,
  }) async {
    await _db.rpc(
      'nf_dispatch_requested_transfer',
      params: {
        'p_transfer_id': transferId,
        'p_actor': actor,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  Future<void> receiveStockTransferRpc({
    required String transferId,
    required List<PosStockTransferItem> receivedItems,
    required String note,
    required String actor,
  }) async {
    await _db.rpc(
      'nf_receive_stock_transfer',
      params: {
        'p_transfer_id': transferId,
        'p_received_items': receivedItems.map((e) => e.toJson()).toList(),
        'p_note': note.trim(),
        'p_actor': actor,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  Future<void> cancelStockTransferRpc({
    required String transferId,
    required String reason,
    required String actor,
  }) async {
    await _db.rpc(
      'nf_cancel_stock_transfer',
      params: {
        'p_transfer_id': transferId,
        'p_reason': reason.trim(),
        'p_actor': actor,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  // === EVENT CFD, KEEP/GARANSI DURIAN, SUPPLIER & AUDIT LOG ===

  Future<PosCfdSession> saveCfdSessionRecord(PosCfdSession s) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = <String, dynamic>{
      ...s.rawData,
      'id': s.id,
      'branchId': s.branchId,
      'title': s.title,
      'eventDate': s.eventDate,
      'crew': s.crew,
      'status': s.status,
      'items': s.items.map((e) => e.toJson()).toList(),
      'cashTotal': s.cashTotal,
      'qrisTotal': s.qrisTotal,
      'expenseTotal': s.expenseTotal,
      'estHpp': s.estHpp,
      'estRevenue': s.estRevenue,
      'netProfit': s.netProfit,
      'closeNote': s.closeNote,
      if (s.departedAt != null) 'departedAt': s.departedAt!.toUtc().toIso8601String(),
      if (s.closedAt != null) 'closedAt': s.closedAt!.toUtc().toIso8601String(),
      'updatedAt': nowIso,
    };
    await _db.from('nf_cfd_sessions').upsert({
      'id': s.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': s.branchId,
      'event_date': s.eventDate,
      'title': s.title,
      'status': s.status,
      'cash_total': s.cashTotal,
      'qris_total': s.qrisTotal,
      'expense_total': s.expenseTotal,
      'est_hpp': s.estHpp,
      'net_profit': s.netProfit,
      'data': data,
      'updated_at': nowIso,
    });
    return PosCfdSession.fromRow({'id': s.id, 'branch_id': s.branchId, 'data': data});
  }

  Future<void> bridgeCfdToOfficeRpc({
    required String cfdId,
    required int cashAmount,
    required int qrisAmount,
    required int expenseAmount,
    required String note,
    required String staffName,
    required String entryDate,
    required String branchId,
  }) async {
    try {
      await _db.rpc(
        'nf_bridge_cfd_to_office',
        params: {
          'p_cfd_id': cfdId,
          'p_cash_amount': cashAmount,
          'p_qris_amount': qrisAmount,
          'p_expense_amount': expenseAmount,
          'p_note': note,
          'p_staff_name': staffName,
          'p_entry_date': entryDate,
          'p_tenant_id': PosConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  Future<PosDurianHold> saveDurianHoldRecord(PosDurianHold h) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = <String, dynamic>{
      ...h.rawData,
      'id': h.id,
      'branchId': h.branchId,
      'holdType': h.holdType,
      'customerName': h.customerName,
      'customerPhone': h.customerPhone,
      'itemLabel': h.itemLabel,
      'weightGram': h.weightGram,
      'totalPrice': h.totalPrice,
      'paymentStatus': h.paymentStatus,
      'pickupEst': h.pickupEst,
      'note': h.note,
      'status': h.status,
      'createdAt': h.createdAt.toUtc().toIso8601String(),
      'createdBy': h.createdBy,
      if (h.resolvedBy.isNotEmpty) 'resolvedBy': h.resolvedBy,
      if (h.resolvedAt != null) 'resolvedAt': h.resolvedAt!.toUtc().toIso8601String(),
      'updatedAt': nowIso,
    };
    await _db.from('nf_durian_holds').upsert({
      'id': h.id,
      'tenant_id': PosConfig.tenantId,
      'branch_id': h.branchId,
      'hold_type': h.holdType,
      'customer_name': h.customerName,
      'customer_phone': h.customerPhone,
      'item_label': h.itemLabel,
      'weight_gram': h.weightGram,
      'total_price': h.totalPrice,
      'payment_status': h.paymentStatus,
      'status': h.status,
      'pickup_est': h.pickupEst,
      'data': data,
      'updated_at': nowIso,
    });
    return PosDurianHold.fromRow({'id': h.id, 'branch_id': h.branchId, 'data': data});
  }

  Future<PosSupplier> saveSupplierRecord({
    String? id,
    required String name,
    String phone = '',
    String address = '',
    String note = '',
    String picName = '',
    String commodities = '',
    String bankName = '',
    String bankAccount = '',
    String bankHolder = '',
    Map<String, dynamic> existingRawData = const {},
  }) async {
    final docId = (id != null && id.isNotEmpty) ? id : generatePosId('SUP');
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final normPhone = normalizePhoneId(phone);
    final data = <String, dynamic>{
      ...existingRawData,
      'id': docId,
      'name': name.trim(),
      'phone': normPhone,
      'address': address.trim(),
      'note': note.trim(),
      'picName': picName.trim(),
      'commodity': commodities.trim(),
      'commodities': commodities.trim(),
      'bankName': bankName.trim(),
      'bankAccount': bankAccount.trim(),
      'bankHolder': bankHolder.trim(),
      'updatedAt': nowIso,
    };
    await _db.from('nf_suppliers').upsert({
      'id': docId,
      'tenant_id': PosConfig.tenantId,
      'name': name.trim(),
      'phone': normPhone,
      'data': data,
      'updated_at': nowIso,
    });
    return PosSupplier.fromRow({'id': docId, 'name': name.trim(), 'phone': normPhone, 'data': data});
  }

  Future<void> deleteSupplierRecord(String id) async {
    await _db
        .from('nf_suppliers')
        .delete()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', id);
  }

  /// Bridge Prive Buah (Ambil ke Rumah Owner) ke Office.
  Future<void> bridgePriveToOfficeRpc({
    required String refId,
    required String priveKind,
    required int amount,
    required String note,
    required String staffName,
    required String entryDate,
    required String branchId,
  }) async {
    try {
      await _db.rpc(
        'nf_bridge_prive_to_office',
        params: {
          'p_ref_id': refId,
          'p_prive_kind': priveKind,
          'p_amount': amount,
          'p_note': note,
          'p_staff_name': staffName,
          'p_entry_date': entryDate,
          'p_tenant_id': PosConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }

  // === GELOMBANG 5: MEMBER, RESELLER, VOUCHER PROMO, HADIAH POIN, WA BROADCAST & MAINTENANCE ===

  Future<PosMember> saveMemberRecord({
    String? id,
    required String name,
    required String phone,
    String email = '',
    String tier = 'Fresh',
    int points = 0,
    Map<String, dynamic> existingRawData = const {},
  }) async {
    final norm = normalizePhoneId(phone);
    final docId = (id != null && id.isNotEmpty) ? id : 'MEM-$norm';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final existingCode = asStr(existingRawData['memberCode'], asStr(existingRawData['member_code']));
    final memberCode = existingCode.isNotEmpty
        ? existingCode
        : 'MEM-${norm.length >= 6 ? norm.substring(norm.length - 6) : norm}';
    // Preservasi seluruh metadata JSONB bawaan Web/Customer (joined, visits, totalSpend, activeVouchers, pinHash, dll.)
    final data = <String, dynamic>{
      ...existingRawData,
      'id': docId,
      'name': name.trim(),
      'phone': norm,
      'email': email.trim().toLowerCase(),
      'tier': tier,
      'points': points,
      'memberCode': memberCode,
      'isGuest': asBool(existingRawData['isGuest'], false),
      'updatedAt': nowIso,
    };
    await _db.from('nf_members').upsert({
      'id': docId,
      'tenant_id': PosConfig.tenantId,
      'phone': norm,
      'email': email.trim().toLowerCase(),
      'name': name.trim(),
      'points': points,
      'tier': tier,
      'member_code': memberCode,
      'data': data,
      'updated_at': nowIso,
    });
    return PosMember.fromRow({'id': docId, 'data': data});
  }

  Future<void> staffResetMemberPinRpc({
    required String memberPhone,
    required String newPin,
    required String actorName,
  }) async {
    await _db.rpc(
      'nf_staff_reset_member_pin',
      params: {
        'p_member_phone': normalizePhoneId(memberPhone),
        'p_new_pin': newPin.trim(),
        'p_actor_name': actorName,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  Future<PosReseller> saveResellerRecord({
    String? id,
    required String name,
    required String shopName,
    required String phone,
    String address = '',
    String status = 'Aktif',
    Map<String, dynamic> existingRawData = const {},
  }) async {
    final docId = (id != null && id.isNotEmpty) ? id : generatePosId('RSL');
    final norm = normalizePhoneId(phone);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    // Preservasi seluruh metadata JSONB reseller (totalOrders, totalSpend, catatan lama, dll.)
    final data = <String, dynamic>{
      ...existingRawData,
      'id': docId,
      'name': name.trim(),
      'shopName': shopName.trim(),
      'phone': norm,
      'address': address.trim(),
      'status': status,
      'updatedAt': nowIso,
    };
    await _db.from('nf_resellers').upsert({
      'id': docId,
      'tenant_id': PosConfig.tenantId,
      'name': name.trim(),
      'shop_name': shopName.trim(),
      'phone': norm,
      'status': status,
      'data': data,
      'updated_at': nowIso,
    });
    return PosReseller.fromRow({'id': docId, 'data': data});
  }

  Future<List<PosPromoCode>> fetchAdminPromoCodes() async {
    try {
      final res = await _db.rpc(
        'nf_admin_list_promo_codes',
        params: {'p_tenant_id': PosConfig.tenantId},
      );
      final raw = res is List
          ? res
          : (res is Map && res['rows'] is List ? res['rows'] as List : const []);
      return raw
          .whereType<Map>()
          .map((e) => PosPromoCode.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsertPromoCodeRpc({
    String id = '',
    required String code,
    required String title,
    String description = '',
    required int discountRp,
    int minSpend = 0,
    int maxUses = 0,
    String? expiresAt,
    bool active = true,
  }) async {
    await _db.rpc(
      'nf_admin_upsert_promo_code',
      params: {
        'p_id': id.trim(),
        'p_code': code.trim().toUpperCase(),
        'p_title': title.trim(),
        'p_description': description.trim(),
        'p_discount_rp': discountRp.clamp(0, 100000000),
        'p_min_spend': minSpend.clamp(0, 100000000),
        'p_max_uses': maxUses.clamp(0, 1000000),
        'p_expires_at': (expiresAt != null && expiresAt.trim().isNotEmpty) ? expiresAt.trim() : null,
        'p_active': active,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  Future<void> togglePromoCodeRpc({required String id, required bool active}) async {
    await _db.rpc(
      'nf_admin_toggle_promo_code',
      params: {
        'p_id': id,
        'p_active': active,
        'p_tenant_id': PosConfig.tenantId,
      },
    );
  }

  Future<void> deletePromoCodeRpc(String id) async {
    await _db.rpc(
      'nf_admin_delete_promo_code',
      params: {'p_id': id, 'p_tenant_id': PosConfig.tenantId},
    );
  }

  Future<List<PosPointReward>> fetchPointRewards() async {
    try {
      final res = await _db
          .from('nf_point_rewards')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('points_cost');
      return (res as List)
          .whereType<Map>()
          .map((e) => PosPointReward.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<PosPointReward> savePointRewardRecord(PosPointReward r) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final data = {
      'id': r.id,
      'title': r.title.trim(),
      'description': r.description.trim(),
      'rewardType': r.rewardType,
      'pointsCost': r.pointsCost,
      'discountRp': r.discountRp,
      'productId': r.productId,
      'productName': r.productName,
      'minSpend': r.minSpend,
      'validDays': r.validDays,
      'active': r.active,
      'updatedAt': nowIso,
    };
    await _db.from('nf_point_rewards').upsert({
      'id': r.id,
      'tenant_id': PosConfig.tenantId,
      'title': r.title.trim(),
      'description': r.description.trim(),
      'reward_type': r.rewardType,
      'points_cost': r.pointsCost,
      'discount_rp': r.discountRp,
      'product_id': r.productId,
      'product_name': r.productName,
      'min_spend': r.minSpend,
      'valid_days': r.validDays,
      'active': r.active,
      'data': data,
      'updated_at': nowIso,
    });
    return r;
  }

  Future<void> deletePointRewardRecord(String id) async {
    await _db
        .from('nf_point_rewards')
        .delete()
        .eq('tenant_id', PosConfig.tenantId)
        .eq('id', id);
  }

  Future<List<PosWaBroadcastItem>> fetchWaBroadcastQueue({int limit = 150}) async {
    try {
      final res = await _db
          .from('nf_wa_broadcast_queue')
          .select()
          .eq('tenant_id', PosConfig.tenantId)
          .order('created_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => PosWaBroadcastItem.fromRow(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<int> enqueueWaBroadcastBatch({
    required List<PosMember> targets,
    required String templateText,
    required String actorName,
    String imageUrl = '',
  }) async {
    final campaignId = generatePosId('WAB');
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final cleanImg = imageUrl.trim();
    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < targets.length; i++) {
      final m = targets[i];
      final phone = normalizePhoneId(m.phone);
      if (phone.length < 10) continue;
      final id = '${campaignId}_$i';
      final msg = templateText
          .replaceAll('{nama}', m.name)
          .replaceAll('{poin}', '${m.points}')
          .replaceAll('{tier}', m.tier);
      final data = {
        'id': id,
        'campaignId': campaignId,
        'phone': phone,
        'customerName': m.name,
        'points': m.points,
        'messageText': msg,
        if (cleanImg.isNotEmpty) 'imageUrl': cleanImg,
        'status': 'pending',
        'createdBy': actorName,
        'createdAt': nowIso,
      };
      rows.add({
        'id': id,
        'tenant_id': PosConfig.tenantId,
        'campaign_id': campaignId,
        'phone': phone,
        'customer_name': m.name,
        'points': m.points,
        'message_text': msg,
        'status': 'pending',
        'error_msg': '',
        'created_by': actorName,
        'created_at': nowIso,
        'data': data,
        'updated_at': nowIso,
      });
    }
    if (rows.isEmpty) return 0;
    // Kirim per batch 40 baris agar ringan & cepat
    for (var i = 0; i < rows.length; i += 40) {
      final end = (i + 40 < rows.length) ? i + 40 : rows.length;
      await _db.from('nf_wa_broadcast_queue').upsert(rows.sublist(i, end));
    }
    return rows.length;
  }

  Future<void> cancelPendingWaBroadcasts() async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _db
        .from('nf_wa_broadcast_queue')
        .update({
          'status': 'cancelled',
          'error_msg': 'Dibatalkan dari POS Flutter',
          'updated_at': nowIso,
        })
        .eq('tenant_id', PosConfig.tenantId)
        .eq('status', 'pending');
  }

  Future<Map<String, dynamic>> setOwnerSecurityRpc({
    required String ownerEmail,
    required String newPin,
  }) async {
    final res = await _db.rpc(
      'nf_set_owner_security',
      params: {
        'p_owner_email': ownerEmail.trim().toLowerCase(),
        'p_new_pin': newPin.trim(),
        'p_tenant_id': PosConfig.tenantId,
      },
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<Map<String, dynamic>> getStorageMaintenanceStatsRpc() async {
    try {
      final res = await _db.rpc(
        'nf_get_storage_maintenance_stats',
        params: {'p_tenant_id': PosConfig.tenantId},
      );
      if (res is Map) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return const {};
  }

  Future<Map<String, dynamic>> cleanupOldOrderMediaRpc({int days = 30}) async {
    final res = await _db.rpc(
      'nf_cleanup_old_order_media',
      params: {'p_days': days, 'p_tenant_id': PosConfig.tenantId},
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<Map<String, dynamic>> cleanupOldPaymentProofsRpc({int months = 3}) async {
    final res = await _db.rpc(
      'nf_cleanup_old_payment_proofs',
      params: {'p_older_than_months': months, 'p_tenant_id': PosConfig.tenantId},
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return const {'ok': true};
  }

  Future<Map<String, dynamic>> exportFullBackupRpc() async {
    final res = await _db.rpc('nf_export_full_backup');
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'data': res};
  }

  /// Ambil log error klien terbaru (`nf_error_logs`) khusus Owner Diagnostik.
  Future<List<Map<String, dynamic>>> fetchErrorLogs({int limit = 80}) async {
    try {
      final res = await _db
          .from('nf_error_logs')
          .select()
          .order('created_at', ascending: false)
          .limit(limit);
      return (res as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> logAuditEventRpc({
    required String action,
    required String entityType,
    required String entityId,
    required String summary,
    required String reason,
    required String actorName,
    required String actorRole,
    required String branchId,
    Map<String, dynamic> payload = const {},
  }) async {
    try {
      await _db.rpc(
        'nf_log_audit_event',
        params: {
          'p_action': action,
          'p_entity_type': entityType,
          'p_entity_id': entityId,
          'p_summary': summary,
          'p_reason': reason,
          'p_actor_name': actorName,
          'p_actor_role': actorRole,
          'p_payload': payload,
          'p_tenant_id': PosConfig.tenantId,
          'p_branch_id': branchId,
        },
      );
    } catch (_) {}
  }
}
