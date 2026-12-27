part of 'pos_view_model.dart';

/// Mesin Bisnis Gelombang 4 untuk `PosViewModel`:
/// - CRUD Produk (jaga stok minus & foto lama) + Quick Price + Obral + Pecah Grade B
/// - Smart Purchase 3 Pola (Impor / Lokal Multi-Peti / Reguler) + Restok Cepat
/// - Timbang Ulang / Opname (mendukung surplus `+` & minus `-`)
/// - Buah Rusak (Waste) + Pemakaian Bahan + Produksi Jus + Rakit/Bongkar Parsel
/// - Mutasi Antar Cabang (`send` / `request` / `instant` [Owner])
/// - Event CFD + Titip/Keep & Garansi Durian
/// - Retur Pelanggan + VOID Nota + VOID Kas Keluar (anti-bug multi-item!) + Pelunasan Piutang
/// - Rekap Buah Keluar-Masuk & Rekap Keuangan Anti Double-Count
extension PosViewModelOps on PosViewModel {
  String get _actorName => profile?.name ?? 'Kasir';
  String get _actorRole => isStrictOwner ? 'Owner' : (profile?.role ?? 'Kasir');

  /// Tarik paralel semua tabel operasional Gelombang 4 tanpa memblokir tab Kasir.
  Future<void> refreshWave4Data({bool includeAudit = true}) async {
    try {
      final res = await Future.wait([
        _supa.fetchPurchases(activeBranchId),
        _supa.fetchWasteLogs(activeBranchId),
        _supa.fetchSupplyUsages(activeBranchId),
        _supa.fetchShiftLogs(activeBranchId),
        _supa.fetchStockTransfers(),
        _supa.fetchSuppliers(),
        _supa.fetchCfdSessions(activeBranchId),
        _supa.fetchDurianHolds(activeBranchId),
        if (includeAudit && isStrictOwner) _supa.fetchAuditLogs() else Future.value(const <PosAuditLog>[]),
      ]);
      purchases = res[0] as List<PosPurchase>;
      wasteLogs = res[1] as List<PosWasteLog>;
      supplyUsages = res[2] as List<PosSupplyUsage>;
      shiftLogs = res[3] as List<PosShiftLog>;
      stockTransfers = res[4] as List<PosStockTransfer>;
      suppliers = res[5] as List<PosSupplier>;
      cfdSessions = res[6] as List<PosCfdSession>;
      durianHolds = res[7] as List<PosDurianHold>;
      if (includeAudit && isStrictOwner) {
        auditLogs = res[8] as List<PosAuditLog>;
      }
      _notify();
      unawaited(refreshWave5Data());
    } catch (_) {}
  }

  /// Muat data Kelola Gelombang 5 (Voucher Promo, Hadiah Poin, Antrean WA Broadcast).
  Future<void> refreshWave5Data() async {
    try {
      final res = await Future.wait([
        _supa.fetchAdminPromoCodes(),
        _supa.fetchPointRewards(),
        _supa.fetchWaBroadcastQueue(),
      ]);
      promoCodes = res[0] as List<PosPromoCode>;
      pointRewards = res[1] as List<PosPointReward>;
      waQueue = res[2] as List<PosWaBroadcastItem>;
      _notify();
    } catch (_) {}
  }

  /// Jumlah item yang ditandai masuk Daftar Minta Kulakan.
  int get lowStockRequestsCount =>
      products.where((p) => p.active && p.lowStockRequested).length;

  /// Jumlah antrean WA Broadcast yang masih pending.
  int get pendingWaBroadcastCount => waQueue.where((w) => w.isPending).length;

  Future<void> refreshInventoryOnly() async {
    try {
      products = await _supa.fetchBranchInventory(activeBranchId);
      await _store.saveCachedInventory(products);
      _notify();
    } catch (_) {}
  }

  /// Jumlah mutasi cabang yang menunggu tindakan di cabang ini (`requested` / `in_transit`).
  int get pendingTransfersCount {
    final b = activeBranchId.toLowerCase();
    return stockTransfers.where((t) {
      if (t.isRequested && t.fromBranchId.toLowerCase() == b) return true;
      if (t.isInTransit && t.toBranchId.toLowerCase() == b) return true;
      return false;
    }).length;
  }

  int get activeCfdCount => cfdSessions.where((c) => c.isActive).length;
  int get activeDurianHoldsCount => durianHolds.where((h) => h.isActive).length;

  // === 1. CRUD PRODUK, HARGA CEPAT, OBRAL & GRADE B ===

  Future<PosProduct> saveProductItem({
    PosProduct? existing,
    required String name,
    required String category,
    required String unit,
    required String barcode,
    required double price,
    double? cost,
    double? initialStock,
    required double minStock,
    required bool active,
    bool isDynamicPrice = false,
    int bundleQty = 0,
    double bundlePrice = 0,
    double resellerPrice = 0,
    double employeePrice = 0,
    String priceNote = '',
    bool isObral = false,
    double originalPrice = 0,
    List<PosRecipeIngredient>? juiceRecipe,
    List<PosRecipeIngredient>? parcelRecipe,
    Uint8List? newPhotoBytes,
  }) async {
    if (!canManageProducts) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat menambah/mengubah master produk.');
    }
    final isNew = existing == null;
    final id = existing?.id ?? generatePosId('PRD');
    var imgUrl = existing?.imgUrl ?? '';
    if (newPhotoBytes != null && newPhotoBytes.isNotEmpty) {
      imgUrl = await _supa.uploadPosMedia(
        newPhotoBytes,
        folder: 'products',
        filePrefix: id,
      );
    }
    // RBAC Ketat: hanya Strict Owner yang boleh mengubah nilai HPP/Modal!
    final finalCost = canSeeHpp
        ? (cost ?? existing?.cost ?? 0)
        : (existing?.cost ?? 0);

    final draft = PosProduct(
      id: id,
      name: name.trim(),
      category: category.trim(),
      unit: unit.trim().isEmpty ? 'Gram' : unit.trim(),
      barcode: barcode.trim(),
      price: price,
      cost: finalCost,
      stock: isNew ? (initialStock ?? 0) : existing.stock,
      minStock: minStock,
      active: active,
      imgUrl: imgUrl,
      isDynamicPrice: isDynamicPrice,
      bundleQty: bundleQty,
      bundlePrice: bundlePrice,
      resellerPrice: resellerPrice,
      employeePrice: employeePrice,
      priceNote: priceNote.trim(),
      isObral: isObral,
      originalPrice: originalPrice,
      juiceRecipe: juiceRecipe ?? existing?.juiceRecipe ?? const [],
      parcelRecipe: parcelRecipe ?? existing?.parcelRecipe ?? const [],
      lowStockRequested: existing?.lowStockRequested ?? false,
      rawData: existing?.rawData ?? const {},
    );

    final saved = await _supa.saveProductMaster(
      product: draft,
      isNew: isNew,
      branchId: activeBranchId,
    );
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: isNew ? 'CREATE_PRODUCT' : 'UPDATE_PRODUCT',
      entityType: 'inventory',
      entityId: saved.id,
      summary: '${isNew ? 'Tambah' : 'Edit'} produk ${saved.name} (${formatRupiah(saved.price)}/${formatPriceUnitLabel(saved.unit)})',
      reason: isNew ? 'Produk baru' : 'Pembaruan master produk',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return saved;
  }

  /// Hapus permanen produk/bahan dari master katalog & stok (khusus Owner / Kepala Toko).
  Future<void> deleteProductItem(PosProduct p) async {
    if (!canManageProducts) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat menghapus produk.');
    }
    await _supa.deleteProductMaster(p.id);
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'DELETE_PRODUCT',
      entityType: 'inventory',
      entityId: p.id,
      summary: 'Hapus produk master ${p.name} (${p.category})',
      reason: 'Hapus produk dari Tab Stok POS',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
  }

  /// Ubah status Aktif / Non-Aktif produk 1 ketuk langsung dari daftar stok.
  Future<void> toggleProductActive(PosProduct p) async {
    if (!canManageProducts) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat mengubah status produk.');
    }
    await saveProductItem(
      existing: p,
      name: p.name,
      category: p.category,
      unit: p.unit,
      barcode: p.barcode,
      price: p.price,
      cost: p.cost,
      minStock: p.minStock,
      active: !p.active,
      isDynamicPrice: p.isDynamicPrice,
      bundleQty: p.bundleQty,
      bundlePrice: p.bundlePrice,
      resellerPrice: p.resellerPrice,
      employeePrice: p.employeePrice,
      priceNote: p.priceNote,
      isObral: p.isObral,
      originalPrice: p.originalPrice,
      juiceRecipe: p.juiceRecipe,
      parcelRecipe: p.parcelRecipe,
    );
  }

  Future<void> quickUpdateProductPrice({
    required PosProduct product,
    required double newPrice,
    double? newCost,
  }) async {
    if (!canEditPrice) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat mengubah harga produk.');
    }
    await saveProductItem(
      existing: product,
      name: product.name,
      category: product.category,
      unit: product.unit,
      barcode: product.barcode,
      price: newPrice,
      cost: canSeeHpp ? (newCost ?? product.cost) : product.cost,
      minStock: product.minStock,
      active: product.active,
      isDynamicPrice: product.isDynamicPrice,
      bundleQty: product.bundleQty,
      bundlePrice: product.bundlePrice,
      resellerPrice: product.resellerPrice,
      employeePrice: product.employeePrice,
      priceNote: product.priceNote,
      isObral: product.isObral,
      originalPrice: product.originalPrice,
    );
  }

  Future<void> toggleProductObral({
    required PosProduct product,
    required bool enableObral,
    required double obralPrice,
  }) async {
    if (!canManageObral) {
      throw Exception('Ubah Promo Obral hanya untuk Owner atau Kepala Toko.');
    }
    final orig = enableObral
        ? (product.originalPrice > 0 ? product.originalPrice : product.price)
        : 0.0;
    final nextPrice = enableObral
        ? obralPrice
        : (product.originalPrice > 0 ? product.originalPrice : product.price);
    final saved = await _supa.saveProductMaster(
      product: product.copyWith(
        price: nextPrice,
        isObral: enableObral,
        originalPrice: orig,
      ),
      isNew: false,
      branchId: activeBranchId,
    );
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: enableObral ? 'SET_OBRAL' : 'UNSET_OBRAL',
      entityType: 'inventory',
      entityId: saved.id,
      summary: enableObral
          ? 'Promo Obral ${saved.name}: ${formatRupiah(orig)} -> ${formatRupiah(nextPrice)}'
          : 'Tutup Obral ${saved.name}, kembali ke ${formatRupiah(nextPrice)}',
      reason: 'Promo Obral Toko',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
  }

  /// Terbitkan Promo Obral untuk SEBAGIAN stok saja (pisah ke produk `[OBRAL] <Nama>` + auto-PLU + log produksi).
  Future<PosProduct> splitPartialObralPromo({
    required PosProduct sourceProduct,
    required double moveBaseQty,
    required double obralPrice,
    String customName = '',
  }) async {
    if (!canManageObral) {
      throw Exception('Ubah Promo Obral hanya untuk Owner atau Kepala Toko.');
    }
    if (moveBaseQty <= 0) {
      throw Exception('Jumlah stok yang diobral harus lebih dari 0.');
    }
    if (obralPrice <= 0) {
      throw Exception('Harga promo obral harus lebih dari Rp 0.');
    }
    final targetName = customName.trim().isEmpty
        ? '[OBRAL] ${sourceProduct.name}'
        : customName.trim();
    final existing = firstOrNullOf(
      products.where((x) =>
          x.id != sourceProduct.id &&
          x.name.trim().toLowerCase() == targetName.toLowerCase()),
    );
    final refId = generatePosId('OBR');
    PosProduct target;

    if (existing != null) {
      target = existing;
      await _supa.batchAdjustStockAtomicRpc(
        items: [
          {
            'product_id': sourceProduct.id,
            'delta_qty': -moveBaseQty.round(),
            'reason': 'Obral Sebagian -> ${target.name}',
          },
          {
            'product_id': target.id,
            'delta_qty': moveBaseQty.round(),
            'new_unit_cost': sourceProduct.cost > 0 ? sourceProduct.cost : null,
            'reason': 'Terima Stok Obral dari ${sourceProduct.name}',
          },
        ],
        reason: 'Terbitkan Promo Obral Sebagian (${sourceProduct.name})',
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
      target = await _supa.saveProductMaster(
        product: target.copyWith(
          price: obralPrice,
          isObral: true,
          originalPrice: sourceProduct.price,
          active: true,
        ),
        isNew: false,
        branchId: activeBranchId,
      );
    } else {
      final newId = generatePosId('PRD');
      target = await _supa.saveProductMaster(
        product: PosProduct(
          id: newId,
          name: targetName,
          category: sourceProduct.category,
          unit: sourceProduct.unit,
          barcode: autoGenerateBarcode(sourceProduct.category),
          price: obralPrice,
          cost: sourceProduct.cost,
          stock: moveBaseQty,
          minStock: 0,
          active: true,
          imgUrl: sourceProduct.imgUrl,
          isObral: true,
          originalPrice: sourceProduct.price,
        ),
        isNew: true,
        branchId: activeBranchId,
      );
      await _supa.adjustStockAtomicRpc(
        productId: sourceProduct.id,
        deltaQty: -moveBaseQty,
        reason: 'Obral Sebagian -> $targetName',
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    final act =
        '🔥 Terbitkan Promo Obral (${formatQtyUnit(moveBaseQty, sourceProduct.unit)} @${formatRupiah(obralPrice)})';
    final log = await _supa.saveWasteLogRecord(PosWasteLog(
      id: refId,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: target.id,
      productName: target.name,
      unit: target.unit,
      qty: moveBaseQty,
      lossCost: 0,
      reason: act,
      actionType: act,
      logCategory: 'kitchen_production',
      staffName: _actorName,
    ));
    wasteLogs = [log, ...wasteLogs];
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'SPLIT_OBRAL_PROMO',
      entityType: 'inventory',
      entityId: target.id,
      summary:
          'Obral Sebagian ${formatQtyUnit(moveBaseQty, sourceProduct.unit)} ${sourceProduct.name} -> ${target.name} (${formatRupiah(obralPrice)})',
      reason: 'Promo Obral Sebagian',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
    return target;
  }

  Future<void> submitGradeBSplit({
    required PosProduct sourceProduct,
    required PosProduct? existingGradeB,
    required double moveBaseQty,
    required double gradeBPrice,
    double? customCost,
    bool markAsObral = false,
    String newGradeBName = '',
  }) async {
    if (!canManageObral) {
      throw Exception('Pecah Grade B hanya untuk Owner atau Kepala Toko.');
    }
    if (moveBaseQty <= 0) {
      throw Exception('Jumlah buah yang dipindahkan harus lebih dari 0.');
    }
    final resolvedCost = canSeeHpp && customCost != null && customCost > 0
        ? customCost
        : sourceProduct.cost;
    final refId = generatePosId('GRB');
    PosProduct target;
    if (existingGradeB != null) {
      target = existingGradeB;
      await _supa.batchAdjustStockAtomicRpc(
        items: [
          {
            'product_id': sourceProduct.id,
            'delta_qty': -moveBaseQty.round(),
            'reason': 'Pecah Grade B -> ${target.name}',
          },
          {
            'product_id': target.id,
            'delta_qty': moveBaseQty.round(),
            'new_unit_cost': resolvedCost > 0 ? resolvedCost : null,
            'reason': 'Pecah Grade B dari ${sourceProduct.name}',
          },
        ],
        reason: 'Pecah Grade B (${sourceProduct.name})',
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
      if (gradeBPrice > 0 && (gradeBPrice != target.price || (canSeeHpp && customCost != null && customCost > 0))) {
        await _supa.saveProductMaster(
          product: target.copyWith(
            price: gradeBPrice,
            cost: resolvedCost,
            active: true,
          ),
          isNew: false,
          branchId: activeBranchId,
        );
      }
    } else {
      final nm = newGradeBName.trim().isEmpty
          ? '${sourceProduct.name} (Grade B)'
          : newGradeBName.trim();
      final newId = generatePosId('PRD');
      target = await _supa.saveProductMaster(
        product: PosProduct(
          id: newId,
          name: nm,
          category: sourceProduct.category,
          unit: sourceProduct.unit,
          barcode: autoGenerateBarcode(sourceProduct.category),
          price: gradeBPrice > 0 ? gradeBPrice : (sourceProduct.price * 0.7).roundToDouble(),
          cost: resolvedCost,
          stock: moveBaseQty,
          minStock: 0,
          active: true,
          imgUrl: sourceProduct.imgUrl,
          isObral: markAsObral,
          originalPrice: markAsObral ? sourceProduct.price : 0,
        ),
        isNew: true,
        branchId: activeBranchId,
      );
      await _supa.adjustStockAtomicRpc(
        productId: sourceProduct.id,
        deltaQty: -moveBaseQty,
        reason: 'Pecah Grade B -> $nm',
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'SPLIT_GRADE_B',
      entityType: 'inventory',
      entityId: sourceProduct.id,
      summary: 'Pecah ${formatQtyUnit(moveBaseQty, sourceProduct.unit)} ${sourceProduct.name} -> ${target.name}',
      reason: 'Sortir Grade B',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
  }

  // === 2. SMART PURCHASE 3 POLA & RESTOK CEPAT / LUNASI MINUS ===

  Future<PosPurchase> submitSmartPurchase({
    required List<PosPurchaseItem> items,
    required String supplierName,
    String invoiceNo = '',
    DateTime? purchaseDate,
    int cashFromDrawer = 0,
    int transferByOwner = 0,
    String dueDate = '',
    String rejectNote = '',
    bool? pendingOwnerPricing,
    Map<String, double> sellingPriceUpdates = const {},
    Uint8List? invoicePhotoBytes,
    Uint8List? proofPhotoBytes,
    Uint8List? rejectPhotoBytes,
    List<({PosProduct product, double wasteBaseQty, double unitCost, String note})> rottenWasteItems =
        const [],
  }) async {
    if (items.isEmpty) {
      throw Exception('Tambahkan minimal 1 buah/produk ke dalam faktur kulakan.');
    }
    final isPendingOwner = pendingOwnerPricing ?? !canSeeHpp;
    final grandTotal = isPendingOwner ? 0 : items.fold<int>(0, (s, it) => s + it.subtotal);
    final effTransfer = isPendingOwner ? 0 : transferByOwner;
    final tempoAmount =
        isPendingOwner ? 0 : (grandTotal - cashFromDrawer - effTransfer).clamp(0, grandTotal);
    if (!isPendingOwner && tempoAmount > 0 && dueDate.trim().isEmpty) {
      throw Exception('Karena ada sisa Tempo/Hutang, pilih Tanggal Jatuh Tempo terlebih dahulu.');
    }

    final purId = generatePosId('PUR');
    var invUrl = '';
    var proofUrl = '';
    var rejUrl = '';
    if (invoicePhotoBytes != null && invoicePhotoBytes.isNotEmpty) {
      try {
        invUrl = await _supa.uploadPosMedia(
          invoicePhotoBytes,
          folder: 'purchases',
          filePrefix: '${purId}_invoice',
        );
      } catch (_) {}
    }
    if (proofPhotoBytes != null && proofPhotoBytes.isNotEmpty) {
      try {
        proofUrl = await _supa.uploadPosMedia(
          proofPhotoBytes,
          folder: 'purchases',
          filePrefix: '${purId}_proof',
        );
      } catch (_) {}
    }
    if (rejectPhotoBytes != null && rejectPhotoBytes.isNotEmpty) {
      try {
        rejUrl = await _supa.uploadPosMedia(
          rejectPhotoBytes,
          folder: 'purchases',
          filePrefix: '${purId}_reject',
        );
      } catch (_) {}
    }

    final cleanSup = supplierName.trim().isEmpty ? 'Pasar Induk / Petani Umum' : supplierName.trim();
    final cleanInv = invoiceNo.trim().isEmpty ? '-' : invoiceNo.trim();

    // 1. Update stok (& HPP moving-average bila harga sudah diisi Owner) secara atomik
    final normItems = isPendingOwner
        ? items.map((it) => it.copyWith(unitCost: 0, subtotal: 0)).toList()
        : items;

    await _supa.batchAdjustStockAtomicRpc(
      items: normItems
          .map((it) => <String, dynamic>{
                'product_id': it.productId,
                'delta_qty': it.baseQty.round(),
                if (!isPendingOwner && it.unitCost > 0) 'new_unit_cost': it.unitCost,
                'reason': isPendingOwner
                    ? 'Terima Barang $cleanSup${cleanInv != '-' ? ' ($cleanInv)' : ''} [Tunggu Harga Owner]'
                    : 'Kulakan $cleanSup${cleanInv != '-' ? ' ($cleanInv)' : ''}',
              })
          .toList(),
      reason: isPendingOwner ? 'Terima Barang $cleanSup' : 'Kulakan $cleanSup',
      refId: purId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );

    for (final it in normItems) {
      final inv = firstOrNullOf(products.where((p) => p.id == it.productId));
      final newSell = canSeeHpp ? sellingPriceUpdates[it.productId] : null;
      final sellChanged =
          newSell != null && newSell > 0 && inv != null && (newSell - inv.price).abs() > 0.5;
      if (inv != null && (!inv.active || inv.lowStockRequested || sellChanged)) {
        try {
          await _supa.saveProductMaster(
            product: inv.copyWith(
              active: true,
              lowStockRequested: false,
              price: sellChanged ? newSell : inv.price,
            ),
            isNew: false,
            branchId: activeBranchId,
          );
        } catch (_) {}
      }
    }

    // 2. Simpan 1 faktur multi-item ke `nf_purchases`
    final summaryName = normItems.length == 1
        ? normItems.first.productName
        : '${normItems.first.productName} (+${normItems.length - 1} item lain)';
    final rec = PosPurchase(
      id: purId,
      date: (purchaseDate ?? DateTime.now()).toUtc(),
      branchId: activeBranchId,
      staffName: _actorName,
      supplierName: cleanSup,
      invoiceNo: cleanInv,
      productId: normItems.first.productId,
      productName: summaryName,
      qty: normItems.first.baseQty,
      unit: normItems.first.unit,
      unitCost: normItems.first.unitCost,
      totalCost: grandTotal,
      cashFromDrawer: cashFromDrawer,
      transferByOwner: effTransfer,
      tempoAmount: tempoAmount,
      paymentStatus: isPendingOwner ? 'Menunggu Harga' : (tempoAmount > 0 ? 'Tempo' : 'Lunas'),
      pricingStatus: isPendingOwner ? 'pending_owner' : 'completed',
      verifiedBy: isPendingOwner ? '' : _actorName,
      verifiedAt: isPendingOwner ? null : DateTime.now().toUtc(),
      dueDate: (!isPendingOwner && tempoAmount > 0) ? dueDate.trim() : '-',
      invoicePhotoUrl: invUrl,
      paymentProofUrl: proofUrl,
      rejectPhotoUrl: rejUrl,
      rejectNote: rejectNote.trim(),
      status: 'active',
      items: normItems,
    );
    final saved = await _supa.savePurchaseRecord(rec);

    // 3. Jika bayar Cash Laci Kasir > 0 -> otomatis catat Kas Keluar `kulakan_cash`
    if (cashFromDrawer > 0) {
      final exp = await _supa.saveExpenseRecord(
        branchId: activeBranchId,
        cashier: _actorName,
        description: 'Bayar Cash Kulakan $cleanSup ($summaryName)',
        amount: cashFromDrawer,
        category: 'kulakan_cash',
        linkedPurchaseId: purId,
      );
      expenses = [exp, ...expenses];
    }

    // 4. Jika ada sisa Tempo -> otomatis kirim Hutang Supplier ke NutriFresh Office
    if (tempoAmount > 0) {
      await _supa.bridgeTempoPurchaseToOfficeRpc(
        purchaseId: purId,
        supplierName: cleanSup,
        amount: tempoAmount,
        dueDate: dueDate.trim(),
        note: '$summaryName${cleanInv != '-' ? ' [$cleanInv]' : ''}',
        staffName: _actorName,
        branchId: activeBranchId,
      );
    }

    // 5. Jika ada buah busuk/rijek bongkar yang tidak dipotong supplier -> catat ke nf_waste_logs
    for (final rw in rottenWasteItems) {
      if (rw.wasteBaseQty <= 0) continue;
      final unitC = rw.unitCost > 0 ? rw.unitCost : rw.product.cost;
      final loss = ((rw.wasteBaseQty / unitDivisor(rw.product.unit)) * unitC).round();
      final act =
          '🗑️ Busuk Bongkar Kulakan ($cleanSup • ${formatQtyUnit(rw.wasteBaseQty, rw.product.unit)}${rw.note.isNotEmpty ? ' • ${rw.note}' : ''})';
      try {
        final wLog = await _supa.saveWasteLogRecord(PosWasteLog(
          id: generatePosId('WST'),
          date: (purchaseDate ?? DateTime.now()).toUtc(),
          branchId: activeBranchId,
          productId: rw.product.id,
          productName: rw.product.name,
          unit: rw.product.unit,
          qty: rw.wasteBaseQty,
          lossCost: loss,
          reason: act,
          actionType: act,
          logCategory: 'waste',
          staffName: _actorName,
          rawData: {'linkedPurchaseId': purId},
        ));
        wasteLogs = [wLog, ...wasteLogs];
      } catch (_) {}
    }

    purchases = [saved, ...purchases];
    await refreshInventoryOnly();
    _notify();

    // 6. Bila diinput staf (Menunggu Harga Owner) -> kirim Push Notifikasi real-time ke POS & Office Owner!
    if (isPendingOwner) {
      final hasCrate = normItems.any((e) => e.includesCrate);
      final qtyLines = normItems
          .take(3)
          .map((e) => '${e.productName} ${formatQtyUnit(e.baseQty, e.unit)}${e.includesCrate ? " (dgn krat)" : ""}')
          .join(', ');
      final extraCount = normItems.length > 3 ? ' (+${normItems.length - 3} item)' : '';
      final cashNote = cashFromDrawer > 0 ? ' • Cash Laci ${formatRupiah(cashFromDrawer)}' : '';
      final crateTag = hasCrate ? ' ⚠️ Ada timbang dgn krat!' : '';
      unawaited(_supa.dispatchPurchaseOwnerPush(
        purchaseId: saved.id,
        branchId: activeBranchId,
        title: '📦 Kulakan Masuk • $cleanSup',
        body: '$_actorName terima: $qtyLines$extraCount$cashNote.$crateTag Buka Office/POS untuk isi harga beli & jual.',
      ));
    }

    return saved;
  }

  /// Lengkapi Harga Beli, Koreksi Tare/Berat Krat, Ubah Harga Jual & Pelunasan untuk Faktur Staf (`pending_owner`).
  Future<PosPurchase> completePendingPurchasePricing({
    required PosPurchase purchase,
    required List<PosPurchaseItem> updatedItems,
    required Map<String, double> sellingPriceUpdates,
    required int transferByOwner,
    required String dueDate,
  }) async {
    if (!isStrictOwner) {
      throw Exception('Melengkapi harga kulakan khusus Pemilik Toko (Strict Owner).');
    }
    if (purchase.isVoided) {
      throw Exception('Faktur ini sudah dibatalkan (VOID).');
    }
    if (updatedItems.isEmpty) {
      throw Exception('Daftar barang tidak boleh kosong.');
    }

    final grandTotal = updatedItems.fold<int>(0, (s, it) => s + it.subtotal);
    if (grandTotal <= 0) {
      throw Exception('Isi harga beli (> Rp 0) terlebih dahulu.');
    }
    final remaining = (grandTotal - purchase.cashFromDrawer).clamp(0, grandTotal);
    final effTransfer = transferByOwner.clamp(0, remaining);
    final tempoAmount = (remaining - effTransfer).clamp(0, remaining);
    if (tempoAmount > 0 && dueDate.trim().isEmpty) {
      throw Exception('Karena ada sisa Tempo/Hutang, pilih Tanggal Jatuh Tempo terlebih dahulu.');
    }

    // 1. Koreksi selisih berat (mis. potongan Tare/Krat) secara atomik TANPA log Waste!
    final oldMap = <String, double>{};
    for (final oldIt in purchase.effectiveItems) {
      oldMap[oldIt.productId] = (oldMap[oldIt.productId] ?? 0) + oldIt.baseQty;
    }
    final newMap = <String, double>{};
    for (final newIt in updatedItems) {
      newMap[newIt.productId] = (newMap[newIt.productId] ?? 0) + newIt.baseQty;
    }
    final tareAdjusts = <Map<String, dynamic>>[];
    for (final entry in newMap.entries) {
      final delta = (entry.value - (oldMap[entry.key] ?? 0)).round();
      if (delta != 0) {
        tareAdjusts.add({
          'product_id': entry.key,
          'delta_qty': delta,
          'reason': 'Koreksi Tare/Krat Kulakan (${purchase.id})',
        });
      }
    }
    if (tareAdjusts.isNotEmpty) {
      await _supa.batchAdjustStockAtomicRpc(
        items: tareAdjusts,
        reason: 'Koreksi Tare/Krat Kulakan (${purchase.id})',
        refId: purchase.id,
        actor: _actorName,
        branchId: purchase.branchId,
        preventNegative: false,
      );
      await refreshInventoryOnly();
    }

    // 2. Hitung HPP Moving-Average & simpan ke master produk + Harga Jual baru
    for (final it in updatedItems) {
      final inv = firstOrNullOf(products.where((p) => p.id == it.productId));
      if (inv == null) continue;
      final div = unitDivisor(inv.unit);
      final newQtyUnit = it.baseQty / div;
      final prevStockUnit = (inv.stock - it.baseQty) / div;
      final double nextCost;
      if (it.unitCost <= 0) {
        nextCost = inv.cost;
      } else if (prevStockUnit <= 0 || inv.cost <= 0) {
        nextCost = it.unitCost;
      } else {
        nextCost = ((prevStockUnit * inv.cost) + (newQtyUnit * it.unitCost)) /
            (prevStockUnit + newQtyUnit);
      }
      final newSell = sellingPriceUpdates[it.productId];
      final sellPrice = (newSell != null && newSell > 0) ? newSell : inv.price;
      await _supa.saveProductMaster(
        product: inv.copyWith(
          cost: nextCost.roundToDouble(),
          price: sellPrice,
        ),
        isNew: false,
        branchId: purchase.branchId,
      );
    }

    // 3. Perbarui faktur `nf_purchases` menjadi completed (Lunas / Tempo)
    final updatedRec = PosPurchase(
      id: purchase.id,
      date: purchase.date,
      branchId: purchase.branchId,
      staffName: purchase.staffName,
      supplierName: purchase.supplierName,
      invoiceNo: purchase.invoiceNo,
      productId: updatedItems.first.productId,
      productName: purchase.productName,
      qty: updatedItems.first.baseQty,
      unit: updatedItems.first.unit,
      unitCost: updatedItems.first.unitCost,
      totalCost: grandTotal,
      cashFromDrawer: purchase.cashFromDrawer,
      transferByOwner: effTransfer,
      tempoAmount: tempoAmount,
      paymentStatus: tempoAmount > 0 ? 'Tempo' : 'Lunas',
      pricingStatus: 'completed',
      verifiedBy: _actorName,
      verifiedAt: DateTime.now().toUtc(),
      dueDate: tempoAmount > 0 ? dueDate.trim() : '-',
      invoicePhotoUrl: purchase.invoicePhotoUrl,
      paymentProofUrl: purchase.paymentProofUrl,
      rejectPhotoUrl: purchase.rejectPhotoUrl,
      rejectNote: purchase.rejectNote,
      status: purchase.status,
      items: updatedItems,
      rawData: purchase.rawData,
    );
    final saved = await _supa.savePurchaseRecord(updatedRec);

    if (tempoAmount > 0) {
      await _supa.bridgeTempoPurchaseToOfficeRpc(
        purchaseId: purchase.id,
        supplierName: purchase.supplierName,
        amount: tempoAmount,
        dueDate: dueDate.trim(),
        note: '${purchase.productName}${purchase.invoiceNo != '-' ? ' [${purchase.invoiceNo}]' : ''}',
        staffName: _actorName,
        branchId: purchase.branchId,
      );
    }

    purchases = purchases.map((p) => p.id == saved.id ? saved : p).toList();
    await refreshInventoryOnly();
    _notify();

    unawaited(_supa.logAuditEventRpc(
      action: 'VERIFY_PURCHASE_PRICING',
      entityType: 'purchase',
      entityId: saved.id,
      summary:
          'Verifikasi harga kulakan ${saved.supplierName} (${formatRupiah(grandTotal)} • ${saved.paymentStatus})',
      reason: 'Pelengkapan harga beli & koreksi tare oleh Owner',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: purchase.branchId,
    ));
    return saved;
  }

  /// Pelunasan Tagihan Tempo Kulakan (Khusus Strict Owner) + Sinkron Otomatis ke NutriFresh Office & Buku Kas!
  Future<void> settleTempoPurchase(PosPurchase pur) async {
    if (!isStrictOwner) {
      throw Exception('Pelunasan tagihan tempo khusus Pemilik Toko (Strict Owner).');
    }
    if (pur.isVoided || pur.paymentStatus.toLowerCase() != 'tempo') return;
    try {
      await _supa.bridgeSettleTempoSyncRpc(
        purchaseId: pur.id,
        actorName: _actorName,
        branchId: activeBranchId,
      );
    } catch (_) {
      await _supa.markPurchaseSettled(pur);
    }
    final nowUtc = DateTime.now().toUtc();
    purchases = purchases
        .map((p) => p.id == pur.id
            ? PosPurchase.fromRow({
                ...p.rawData,
                'id': p.id,
                'branchId': p.branchId,
                'paymentStatus': 'Lunas',
                'tempoAmount': 0,
                'paidDate': nowUtc.toIso8601String(),
              })
            : p)
        .toList();
    unawaited(_supa.logAuditEventRpc(
      action: 'SETTLE_TEMPO_PURCHASE',
      entityType: 'purchases',
      entityId: pur.id,
      summary: 'Lunasi Tempo Kulakan ${pur.supplierName} (${pur.productName}) ${formatRupiah(pur.totalCost)}',
      reason: 'Pelunasan Hutang Supplier POS',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// VOID Faktur Kulakan (Khusus Strict Owner): balik stok SEMUA item, void kas laci terkait & sinkron VOID ke Office!
  Future<void> voidPurchaseRecord(PosPurchase pur, {required String reason}) async {
    if (!isStrictOwner) {
      throw Exception('Pembatalan (VOID) kulakan khusus Pemilik Toko (Strict Owner).');
    }
    if (pur.isVoided) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Alasan pembatalan kulakan wajib diisi.');
    }

    final revItems = pur.effectiveItems
        .where((it) => it.productId.isNotEmpty && it.baseQty > 0)
        .map((it) => {
              'product_id': it.productId,
              'delta_qty': -it.baseQty.round(),
              'reason': 'VOID Kulakan (${pur.id}): $cleanReason',
            })
        .toList();
    if (revItems.isNotEmpty) {
      await _supa.batchAdjustStockAtomicRpc(
        items: revItems,
        reason: 'VOID Kulakan ${pur.id}',
        refId: pur.id,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    await _supa.markPurchaseVoided(pur, reason: cleanReason, actor: _actorName);

    // Ikut VOID kas keluar `kulakan_cash` yang tertaut ke faktur ini bila ada
    final linkedExps = expenses
        .where((e) => !e.isVoided && e.linkedPurchaseId == pur.id)
        .toList();
    for (final exp in linkedExps) {
      try {
        await _supa.markExpenseVoided(exp, reason: 'VOID Kulakan (${pur.id}): $cleanReason', actor: _actorName);
      } catch (_) {}
    }
    if (linkedExps.isNotEmpty) {
      final linkedIds = linkedExps.map((e) => e.id).toSet();
      expenses = expenses
          .map((e) => linkedIds.contains(e.id)
              ? PosExpense(
                  id: e.id,
                  date: e.date,
                  cashier: e.cashier,
                  description: e.description,
                  amount: e.amount,
                  category: e.category,
                  status: 'voided',
                  linkedPurchaseId: e.linkedPurchaseId,
                  voidReason: cleanReason,
                  rawData: e.rawData,
                )
              : e)
          .toList();
    }

    purchases = purchases
        .map((p) => p.id == pur.id
            ? PosPurchase.fromRow({
                ...p.rawData,
                'id': p.id,
                'branchId': p.branchId,
                'status': 'voided',
                'voidReason': cleanReason,
              })
            : p)
        .toList();
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_PURCHASE',
      entityType: 'purchases',
      entityId: pur.id,
      summary: 'VOID Kulakan ${pur.productName} (${pur.supplierName}) ${formatRupiah(pur.totalCost)}',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  Future<PosSupplier> addQuickSupplier({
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
  }) async {
    if (name.trim().isEmpty) throw Exception('Nama supplier wajib diisi.');
    final existing = (id != null && id.isNotEmpty)
        ? firstOrNullOf(suppliers.where((s) => s.id == id))
        : null;
    final saved = await _supa.saveSupplierRecord(
      id: id,
      name: name.trim(),
      phone: phone,
      address: address,
      note: note,
      picName: picName.isNotEmpty ? picName : (existing?.picName ?? ''),
      commodities: commodities.isNotEmpty ? commodities : (existing?.commodities ?? ''),
      bankName: bankName.isNotEmpty ? bankName : (existing?.bankName ?? ''),
      bankAccount: bankAccount.isNotEmpty ? bankAccount : (existing?.bankAccount ?? ''),
      bankHolder: bankHolder.isNotEmpty ? bankHolder : (existing?.bankHolder ?? ''),
      existingRawData: existing?.rawData ?? const {},
    );
    final next = suppliers.where((s) => s.id != saved.id).toList()..add(saved);
    next.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    suppliers = next;
    _notify();
    return saved;
  }

  Future<void> deleteSupplier(String id) async {
    if (!canManageProducts) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat menghapus supplier.');
    }
    await _supa.deleteSupplierRecord(id);
    suppliers = suppliers.where((s) => s.id != id).toList();
    _notify();
  }

  /// Edit Harga Massal 1-Layar (Umum, Reseller, Karyawan & Catatan Batch).
  Future<int> batchSaveQuickPrices(
    List<({PosProduct product, double price, double resellerPrice, double employeePrice, String priceNote})>
        changes,
  ) async {
    if (!canEditPrice) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat mengubah daftar harga massal.');
    }
    var count = 0;
    for (final c in changes) {
      final p = c.product;
      final changed = c.price != p.price ||
          c.resellerPrice != p.resellerPrice ||
          c.employeePrice != p.employeePrice ||
          c.priceNote.trim() != p.priceNote.trim();
      if (!changed) continue;
      await _supa.saveProductMaster(
        product: p.copyWith(
          price: c.price > 0 ? c.price : p.price,
          resellerPrice: c.resellerPrice,
          employeePrice: c.employeePrice,
          priceNote: c.priceNote.trim(),
        ),
        isNew: false,
        branchId: activeBranchId,
      );
      count++;
    }
    if (count > 0) {
      await refreshInventoryOnly();
      unawaited(_supa.logAuditEventRpc(
        action: 'BATCH_UPDATE_PRICE',
        entityType: 'inventory',
        entityId: 'BATCH',
        summary: 'Edit Harga Massal $count produk sekaligus dari POS Flutter',
        reason: 'Penyesuaian harga harian',
        actorName: _actorName,
        actorRole: _actorRole,
        branchId: activeBranchId,
      ));
    }
    return count;
  }

  /// Tandai atau hapus produk/bahan dari Daftar Minta Kulakan.
  Future<void> setLowStockRequest(
    PosProduct p, {
    required bool requested,
    String note = '',
  }) async {
    final nextRaw = Map<String, dynamic>.from(p.rawData);
    nextRaw['lowStockRequestedAt'] =
        requested ? DateTime.now().toUtc().toIso8601String() : '';
    await _supa.saveProductMaster(
      product: p.copyWith(
        lowStockRequested: requested,
        lowStockNote: requested ? (note.trim().isEmpty ? 'Stok menipis' : note.trim()) : '',
        lowStockRequestedBy: requested ? _actorName : '',
        rawData: nextRaw,
      ),
      isNew: false,
      branchId: activeBranchId,
    );
    await refreshInventoryOnly();
  }

  Future<void> clearAllLowStockRequests() async {
    final flagged = products.where((p) => p.lowStockRequested).toList();
    for (final p in flagged) {
      await _supa.saveProductMaster(
        product: p.copyWith(
          lowStockRequested: false,
          lowStockNote: '',
          lowStockRequestedBy: '',
        ),
        isNew: false,
        branchId: activeBranchId,
      );
    }
    await refreshInventoryOnly();
  }

  /// Ambil ke Rumah / Prive Buah (bisa dicatat staf saat Owner ambil buah ke rumah —
  /// tercatat logCategory `prive_owner` agar TIDAK memotong Laba Bersih & sinkron ke Office!).
  Future<void> submitPriveStockTake({
    required PosProduct product,
    required double baseQty,
    required String note,
  }) async {
    if (baseQty <= 0) throw Exception('Jumlah ambil harus lebih dari 0.');
    final refId = generatePosId('PRV');
    final cleanNote = note.trim().isEmpty ? 'Ambil ke rumah Owner' : note.trim();
    final estHpp = ((baseQty / unitDivisor(product.unit)) * product.cost).round();

    await _supa.adjustStockAtomicRpc(
      productId: product.id,
      deltaQty: -baseQty,
      reason: 'Prive / Ke Rumah Owner ($cleanNote)',
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );
    final w = await _supa.saveWasteLogRecord(PosWasteLog(
      id: refId,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: product.id,
      productName: product.name,
      unit: product.unit,
      qty: baseQty,
      lossCost: estHpp,
      reason: 'Prive / Ke Rumah Owner ($cleanNote)',
      actionType: '🏠 Prive / Ke Rumah Owner ($cleanNote)',
      logCategory: 'prive_owner',
      staffName: _actorName,
    ));
    wasteLogs = [w, ...wasteLogs];
    if (estHpp > 0) {
      await _supa.bridgePriveToOfficeRpc(
        refId: refId,
        priveKind: 'Prive Buah / Ke Rumah Owner',
        amount: estHpp,
        note: '${product.name} ${formatQtyUnit(baseQty, product.unit)} - $cleanNote',
        staffName: _actorName,
        entryDate: todayStrWib(),
        branchId: activeBranchId,
      );
    }
    await refreshInventoryOnly();
    _notify();
  }

  // === 10. GELOMBANG 5: MEMBER, RESELLER, VOUCHER, HADIAH, WA BROADCAST & PENGATURAN ===

  Future<PosMember> saveMemberItem({
    String? id,
    required String name,
    required String phone,
    String email = '',
    String tier = 'Fresh',
    int points = 0,
  }) async {
    final isEdit = id != null && id.isNotEmpty;
    if (isEdit && !canManageCrm) {
      throw Exception('Ubah data Member hanya untuk Owner atau Kepala Toko.');
    }
    if (name.trim().isEmpty || normalizePhoneId(phone).length < 10) {
      throw Exception('Nama member & nomor WA (minimal 10 digit) wajib diisi.');
    }
    final existing = isEdit
        ? firstOrNullOf(members.where((m) => m.id == id))
        : null;
    final saved = await _supa.saveMemberRecord(
      id: id,
      name: name,
      phone: phone,
      email: email,
      tier: tier,
      points: existing != null ? existing.points : points,
      existingRawData: existing?.rawData ?? const {},
    );
    members = await _supa.fetchMembers();
    _notify();
    return saved;
  }

  Future<void> resetMemberPin({
    required PosMember member,
    required String newPin,
  }) async {
    if (!canManageCrm) {
      throw Exception('Reset PIN Member hanya dapat dilakukan oleh Owner atau Kepala Toko.');
    }
    if (newPin.trim().length < 4) throw Exception('PIN baru minimal 4 digit angka.');
    await _supa.staffResetMemberPinRpc(
      memberPhone: member.phone,
      newPin: newPin,
      actorName: _actorName,
    );
    unawaited(_supa.logAuditEventRpc(
      action: 'RESET_MEMBER_PIN',
      entityType: 'members',
      entityId: member.id,
      summary: 'Reset PIN Member ${member.name} (${member.phone})',
      reason: 'Bantuan lupa PIN member',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
  }

  Future<PosReseller> saveResellerItem({
    String? id,
    required String name,
    required String shopName,
    required String phone,
    String address = '',
    String status = 'Aktif',
  }) async {
    if (!canManageCrm) {
      throw Exception('Kelola Reseller hanya untuk Owner atau Kepala Toko.');
    }
    if (name.trim().isEmpty) throw Exception('Nama reseller wajib diisi.');
    final existing = (id != null && id.isNotEmpty)
        ? firstOrNullOf(resellers.where((r) => r.id == id))
        : null;
    final saved = await _supa.saveResellerRecord(
      id: id,
      name: name,
      shopName: shopName,
      phone: phone,
      address: address,
      status: status,
      existingRawData: existing?.rawData ?? const {},
    );
    resellers = await _supa.fetchResellers();
    _notify();
    return saved;
  }

  Future<void> savePromoCodeItem({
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
    if (!canManageCrm) {
      throw Exception('Kelola Voucher Promo hanya untuk Owner atau Kepala Toko.');
    }
    if (code.trim().length < 3) throw Exception('Kode voucher minimal 3 karakter.');
    if (discountRp <= 0) throw Exception('Nominal diskon voucher harus > Rp 0.');
    await _supa.upsertPromoCodeRpc(
      id: id,
      code: code,
      title: title.trim().isEmpty ? 'Promo ${code.trim().toUpperCase()}' : title,
      description: description,
      discountRp: discountRp,
      minSpend: minSpend,
      maxUses: maxUses,
      expiresAt: expiresAt,
      active: active,
    );
    await refreshWave5Data();
  }

  Future<void> togglePromoCode(PosPromoCode v) async {
    if (!canManageCrm) throw Exception('Hanya Owner atau Kepala Toko.');
    await _supa.togglePromoCodeRpc(id: v.id, active: !v.active);
    await refreshWave5Data();
  }

  Future<void> deletePromoCode(PosPromoCode v) async {
    if (!canManageCrm) throw Exception('Hanya Owner atau Kepala Toko.');
    await _supa.deletePromoCodeRpc(v.id);
    await refreshWave5Data();
  }

  Future<void> savePointRewardItem({
    String? id,
    required String title,
    String description = '',
    required String rewardType,
    required int pointsCost,
    int discountRp = 0,
    String productId = '',
    String productName = '',
    int minSpend = 0,
    int validDays = 30,
    bool active = true,
  }) async {
    if (!canManageCrm) throw Exception('Kelola Hadiah Poin hanya untuk Owner atau Kepala Toko.');
    if (title.trim().isEmpty) throw Exception('Judul hadiah poin wajib diisi.');
    final r = PosPointReward(
      id: (id != null && id.isNotEmpty) ? id : generatePosId('RWD'),
      title: title.trim(),
      description: description.trim(),
      rewardType: rewardType,
      pointsCost: pointsCost.clamp(1, 9999999),
      discountRp: discountRp.clamp(0, 100000000),
      productId: productId.trim(),
      productName: productName.trim(),
      minSpend: minSpend.clamp(0, 100000000),
      validDays: validDays.clamp(1, 3650),
      active: active,
    );
    await _supa.savePointRewardRecord(r);
    await refreshWave5Data();
  }

  Future<void> deletePointReward(String id) async {
    if (!canManageCrm) throw Exception('Hanya Owner atau Kepala Toko.');
    await _supa.deletePointRewardRecord(id);
    await refreshWave5Data();
  }

  Future<int> enqueueWaBroadcastCampaign({
    required String messageTemplate,
    required int maxBatchCount, // 20 | 50 | 100 | 9999
    String tierFilter = 'ALL', // ALL | MEMBER_ONLY | GUEST_ONLY
    int minSpend = 0,
    String imageUrl = '',
  }) async {
    if (!canManageStoreSettings) throw Exception('WA Broadcast hanya untuk Owner atau Kepala Toko.');
    if (messageTemplate.trim().length < 5) {
      throw Exception('Teks pesan broadcast terlalu pendek.');
    }
    final pool = members.where((m) {
      if (normalizePhoneId(m.phone).length < 10) return false;
      if (tierFilter == 'MEMBER_ONLY' && m.isGuest) return false;
      if (tierFilter == 'GUEST_ONLY' && !m.isGuest) return false;
      if (minSpend > 0 && m.totalSpend < minSpend) return false;
      return true;
    }).take(maxBatchCount).toList();

    if (pool.isEmpty) throw Exception('Tidak ada kontak pelanggan yang sesuai filter.');
    final sent = await _supa.enqueueWaBroadcastBatch(
      targets: pool,
      templateText: messageTemplate.trim(),
      actorName: _actorName,
      imageUrl: imageUrl.trim(),
    );
    await refreshWave5Data();
    return sent;
  }

  Future<void> cancelPendingWaQueue() async {
    if (!canManageStoreSettings) throw Exception('Hanya Owner atau Kepala Toko.');
    await _supa.cancelPendingWaBroadcasts();
    await refreshWave5Data();
  }

  Future<void> patchStoreSettingsSafe(Map<String, dynamic> patch) async {
    if (!canManageStoreSettings) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat mengubah pengaturan toko.');
    }
    settings = await _supa.patchStoreSettings(patch);
    _notify();
  }

  Future<String> uploadBannerImage(Uint8List bytes) =>
      _supa.uploadPosMedia(bytes, folder: 'banners', filePrefix: 'banner');

  Future<String> uploadQrisStaticImage(Uint8List bytes) =>
      _supa.uploadPosMedia(bytes, folder: 'qris', filePrefix: 'qris_static');

  Future<String> uploadBroadcastImage(Uint8List bytes) =>
      _supa.uploadPosMedia(bytes, folder: 'broadcast', filePrefix: 'push_promo');

  /// Atur Popup Promo Katalog Pelanggan (nyalakan/matikan + batas waktu tayang otomatis).
  Future<void> saveBroadcastPopupSettings({
    required bool active,
    String title = '',
    String body = '',
    String imageUrl = '',
    String targetAction = 'promo_popup',
    int durationHours = 24,
  }) async {
    if (!canManageStoreSettings) {
      throw Exception('Pengaturan Popup Promo hanya untuk Owner atau Kepala Toko.');
    }
    final now = DateTime.now().toUtc();
    final expiresAt = active && durationHours > 0
        ? now.add(Duration(hours: durationHours)).toIso8601String()
        : '';
    final payload = <String, dynamic>{
      'id': active ? 'PROMO-${now.millisecondsSinceEpoch}' : '',
      'active': active,
      'title': active ? title.trim() : '',
      'body': active ? body.trim() : '',
      'imageUrl': active ? imageUrl.trim() : '',
      'targetAction': targetAction,
      'startAt': active ? now.toIso8601String() : '',
      'expiresAt': expiresAt,
      'sentAt': active ? now.toIso8601String() : '',
    };
    settings = await _supa.patchStoreSettings({'latestBroadcastPromo': payload});
    _notify();
  }

  /// Kirim Broadcast Push Notifikasi Massal ke APK Customer (via Edge Function `send-push`).
  Future<Map<String, dynamic>> sendCustomerPushBroadcast({
    required String title,
    required String body,
    String imageUrl = '',
    String targetAction = 'home',
    String targetMode = 'all',
    List<String> targetPhones = const [],
  }) async {
    if (!canManageStoreSettings) {
      throw Exception('Broadcast Push APK hanya untuk Owner atau Kepala Toko.');
    }
    if (title.trim().length < 3 || body.trim().length < 5) {
      throw Exception('Judul minimal 3 karakter & isi pesan minimal 5 karakter.');
    }
    final res = await _supa.broadcastCustomerPush(
      title: title,
      body: body,
      imageUrl: imageUrl,
      targetAction: targetAction,
      targetMode: targetMode,
      targetPhones: targetPhones,
    );
    unawaited(_supa.logAuditEventRpc(
      action: 'BROADCAST_PUSH_APK',
      entityType: 'push',
      entityId: generatePosId('PSH'),
      summary: 'Broadcast Push APK "$title" -> ${asInt(res['fcmSent'])}/${asInt(res['tokensFound'])} HP',
      reason: 'Promo Broadcast',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return res;
  }

  /// Simpan profil & 6 tarif ongkir + pin GPS cabang ke `store_settings.branches[]` (Strict Owner).
  Future<void> saveBranchProfile(PosBranch updatedBranch) async {
    if (!isStrictOwner) {
      throw Exception('Pengaturan profil GPS & tarif ongkir cabang khusus Strict Owner.');
    }
    final nextBranches = settings.branches.map((b) {
      return b.id == updatedBranch.id ? updatedBranch.toJson() : b.toJson();
    }).toList();
    settings = await _supa.patchStoreSettings({'branches': nextBranches});
    _notify();
  }

  /// Ambil log error klien dari tabel `nf_error_logs` khusus Owner.
  Future<List<Map<String, dynamic>>> fetchClientErrorLogs({int limit = 80}) async {
    if (!isStrictOwner) throw Exception('Log Error Sistem khusus Strict Owner.');
    return _supa.fetchErrorLogs(limit: limit);
  }

  Future<void> changeOwnerPin({
    required String newPin,
    String? newOwnerEmail,
  }) async {
    if (!isStrictOwner) throw Exception('Buka PIN Owner terlebih dahulu.');
    if (newPin.trim().length < 4) throw Exception('PIN Owner minimal 4 digit.');
    final email = (newOwnerEmail != null && newOwnerEmail.trim().isNotEmpty)
        ? newOwnerEmail.trim().toLowerCase()
        : (profile?.email ?? '');
    if (email.isEmpty || !email.contains('@')) {
      throw Exception('Email akun Owner tidak valid.');
    }
    await _supa.setOwnerSecurityRpc(ownerEmail: email, newPin: newPin);
  }

  Future<Map<String, dynamic>> loadStorageStats() =>
      _supa.getStorageMaintenanceStatsRpc();

  Future<void> runStorageCleanup({required bool proofs, int periodValue = 30}) async {
    if (!isStrictOwner) throw Exception('Pembersihan Storage khusus Strict Owner.');
    if (proofs) {
      await _supa.cleanupOldPaymentProofsRpc(months: periodValue);
    } else {
      await _supa.cleanupOldOrderMediaRpc(days: periodValue);
    }
  }

  Future<Map<String, dynamic>> fetchFullBackupPayload() async {
    if (!isStrictOwner) throw Exception('Backup database penuh khusus Strict Owner.');
    return _supa.exportFullBackupRpc();
  }

  // === 3. TIMBANG ULANG / STOCK OPNAME (MENDUKUNG SURPLUS `+` & MINUS `-`!) ===

  /// Reset stok trial cabang aktif menjadi `0` (khusus Strict Owner) —
  /// TIDAK mencatat log kerugian Waste & TIDAK mengubah kas laci/Office.
  Future<int> resetTrialStockToZero({bool includeSupplies = false}) async {
    if (!isStrictOwner) {
      throw Exception('Reset stok trial khusus untuk Owner.');
    }
    final targets = products.where((p) {
      if (!p.active) return false;
      if (p.isParcel || p.isMadeToOrderJuice) return false;
      if (!includeSupplies && p.isSupply) return false;
      return p.stock.abs() >= 0.001;
    }).toList();

    if (targets.isEmpty) return 0;

    final refId = generatePosId('RST');
    final items = targets
        .map((p) => <String, dynamic>{
              'product_id': p.id,
              'delta_qty': (-p.stock).round(),
              'reason': 'Reset Stok Trial → 0 (Mulai Stok Riil)',
            })
        .toList();

    // Jalankan bertahap per 25 item agar aman dari timeout jaringan
    for (var i = 0; i < items.length; i += 25) {
      final chunk = items.sublist(i, i + 25 > items.length ? items.length : i + 25);
      await _supa.batchAdjustStockAtomicRpc(
        items: chunk,
        reason: 'Reset Stok Trial → 0 (Mulai Stok Riil)',
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'RESET_TRIAL_STOCK',
      entityType: 'inventory',
      entityId: refId,
      summary:
          'Reset stok trial ${targets.length} item ke 0 (${includeSupplies ? "Buah + Bahan" : "Buah Saja"}) tanpa log susut',
      reason: 'Persiapan mulai stok fisik riil',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return targets.length;
  }

  /// Simpan Saldo Awal Stok Riil secara massal (1 layar) —
  /// TIDAK mencatat kerugian susut/waste dan TIDAK memotong kas belanja.
  /// Jika Owner juga mengubah HPP modal, HPP langsung ikut diperbarui secara akurat.
  Future<int> submitBulkOpeningStock(
    List<({PosProduct product, double targetBaseQty, double? newCost})> entries, {
    String note = '',
  }) async {
    if (!canInputOpeningStock) {
      throw Exception('Input Saldo Awal Stok Riil khusus untuk Owner atau Kepala Toko.');
    }
    final stockBatch = <Map<String, dynamic>>[];
    final costUpdates = <({PosProduct product, double newCost})>[];
    final refId = generatePosId('OPNINIT');
    final reasonText = note.trim().isEmpty
        ? 'Saldo Awal Stok Riil (Go-Live)'
        : 'Saldo Awal Stok Riil: ${note.trim()}';

    for (final e in entries) {
      final p = e.product;
      final safeTarget = e.targetBaseQty < 0 ? 0.0 : e.targetBaseQty;
      final delta = safeTarget - p.stock;
      final wantCost = canSeeHpp && e.newCost != null && e.newCost! > 0 && (e.newCost! - p.cost).abs() > 0.5;

      if (delta.abs() >= 0.001) {
        stockBatch.add({
          'product_id': p.id,
          'delta_qty': delta.round(),
          if (wantCost && delta > 0) 'new_unit_cost': e.newCost,
          'reason': reasonText,
        });
      }
      if (wantCost) {
        costUpdates.add((product: p, newCost: e.newCost!));
      }
    }

    if (stockBatch.isEmpty && costUpdates.isEmpty) {
      return 0;
    }

    for (var i = 0; i < stockBatch.length; i += 25) {
      final chunk = stockBatch.sublist(
        i,
        i + 25 > stockBatch.length ? stockBatch.length : i + 25,
      );
      await _supa.batchAdjustStockAtomicRpc(
        items: chunk,
        reason: reasonText,
        refId: refId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    for (final cu in costUpdates) {
      await _supa.saveProductMaster(
        product: cu.product.copyWith(cost: cu.newCost),
        isNew: false,
        branchId: activeBranchId,
      );
    }

    await refreshInventoryOnly();
    final affectedIds = <String>{
      ...stockBatch.map((e) => '${e['product_id']}'),
      ...costUpdates.map((e) => e.product.id),
    };
    unawaited(_supa.logAuditEventRpc(
      action: 'BULK_OPENING_STOCK',
      entityType: 'inventory',
      entityId: refId,
      summary: 'Input Saldo Awal Stok Riil ${affectedIds.length} produk (tanpa log waste/kas)',
      reason: reasonText,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return affectedIds.length;
  }

  Future<double> submitStockOpname({
    required PosProduct product,
    required double physicalBaseQty,
    required String note,
  }) async {
    if (!canStockOpnameWaste) {
      throw Exception('Jabatan Anda tidak memiliki izin Stock Opname & Waste (aktifkan di Office -> Jabatan & Akses).');
    }
    final delta = physicalBaseQty - product.stock;
    if (delta.abs() < 0.001) {
      throw Exception('Stok fisik sama persis dengan stok sistem (${formatQtyUnit(product.stock, product.unit)}).');
    }
    final isSurplus = delta > 0;
    final cleanNote = note.trim().isEmpty
        ? (isSurplus ? 'Timbang Ulang (Surplus/Lebih)' : 'Timbang Ulang (Susut/Kurang)')
        : 'Timbang Ulang: ${note.trim()}';
    final refId = generatePosId('OPN');

    await _supa.adjustStockAtomicRpc(
      productId: product.id,
      deltaQty: delta,
      reason: cleanNote,
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );

    // Jika susut (-), catat juga sebagai log susut agar terbaca di laporan Waste & Audit
    if (!isSurplus) {
      final absQty = delta.abs();
      final loss = ((absQty / unitDivisor(product.unit)) * product.cost).round();
      final w = await _supa.saveWasteLogRecord(PosWasteLog(
        id: generatePosId('WST'),
        date: DateTime.now().toUtc(),
        branchId: activeBranchId,
        productId: product.id,
        productName: product.name,
        unit: product.unit,
        qty: absQty,
        lossCost: loss,
        reason: cleanNote,
        actionType: 'Susut Alami / Timbang Ulang ($cleanNote)',
        logCategory: 'waste',
        staffName: _actorName,
      ));
      wasteLogs = [w, ...wasteLogs];
    }

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'STOCK_OPNAME',
      entityType: 'inventory',
      entityId: product.id,
      summary:
          'Opname ${product.name}: ${formatQtyUnit(product.stock, product.unit)} -> ${formatQtyUnit(physicalBaseQty, product.unit)} (${delta >= 0 ? '+' : ''}${formatQtyUnit(delta, product.unit)})',
      reason: cleanNote,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
    return delta;
  }

  // === 4. BUAH RUSAK (WASTE), VOID WASTE & PEMAKAIAN BAHAN ===

  Future<PosWasteLog> submitWasteLog({
    required PosProduct product,
    required double wasteBaseQty,
    required String reason,
  }) async {
    if (!canStockOpnameWaste) {
      throw Exception('Jabatan Anda tidak memiliki izin Stock Opname & Waste (aktifkan di Office -> Jabatan & Akses).');
    }
    if (wasteBaseQty <= 0) throw Exception('Jumlah buah rusak harus lebih dari 0.');
    final id = generatePosId('WST');
    final loss = ((wasteBaseQty / unitDivisor(product.unit)) * product.cost).round();

    await _supa.adjustStockAtomicRpc(
      productId: product.id,
      deltaQty: -wasteBaseQty,
      reason: 'Buah Rusak/Waste: ${reason.trim()}',
      refId: id,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );

    final saved = await _supa.saveWasteLogRecord(PosWasteLog(
      id: id,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: product.id,
      productName: product.name,
      unit: product.unit,
      qty: wasteBaseQty,
      lossCost: loss,
      reason: reason.trim().isEmpty ? 'Busuk / Rusak' : reason.trim(),
      actionType: '🗑️ Buah Rusak (${reason.trim().isEmpty ? 'Busuk / Rusak' : reason.trim()})',
      logCategory: 'waste',
      staffName: _actorName,
      recipeSnapshot: product.juiceRecipe.isNotEmpty ? product.juiceRecipe : product.parcelRecipe,
    ));
    wasteLogs = [saved, ...wasteLogs];
    await refreshInventoryOnly();
    _notify();
    return saved;
  }

  Future<void> voidWasteLog({
    required PosWasteLog log,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat membatalkan catatan Waste.');
    }
    if (log.isVoided) return;
    final cleanReason = reason.trim().isEmpty ? 'Salah input waste' : reason.trim();

    await _supa.adjustStockAtomicRpc(
      productId: log.productId,
      deltaQty: log.qty,
      reason: 'VOID Waste (${log.id}): $cleanReason',
      refId: log.id,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );
    await _supa.markWasteLogVoided(log, reason: cleanReason, actor: _actorName);

    wasteLogs = wasteLogs
        .map((w) => w.id == log.id
            ? PosWasteLog(
                id: w.id,
                date: w.date,
                branchId: w.branchId,
                productId: w.productId,
                productName: w.productName,
                unit: w.unit,
                qty: w.qty,
                lossCost: w.lossCost,
                reason: w.reason,
                staffName: w.staffName,
                status: 'voided',
                recipeSnapshot: w.recipeSnapshot,
                rawData: w.rawData,
              )
            : w)
        .toList();
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_WASTE',
      entityType: 'waste_logs',
      entityId: log.id,
      summary: 'Batalkan Waste ${log.productName} (+${formatQtyUnit(log.qty, log.unit)})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  Future<PosSupplyUsage> submitSupplyUsage({
    required PosProduct item,
    required double qty,
    required String note,
  }) async {
    if (!canStockOpnameWaste) {
      throw Exception('Jabatan Anda tidak memiliki izin Stock Opname & Waste (aktifkan di Office -> Jabatan & Akses).');
    }
    if (qty <= 0) throw Exception('Jumlah pemakaian bahan harus lebih dari 0.');
    final id = generatePosId('SUPU');
    await _supa.adjustStockAtomicRpc(
      productId: item.id,
      deltaQty: -qty,
      reason: 'Pakai Bahan: ${note.trim().isEmpty ? 'Operasional Toko' : note.trim()}',
      refId: id,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );
    final saved = await _supa.saveSupplyUsageRecord(PosSupplyUsage(
      id: id,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      itemId: item.id,
      itemName: item.name,
      unit: item.unit,
      qty: qty,
      note: note.trim().isEmpty ? 'Operasional Toko' : note.trim(),
      staffName: _actorName,
    ));
    supplyUsages = [saved, ...supplyUsages];
    await refreshInventoryOnly();
    _notify();
    return saved;
  }

  /// VOID Pemakaian Bahan & Perlengkapan — mengembalikan stok bahan atomik + jejak audit.
  Future<void> voidSupplyUsageRecord({
    required PosSupplyUsage usage,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat membatalkan pemakaian bahan.');
    }
    if (usage.isVoided) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Alasan pembatalan wajib diisi demi audit.');
    }
    if (usage.itemId.isNotEmpty && usage.qty > 0) {
      try {
        await _supa.adjustStockAtomicRpc(
          productId: usage.itemId,
          deltaQty: usage.qty,
          reason: 'VOID Pakai Bahan (${usage.id}): $cleanReason',
          refId: usage.id,
          actor: _actorName,
          branchId: activeBranchId,
          preventNegative: false,
        );
      } catch (e) {
        if (!'$e'.toUpperCase().contains('PRODUK_TIDAK_DITEMUKAN')) rethrow;
      }
    }
    await _supa.markSupplyUsageVoided(usage, reason: cleanReason, actor: _actorName);
    supplyUsages = supplyUsages
        .map((u) => u.id == usage.id
            ? PosSupplyUsage(
                id: u.id,
                date: u.date,
                branchId: u.branchId,
                itemId: u.itemId,
                itemName: u.itemName,
                unit: u.unit,
                qty: u.qty,
                note: u.note,
                staffName: u.staffName,
                status: 'voided',
                voidReason: cleanReason,
                rawData: u.rawData,
              )
            : u)
        .toList();
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_SUPPLY_USAGE',
      entityType: 'supply_usages',
      entityId: usage.id,
      summary: 'VOID Pemakaian Bahan ${usage.itemName} (+${formatQtyUnit(usage.qty, usage.unit)})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// VOID Produksi Dapur (Jus / Buah Potong / Rakit Parsel) — balik stok produk jadi & kembalikan semua bahan baku atomik!
  Future<void> voidKitchenProductionLog({
    required PosWasteLog log,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat membatalkan log produksi dapur.');
    }
    if (log.isVoided) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Alasan pembatalan produksi wajib diisi.');
    }
    final linkedPoId = asStr(log.rawData['linkedPoId']);
    final targetProd = firstOrNullOf(products.where((p) => p.id == log.productId)) ??
        firstOrNullOf(products.where((p) => p.name.toLowerCase() == log.productName.toLowerCase()));
    final comps = log.recipeSnapshot.isNotEmpty
        ? log.recipeSnapshot
        : (targetProd != null
            ? (targetProd.juiceRecipe.isNotEmpty ? targetProd.juiceRecipe : targetProd.parcelRecipe)
            : const <PosRecipeIngredient>[]);

    final batch = <Map<String, dynamic>>[];
    if (linkedPoId.isEmpty && targetProd != null && log.qty > 0) {
      batch.add({
        'product_id': targetProd.id,
        'delta_qty': -log.qty.round(),
        'reason': 'VOID Produksi (${log.id}): $cleanReason',
      });
    }
    if (log.qty > 0) {
      for (final c in comps) {
        if (c.id.isEmpty || c.qty <= 0) continue;
        batch.add({
          'product_id': c.id,
          'delta_qty': (c.qty * log.qty).round(),
          'reason': 'Pengembalian Bahan VOID (${log.id})',
        });
      }
    }
    if (batch.isNotEmpty) {
      try {
        await _supa.batchAdjustStockAtomicRpc(
          items: batch,
          reason: 'VOID Produksi ${log.productName}',
          refId: log.id,
          actor: _actorName,
          branchId: activeBranchId,
          preventNegative: false,
        );
      } catch (e) {
        if (!'$e'.toUpperCase().contains('PRODUK_TIDAK_DITEMUKAN')) rethrow;
      }
    }
    await _supa.markWasteLogVoided(log, reason: cleanReason, actor: _actorName);
    wasteLogs = wasteLogs
        .map((w) => w.id == log.id
            ? PosWasteLog(
                id: w.id,
                date: w.date,
                branchId: w.branchId,
                productId: w.productId,
                productName: w.productName,
                unit: w.unit,
                qty: w.qty,
                lossCost: w.lossCost,
                reason: w.reason,
                actionType: w.actionType,
                logCategory: w.logCategory,
                voidReason: cleanReason,
                staffName: w.staffName,
                status: 'voided',
                recipeSnapshot: w.recipeSnapshot,
                rawData: w.rawData,
              )
            : w)
        .toList();
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_PRODUCTION',
      entityType: 'waste_logs',
      entityId: log.id,
      summary: 'VOID Produksi ${log.productName} (${formatQtyUnit(log.qty, log.unit)})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// VOID Laporan Tutup Shift (Strict Owner) + sinkron VOID setoran shift di Buku Kas Office (`CB-SHF-<id>`).
  Future<bool> voidShiftLogRecord({
    required PosShiftLog log,
    required String reason,
  }) async {
    if (!isStrictOwner) {
      throw Exception('Pembatalan (VOID) laporan shift khusus Pemilik Toko (Strict Owner).');
    }
    if (log.isVoided) return false;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Alasan pembatalan shift wajib diisi.');
    }
    final officeVoided = await _supa.markShiftLogVoided(
      log,
      reason: cleanReason,
      actor: _actorName,
    );
    shiftLogs = shiftLogs
        .map((s) => s.id == log.id
            ? PosShiftLog(
                id: s.id,
                openedAt: s.openedAt,
                closedAt: s.closedAt,
                cashier: s.cashier,
                initialCash: s.initialCash,
                cashSales: s.cashSales,
                cashInManual: s.cashInManual,
                cashExpenses: s.cashExpenses,
                expectedCash: s.expectedCash,
                actualCash: s.actualCash,
                discrepancy: s.discrepancy,
                status: s.status,
                qrisSales: s.qrisSales,
                transferSales: s.transferSales,
                depositToOffice: s.depositToOffice,
                note: s.note,
                durianRecap: s.durianRecap,
                checklist: s.checklist,
                recordStatus: 'voided',
                voidReason: cleanReason,
                voidedBy: _actorName,
                rawData: s.rawData,
              )
            : s)
        .toList();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_SHIFT_LOG',
      entityType: 'shift_logs',
      entityId: log.id,
      summary: 'VOID Laporan Shift ${log.id} (${log.cashier})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
    return officeVoided;
  }

  // === 5. DAPUR: PRODUKSI JUS, BUAH POTONG & RAKIT / BONGKAR PARSEL ===

  /// Tambah cepat menu Jus / Parsel langsung dari dalam Modal Dapur Produksi.
  Future<PosProduct> createQuickKitchenProduct({
    required String name,
    required bool isParcel,
    required double sellPrice,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw Exception(isParcel ? 'Nama paket parsel wajib diisi.' : 'Nama menu jus wajib diisi.');
    }
    final cat = isParcel ? 'Parsel & Gift' : '🍹 Aneka Jus Buah';
    final unit = isParcel ? 'Paket' : 'Cup';
    final id = generatePosId('PRD');
    final draft = PosProduct(
      id: id,
      name: cleanName,
      category: cat,
      unit: unit,
      barcode: autoGenerateBarcode(cat),
      price: sellPrice > 0 ? sellPrice : (isParcel ? 150000 : 10000),
      cost: 0,
      stock: 0,
      minStock: isParcel ? 1 : 5,
      active: true,
    );
    final saved = await _supa.saveProductMaster(
      product: draft,
      isNew: true,
      branchId: activeBranchId,
    );
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'CREATE_PRODUCT',
      entityType: 'inventory',
      entityId: saved.id,
      summary: 'Tambah menu dapur cepat ${saved.name} ($cat)',
      reason: 'Buat cepat dari Modal Produksi Dapur',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return saved;
  }

  /// Pindahkan buah mulai kematangan dari Rak Display -> Wadah Olahan (Jus / Buah Potong)
  /// + opsional catat bagian busuk dibuang (susut).
  Future<void> moveToOlahanStock({
    required PosProduct product,
    required double olahanQty,
    double wasteQty = 0,
    String note = '',
  }) async {
    if (olahanQty <= 0 && wasteQty <= 0) {
      throw Exception('Masukkan jumlah buah untuk Wadah Olahan atau Busuk.');
    }
    final refId = generatePosId('OLH');
    final reasonText = note.trim().isNotEmpty
        ? 'Sortir Wadah Olahan: ${note.trim()}'
        : 'Sortir Buah Kematangan ke Wadah Olahan';

    await _supa.moveToOlahanRpc(
      productId: product.id,
      olahanQty: olahanQty,
      wasteQty: wasteQty,
      reason: reasonText,
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
    );

    if (wasteQty > 0) {
      final lossRp = ((wasteQty / unitDivisor(product.unit)) * product.cost).round();
      final act =
          '🗑️ Busuk Sortir Olahan (${product.name} • ${formatQtyUnit(wasteQty, product.unit)})';
      final wLog = await _supa.saveWasteLogRecord(PosWasteLog(
        id: generatePosId('WST'),
        date: DateTime.now().toUtc(),
        branchId: activeBranchId,
        productId: product.id,
        productName: product.name,
        unit: product.unit,
        qty: wasteQty,
        lossCost: lossRp,
        reason: act,
        actionType: act,
        logCategory: 'waste',
        staffName: _actorName,
      ));
      wasteLogs = [wLog, ...wasteLogs];
    }

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'SORT_TO_OLAHAN',
      entityType: 'inventory',
      entityId: product.id,
      summary:
          'Sortir ${product.name}: +${formatQtyUnit(olahanQty, product.unit)} ke Olahan${wasteQty > 0 ? ', Busuk ${formatQtyUnit(wasteQty, product.unit)}' : ''}',
      reason: reasonText,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// Nolkan sisa Wadah Olahan secara cepat (tombol "Wadah Habis (0)")
  /// ketika wadah fisik buah kematangan di toko sudah kosong — sisa kecil selisih kulit/trim
  /// otomatis dicatat ke laporan penyusutan tanpa mengubah stok Rak Display.
  Future<double> clearOlahanStock({
    required PosProduct product,
    String note = '',
  }) async {
    final live =
        firstOrNullOf(products.where((e) => e.id == product.id)) ?? product;
    final qty = live.olahanStock;
    if (qty <= 0) {
      throw Exception('Wadah Olahan ${live.name} sudah 0.');
    }

    final refId = generatePosId('OLZ');
    final reasonText = note.trim().isNotEmpty
        ? 'Wadah Olahan Habis (0): ${note.trim()}'
        : 'Wadah Olahan Habis (0) — Susut Kulit/Trim';

    await _supa.adjustStockAtomicRpc(
      productId: live.id,
      deltaQty: -qty,
      reason: reasonText,
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
      sourceMode: 'olahan_only',
    );

    final lossRp = ((qty / unitDivisor(live.unit)) * live.cost).round();
    final act =
        '🧹 Wadah Olahan Habis (${live.name} • Susut ${formatQtyUnit(qty, live.unit)})';
    final wLog = await _supa.saveWasteLogRecord(PosWasteLog(
      id: generatePosId('WST'),
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: live.id,
      productName: live.name,
      unit: live.unit,
      qty: qty,
      lossCost: lossRp,
      reason: act,
      actionType: act,
      logCategory: 'waste',
      staffName: _actorName,
    ));
    wasteLogs = [wLog, ...wasteLogs];

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'CLEAR_OLAHAN',
      entityType: 'inventory',
      entityId: live.id,
      summary:
          'Wadah Olahan ${live.name} dinolkan (susut ${formatQtyUnit(qty, live.unit)}, Display tetap)',
      reason: reasonText,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
    return qty;
  }

  Future<void> produceKitchenBatch({
    required PosProduct targetProduct,
    required int buildCount,
    required List<PosRecipeIngredient> ingredients,
    int serviceFeePerUnit = 0,
    double? sellPriceOverride,
    bool isParcel = false,
    PosParcelOrder? linkedPo,
    bool skipAddFinishedStock = false,
    String? resolvePendingParcelTaskId,
  }) async {
    if (buildCount <= 0) throw Exception('Jumlah produksi minimal 1.');
    if (ingredients.isEmpty) throw Exception('Tambahkan minimal 1 bahan baku.');

    // HPP murni modal bahan baku (biaya jasa hanya untuk Saran Harga Jual, selaras Web POS!)
    var unitCost = 0.0;
    final batchItems = <Map<String, dynamic>>[];
    final poTag = linkedPo != null
        ? ' [PO #${linkedPo.orderCode}]'
        : (skipAddFinishedStock ? ' [Parsel Dadakan]' : '');

    for (final ing in ingredients) {
      final p = firstOrNullOf(products.where((x) => x.id == ing.id));
      final div = p != null ? unitDivisor(p.unit) : 1.0;
      if (p != null) {
        unitCost += (ing.qty / div) * p.cost;
      }
      final useOlahanFirst = !isParcel && p != null && !p.isSupply;
      final rawNeed = ing.qty * buildCount;
      final effUnit = (ing.unit.isNotEmpty ? ing.unit : (p?.unit ?? 'Gram')).toLowerCase();
      final isWeightOrVol = effUnit == 'gram' || effUnit == 'ml';
      final num deltaVal = isWeightOrVol
          ? -rawNeed.round()
          : -double.parse(rawNeed.toStringAsFixed(3));
      batchItems.add({
        'product_id': ing.id,
        'delta_qty': deltaVal,
        'reason':
            '${isParcel ? 'Rakit Parsel' : 'Produksi Jus'}: ${targetProduct.name} ($buildCount ${targetProduct.unit})$poTag',
        if (useOlahanFirst) 'source_mode': 'olahan_first',
      });
    }

    // Jika merakit langsung untuk PO pelanggan / melengkapi Parsel Dadakan yang sudah terjual,
    // stok buah/wadah dipotong TANPA menambah stok etalase!
    if (linkedPo == null && !skipAddFinishedStock) {
      batchItems.insert(0, {
        'product_id': targetProduct.id,
        'delta_qty': buildCount,
        'new_unit_cost': unitCost.round().toDouble(),
        'reason': isParcel
            ? 'Rakit Parsel ($buildCount ${targetProduct.unit})'
            : 'Produksi Jus ($buildCount ${targetProduct.unit})',
      });
    }

    final refId = generatePosId(isParcel ? 'RKT' : 'JUS');
    await _supa.batchAdjustStockAtomicRpc(
      items: batchItems,
      reason: '${isParcel ? 'Rakit Parsel' : 'Produksi Jus'} (${targetProduct.name})$poTag',
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );

    final nextRaw = Map<String, dynamic>.from(targetProduct.rawData);
    if (isParcel) {
      nextRaw['parcelServiceFee'] = serviceFeePerUnit;
    } else {
      nextRaw['juiceServiceFee'] = serviceFeePerUnit;
    }
    final nextPrice = (sellPriceOverride != null && sellPriceOverride > 0)
        ? sellPriceOverride
        : targetProduct.price;

    // Simpan resep terbaru & harga jual terbaru ke master produk agar produksi berikutnya 1-tap otomatis terisi!
    await _supa.saveProductMaster(
      product: targetProduct.copyWith(
        active: true,
        price: nextPrice,
        cost: unitCost > 0 ? unitCost.round().toDouble() : targetProduct.cost,
        juiceRecipe: isParcel ? targetProduct.juiceRecipe : ingredients,
        parcelRecipe: isParcel ? ingredients : targetProduct.parcelRecipe,
        rawData: nextRaw,
      ),
      isNew: false,
      branchId: activeBranchId,
    );

    // Catat ke nf_waste_logs dengan logCategory `kitchen_production` & totalLoss: 0 agar tampil di Laporan Produksi Dapur!
    final jasaTxt = serviceFeePerUnit > 0 ? ' | Jasa ${formatRupiah(serviceFeePerUnit)}' : '';
    final actionText = isParcel
        ? '🎁 Rakit Parsel (+$buildCount ${targetProduct.unit}$jasaTxt$poTag)'
        : '🍹 Produksi Jus (+$buildCount ${targetProduct.unit}$jasaTxt)';
    final prodLog = await _supa.saveWasteLogRecord(PosWasteLog(
      id: refId,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: targetProduct.id,
      productName: targetProduct.name,
      unit: targetProduct.unit,
      qty: buildCount.toDouble(),
      lossCost: 0,
      reason: actionText,
      actionType: actionText,
      logCategory: 'kitchen_production',
      staffName: _actorName,
      recipeSnapshot: ingredients,
      rawData: {
        'serviceFee': serviceFeePerUnit,
        'costPrice': unitCost.round(),
        if (linkedPo != null) 'linkedPoId': linkedPo.id,
      },
    ));
    wasteLogs = [prodLog, ...wasteLogs];

    if (linkedPo != null) {
      try {
        await markParcelPoAssembled(linkedPo);
      } catch (_) {}
    }

    if (resolvePendingParcelTaskId != null &&
        resolvePendingParcelTaskId.isNotEmpty) {
      await dismissPendingParcelTask(resolvePendingParcelTaskId);
    }

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: isParcel ? 'ASSEMBLE_PARCEL' : 'PRODUCE_JUICE',
      entityType: 'inventory',
      entityId: targetProduct.id,
      summary:
          '${isParcel ? 'Rakit' : 'Produksi'} $buildCount ${targetProduct.unit} ${targetProduct.name} (${ingredients.length} bahan)$poTag',
      reason: 'Produksi Dapur POS',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
  }

  /// Produksi Buah Potong Mika (1 Mika 1 Jenis / 1 Mika Mix Campur dari buah kualitas turun)
  /// + opsional pencatatan bagian busuk/kupas terbuang (Gram) agar stok & susut akurat 100%!
  Future<PosProduct> produceCutFruitBatch({
    PosProduct? existingProduct,
    String newProductName = '',
    required double sellPrice,
    required int buildCount,
    required List<PosRecipeIngredient> ingredientsPerMika,
    required String cutFruitMode, // 'single' | 'mix'
    required String sourceQuality, // 'turun_grade' | 'segar'
    int serviceFeePerMika = 0,
    PosProduct? trimWasteProduct,
    double trimWasteBaseQty = 0,
  }) async {
    if (buildCount <= 0) throw Exception('Jumlah mika produksi minimal 1.');
    if (ingredientsPerMika.isEmpty) {
      throw Exception('Tambahkan minimal 1 buah / kemasan mika.');
    }

    var target = existingProduct;
    if (target == null) {
      final cleanName = newProductName.trim();
      if (cleanName.isEmpty) {
        throw Exception('Nama menu Buah Potong baru wajib diisi.');
      }
      target = await saveProductItem(
        name: cleanName,
        category: 'Buah Potong / Pack',
        unit: 'Pack',
        barcode: autoGenerateBarcode('Buah Potong / Pack'),
        price: sellPrice > 0 ? sellPrice : 10000,
        cost: 0,
        initialStock: 0,
        minStock: 3,
        active: true,
      );
    }

    // HPP murni modal buah + kemasan mika (jasa kupas hanya untuk saran harga jual)
    var unitCost = 0.0;
    final batchItems = <Map<String, dynamic>>[];

    for (final ing in ingredientsPerMika) {
      final p = firstOrNullOf(products.where((x) => x.id == ing.id));
      final div = p != null ? unitDivisor(p.unit) : 1.0;
      if (p != null) {
        unitCost += (ing.qty / div) * p.cost;
      }
      final useOlahanFirst = p != null && !p.isSupply;
      batchItems.add({
        'product_id': ing.id,
        'delta_qty': -(ing.qty * buildCount).round(),
        'reason': 'Produksi Buah Potong: ${target.name} ($buildCount Pack)',
        if (useOlahanFirst) 'source_mode': 'olahan_first',
      });
    }

    if (trimWasteProduct != null && trimWasteBaseQty > 0) {
      batchItems.add({
        'product_id': trimWasteProduct.id,
        'delta_qty': -trimWasteBaseQty.round(),
        'reason': 'Buang Busuk Kupas Buah Potong (${target.name})',
      });
    }

    batchItems.insert(0, {
      'product_id': target.id,
      'delta_qty': buildCount,
      'new_unit_cost': unitCost.round().toDouble(),
      'reason': 'Produksi Buah Potong ($buildCount Pack)',
    });

    final refId = generatePosId('PTG');
    await _supa.batchAdjustStockAtomicRpc(
      items: batchItems,
      reason: 'Produksi Buah Potong (${target.name})',
      refId: refId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );

    final nextRaw = Map<String, dynamic>.from(target.rawData);
    nextRaw['cutFruitType'] = cutFruitMode;
    nextRaw['cutFruitRecipe'] = ingredientsPerMika.map((e) => e.toJson()).toList();
    nextRaw['cutFruitServiceFee'] = serviceFeePerMika;
    nextRaw['sourceCondition'] = sourceQuality;

    await _supa.saveProductMaster(
      product: target.copyWith(
        active: true,
        price: sellPrice > 0 ? sellPrice : target.price,
        cost: unitCost.round().toDouble(),
        rawData: nextRaw,
      ),
      isNew: false,
      branchId: activeBranchId,
    );

    final modeTxt = cutFruitMode == 'mix' ? 'Mix Campur' : '1 Jenis';
    final qualTxt = sourceQuality == 'turun_grade' ? 'Kualitas Turun' : 'Segar';
    final jasaTxt = serviceFeePerMika > 0 ? ' | Jasa ${formatRupiah(serviceFeePerMika)}' : '';
    final actionText =
        '🥗 Produksi Buah Potong (+$buildCount Pack | $modeTxt • $qualTxt$jasaTxt)';

    final prodLog = await _supa.saveWasteLogRecord(PosWasteLog(
      id: refId,
      date: DateTime.now().toUtc(),
      branchId: activeBranchId,
      productId: target.id,
      productName: target.name,
      unit: target.unit,
      qty: buildCount.toDouble(),
      lossCost: 0,
      reason: actionText,
      actionType: actionText,
      logCategory: 'kitchen_production',
      staffName: _actorName,
      recipeSnapshot: ingredientsPerMika,
      rawData: {
        'cutFruitMode': cutFruitMode,
        'sourceQuality': sourceQuality,
        'serviceFee': serviceFeePerMika,
        'costPrice': unitCost.round(),
      },
    ));
    wasteLogs = [prodLog, ...wasteLogs];

    if (trimWasteProduct != null && trimWasteBaseQty > 0) {
      final trimLoss =
          ((trimWasteBaseQty / unitDivisor(trimWasteProduct.unit)) * trimWasteProduct.cost).round();
      final trimAct =
          '🗑️ Busuk Kupas Buah Potong (${target.name} • ${formatQtyUnit(trimWasteBaseQty, trimWasteProduct.unit)})';
      final trimLog = await _supa.saveWasteLogRecord(PosWasteLog(
        id: generatePosId('WST'),
        date: DateTime.now().toUtc(),
        branchId: activeBranchId,
        productId: trimWasteProduct.id,
        productName: trimWasteProduct.name,
        unit: trimWasteProduct.unit,
        qty: trimWasteBaseQty,
        lossCost: trimLoss,
        reason: trimAct,
        actionType: trimAct,
        logCategory: 'waste',
        staffName: _actorName,
      ));
      wasteLogs = [trimLog, ...wasteLogs];
    }

    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'PRODUCE_CUT_FRUIT',
      entityType: 'inventory',
      entityId: target.id,
      summary:
          'Produksi $buildCount Pack ${target.name} ($modeTxt, ${ingredientsPerMika.length} bahan)',
      reason: qualTxt,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    return target;
  }

  Future<void> disassembleParcelBatch({
    required PosProduct parcelProduct,
    required int count,
    required List<PosRecipeIngredient> restoreIngredients,
  }) async {
    if (count <= 0) throw Exception('Jumlah bongkar minimal 1.');
    if (parcelProduct.stock < count) {
      throw Exception('Stok ${parcelProduct.name} kurang (${formatQtyUnit(parcelProduct.stock, parcelProduct.unit)}).');
    }
    final batchItems = <Map<String, dynamic>>[
      {
        'product_id': parcelProduct.id,
        'delta_qty': -count,
        'reason': 'Bongkar Parsel ($count ${parcelProduct.unit})',
      },
      for (final ing in restoreIngredients)
        {
          'product_id': ing.id,
          'delta_qty': (ing.qty * count).round(),
          'reason': 'Kembali Bahan Bongkar ${parcelProduct.name}',
        },
    ];
    await _supa.batchAdjustStockAtomicRpc(
      items: batchItems,
      reason: 'Bongkar Parsel (${parcelProduct.name})',
      refId: generatePosId('BKR'),
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );
    await refreshInventoryOnly();
  }

  // === 6. MUTASI STOK ANTAR CABANG ===

  Future<void> submitStockTransfer({
    required String fromBranchId,
    required String toBranchId,
    required String mode, // send | request | instant
    required List<PosStockTransferItem> items,
    required String note,
  }) async {
    if (mode == 'instant' && !isStrictOwner) {
      throw Exception('Transfer Instan antar cabang khusus Pemilik (Strict Owner)!');
    }
    if (fromBranchId == toBranchId) {
      throw Exception('Cabang asal dan tujuan harus berbeda.');
    }
    if (items.isEmpty) throw Exception('Tambahkan minimal 1 produk untuk dimutasi.');

    final res = await _supa.createStockTransferRpc(
      fromBranchId: fromBranchId,
      toBranchId: toBranchId,
      mode: mode,
      items: items,
      note: note,
      actor: _actorName,
    );
    final notifyBranch = mode == 'request' ? fromBranchId : toBranchId;
    final trfCode = asStr(res['transferCode'], asStr(res['transfer_code'], 'TRF'));
    unawaited(_supa.dispatchOrderPush({
      'action': 'stock_transfer_push',
      'target_branch_id': notifyBranch,
      'transfer_id': asStr(res['id']),
      'title': mode == 'request'
          ? '📥 Permintaan Stok dari ${settings.branchById(toBranchId).name}'
          : '🚚 Kiriman Stok Masuk ($trfCode)',
      'body':
          '${items.length} item dari ${settings.branchById(fromBranchId).name} → ${settings.branchById(toBranchId).name}${note.trim().isNotEmpty ? ' • ${note.trim()}' : ''}',
    }));
    await Future.wait([refreshInventoryOnly(), refreshWave4Data(includeAudit: false)]);
  }

  Future<void> dispatchStockTransfer(String transferId) async {
    await _supa.dispatchRequestedTransferRpc(transferId: transferId, actor: _actorName);
    await Future.wait([refreshInventoryOnly(), refreshWave4Data(includeAudit: false)]);
  }

  Future<void> receiveStockTransfer({
    required PosStockTransfer transfer,
    required List<PosStockTransferItem> receivedItems,
    required String note,
  }) async {
    await _supa.receiveStockTransferRpc(
      transferId: transfer.id,
      receivedItems: receivedItems,
      note: note,
      actor: _actorName,
    );
    await Future.wait([refreshInventoryOnly(), refreshWave4Data(includeAudit: false)]);
  }

  Future<void> cancelStockTransfer(String transferId, {required String reason}) async {
    await _supa.cancelStockTransferRpc(
      transferId: transferId,
      reason: reason.trim().isEmpty ? 'Dibatalkan' : reason.trim(),
      actor: _actorName,
    );
    await Future.wait([refreshInventoryOnly(), refreshWave4Data(includeAudit: false)]);
  }

  // === 7. EVENT CFD & KEEP / GARANSI DURIAN ===

  Future<PosCfdSession> startCfdSession({
    required String title,
    required String eventDate,
    required String crew,
    required List<PosCfdItem> items,
  }) async {
    if (items.isEmpty) throw Exception('Tambahkan minimal 1 buah yang dibawa ke CFD.');
    final cfdId = generatePosId('CFD');
    await _supa.batchAdjustStockAtomicRpc(
      items: items
          .map((it) => {
                'product_id': it.productId,
                'delta_qty': -it.broughtQty.round(),
                'reason': 'Berangkat CFD ($title)',
              })
          .toList(),
      reason: 'Berangkat CFD ($title)',
      refId: cfdId,
      actor: _actorName,
      branchId: activeBranchId,
      preventNegative: false,
    );
    final saved = await _supa.saveCfdSessionRecord(PosCfdSession(
      id: cfdId,
      branchId: activeBranchId,
      title: title.trim().isEmpty ? 'Event CFD' : title.trim(),
      eventDate: eventDate,
      crew: crew.trim().isEmpty ? _actorName : crew.trim(),
      status: 'active',
      items: items,
      departedAt: DateTime.now().toUtc(),
    ));
    cfdSessions = [saved, ...cfdSessions];
    await refreshInventoryOnly();
    _notify();
    return saved;
  }

  Future<PosCfdSession> closeCfdSession({
    required PosCfdSession session,
    required List<double> returnedBaseQtys,
    required int cashTotal,
    required int qrisTotal,
    required int expenseTotal,
    String closeNote = '',
  }) async {
    final returnAdds = <Map<String, dynamic>>[];
    final updatedItems = <PosCfdItem>[];
    var estHpp = 0;
    var estRev = 0;

    for (var i = 0; i < session.items.length; i++) {
      final it = session.items[i];
      final ret = (i < returnedBaseQtys.length ? returnedBaseQtys[i] : 0.0)
          .clamp(0.0, it.broughtQty);
      final sold = (it.broughtQty - ret).clamp(0.0, it.broughtQty);
      final div = unitDivisor(it.unit);
      estHpp += ((sold / div) * it.unitCost).round();
      estRev += ((sold / div) * it.unitPrice).round();
      if (ret > 0) {
        returnAdds.add({
          'product_id': it.productId,
          'delta_qty': ret.round(),
          'reason': 'Sisa Pulang CFD (${session.title})',
        });
      }
      updatedItems.add(PosCfdItem(
        productId: it.productId,
        productName: it.productName,
        unit: it.unit,
        unitCost: it.unitCost,
        unitPrice: it.unitPrice,
        broughtQty: it.broughtQty,
        returnedQty: ret,
      ));
    }

    if (returnAdds.isNotEmpty) {
      await _supa.batchAdjustStockAtomicRpc(
        items: returnAdds,
        reason: 'Sisa Pulang CFD (${session.title})',
        refId: session.id,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    final netProfit = (cashTotal + qrisTotal) - expenseTotal - estHpp;
    final closed = PosCfdSession(
      id: session.id,
      branchId: session.branchId,
      title: session.title,
      eventDate: session.eventDate,
      crew: session.crew,
      status: 'closed',
      items: updatedItems,
      cashTotal: cashTotal,
      qrisTotal: qrisTotal,
      expenseTotal: expenseTotal,
      estHpp: estHpp,
      estRevenue: estRev,
      netProfit: netProfit,
      closeNote: closeNote.trim(),
      departedAt: session.departedAt,
      closedAt: DateTime.now().toUtc(),
      rawData: session.rawData,
    );
    final saved = await _supa.saveCfdSessionRecord(closed);
    await _supa.bridgeCfdToOfficeRpc(
      cfdId: saved.id,
      cashAmount: cashTotal,
      qrisAmount: qrisTotal,
      expenseAmount: expenseTotal,
      note: closeNote.trim().isEmpty ? saved.title : closeNote.trim(),
      staffName: _actorName,
      entryDate: saved.eventDate,
      branchId: activeBranchId,
    );
    cfdSessions = cfdSessions.map((c) => c.id == saved.id ? saved : c).toList();
    await refreshInventoryOnly();
    _notify();
    return saved;
  }

  Future<PosDurianHold> saveDurianHold({
    required String holdType, // keep | retur
    required String customerName,
    required String customerPhone,
    required String itemLabel,
    required int totalPrice,
    required String paymentStatus,
    String pickupEst = '-',
    String note = '',
  }) async {
    if (customerName.trim().isEmpty || itemLabel.trim().isEmpty) {
      throw Exception('Nama pelanggan dan jenis durian wajib diisi.');
    }
    final saved = await _supa.saveDurianHoldRecord(PosDurianHold(
      id: generatePosId('DUR'),
      branchId: activeBranchId,
      holdType: holdType,
      customerName: customerName.trim(),
      customerPhone: normalizePhoneId(customerPhone),
      itemLabel: itemLabel.trim(),
      totalPrice: totalPrice,
      paymentStatus: paymentStatus,
      status: 'active',
      pickupEst: pickupEst.trim().isEmpty ? '-' : pickupEst.trim(),
      note: note.trim(),
      createdAt: DateTime.now().toUtc(),
      createdBy: _actorName,
    ));
    durianHolds = [saved, ...durianHolds];
    _notify();
    return saved;
  }

  Future<void> markDurianHoldDone(PosDurianHold hold) async {
    final updated = PosDurianHold(
      id: hold.id,
      branchId: hold.branchId,
      holdType: hold.holdType,
      customerName: hold.customerName,
      customerPhone: hold.customerPhone,
      itemLabel: hold.itemLabel,
      weightGram: hold.weightGram,
      totalPrice: hold.totalPrice,
      paymentStatus: hold.paymentStatus,
      status: 'picked_up',
      pickupEst: hold.pickupEst,
      note: hold.note,
      createdAt: hold.createdAt,
      createdBy: hold.createdBy,
      resolvedBy: _actorName,
      resolvedAt: DateTime.now().toUtc(),
      rawData: hold.rawData,
    );
    final saved = await _supa.saveDurianHoldRecord(updated);
    durianHolds = durianHolds.map((h) => h.id == saved.id ? saved : h).toList();
    _notify();
  }

  // === 8. VOID KAS KELUAR (MULTI-ITEM SAFE!), VOID NOTA, RETUR & PELUNASAN PIUTANG ===

  /// VOID Kas Keluar — **MEMPERBAIKI WEB BUG #1**:
  /// Jika Kas Keluar berasal dari Smart Purchase multi-item (`linkedPurchaseId`),
  /// seluruh `items[]` faktur kulakan ikut dibalik stoknya secara atomik!
  Future<void> voidExpenseRecord({
    required PosExpense expense,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Hanya Owner atau Kepala Toko yang dapat membatalkan Kas Keluar.');
    }
    if ((expense.isKulakanCash || expense.linkedPurchaseId.isNotEmpty) && !isStrictOwner) {
      throw Exception('Pembatalan (VOID) Kas Kulakan / Faktur Pembelian khusus Strict Owner.');
    }
    if (expense.isVoided) return;
    final cleanReason = reason.trim().isEmpty ? 'Salah input kas' : reason.trim();

    if (expense.linkedPurchaseId.isNotEmpty) {
      final pur = firstOrNullOf(purchases.where((p) => p.id == expense.linkedPurchaseId));
      if (pur != null && !pur.isVoided) {
        final revItems = pur.effectiveItems
            .where((it) => it.productId.isNotEmpty && it.baseQty > 0)
            .map((it) => {
                  'product_id': it.productId,
                  'delta_qty': -it.baseQty.round(),
                  'reason': 'VOID Faktur Kulakan ${pur.id}: $cleanReason',
                })
            .toList();
        if (revItems.isNotEmpty) {
          await _supa.batchAdjustStockAtomicRpc(
            items: revItems,
            reason: 'VOID Kulakan ${pur.id}',
            refId: pur.id,
            actor: _actorName,
            branchId: activeBranchId,
            preventNegative: false,
          );
        }
        await _supa.markPurchaseVoided(pur, reason: cleanReason, actor: _actorName);
        purchases = purchases
            .map((p) => p.id == pur.id
                ? PosPurchase.fromRow({...p.rawData, 'id': p.id, 'status': 'voided'})
                : p)
            .toList();
        await refreshInventoryOnly();
      }
    }

    await _supa.markExpenseVoided(expense, reason: cleanReason, actor: _actorName);
    expenses = expenses
        .map((e) => e.id == expense.id
            ? PosExpense(
                id: e.id,
                date: e.date,
                cashier: e.cashier,
                description: e.description,
                amount: e.amount,
                category: e.category,
                status: 'voided',
                linkedPurchaseId: e.linkedPurchaseId,
                voidReason: cleanReason,
                rawData: e.rawData,
              )
            : e)
        .toList();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_EXPENSE',
      entityType: 'expenses',
      entityId: expense.id,
      summary: 'VOID Kas Keluar ${expense.description} (${formatRupiah(expense.amount)})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// VOID Nota Transaksi — RBAC Kepala Toko / Owner, mengembalikan stok/bahan resep + poin member!
  Future<void> voidTransaction({
    required PosTransaction tx,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Pembatalan (VOID) nota khusus Owner atau Kepala Toko!');
    }
    if (tx.isCancelled) return;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Alasan pembatalan (VOID) wajib diisi demi jejak audit.');
    }

    final restoreItems = <Map<String, dynamic>>[];
    for (final it in tx.items) {
      if (it.id.startsWith('POITEM-') ||
          it.id.startsWith('PO-') ||
          it.id.startsWith('ONGKIR-') ||
          it.id == 'PO-ITEM') continue;
      if (it.skipStockDeduction && it.juiceRecipe.isNotEmpty) {
        for (final ing in it.juiceRecipe) {
          restoreItems.add({
            'product_id': ing.id,
            'delta_qty': (ing.qty * it.qty).round(),
            'reason': 'VOID Nota ${tx.id} (Bahan Jus)',
          });
        }
      } else if (!it.skipStockDeduction && it.id.isNotEmpty) {
        restoreItems.add({
          'product_id': it.id,
          'delta_qty': it.qty.round(),
          'reason': 'VOID Nota ${tx.id}',
        });
      }
    }

    if (restoreItems.isNotEmpty) {
      await _supa.batchAdjustStockAtomicRpc(
        items: restoreItems,
        reason: 'VOID Nota ${tx.id}: $cleanReason',
        refId: tx.id,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    }

    await _supa.updateTransactionRecord(
      tx,
      newStatus: 'cancelled',
      patch: {
        'status': 'cancelled',
        'voidReason': cleanReason,
        'voidedBy': _actorName,
        'voidedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );

    if (tx.buyerMode == 'member' && tx.customerPhone.isNotEmpty) {
      await _supa.voidMemberTxRpc(
        memberPhone: tx.customerPhone,
        txId: tx.id,
        pointsRedeemed: tx.pointsRedeemed,
        pointsEarned: tx.pointsEarned,
        voucherId: tx.voucherId,
        actor: _actorName,
      );
    }

    transactions = await _supa.fetchRecentTransactions(activeBranchId);
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'VOID_TRANSACTION',
      entityType: 'transactions',
      entityId: tx.id,
      summary: 'VOID Nota ${tx.id} (${formatRupiah(tx.total)}, ${tx.customerName})',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// Retur Pelanggan (parsial atau penuh): kembalikan stok layak jual / catat waste + refund kas laci.
  Future<void> processCustomerReturn({
    required PosTransaction tx,
    required PosTxLineItem item,
    required double returnQty,
    required int refundAmount,
    required bool restoreToStock, // true = kembali layak jual, false = rusak/waste
    required bool refundFromCashDrawer,
    required String reason,
  }) async {
    if (!canVoidReturn) {
      throw Exception('Retur & Refund Pelanggan hanya untuk Owner atau Kepala Toko.');
    }
    final alreadyReturned = tx.returnLogs
        .where((r) => asStr(r['itemId'], asStr(r['productId'])) == item.id)
        .fold<double>(0, (s, r) => s + asDouble(r['qty']));
    final remainingQty = (item.qty - alreadyReturned).clamp(0.0, item.qty);
    if (remainingQty <= 0) {
      throw Exception('Item ${item.name} pada nota ini sudah diretur seluruhnya.');
    }
    if (returnQty <= 0 || returnQty > remainingQty + 0.001) {
      throw Exception(
        'Jumlah retur melebihi sisa yang dapat diretur (${formatQtyUnit(remainingQty, item.unit)}).',
      );
    }
    final cleanReason = reason.trim().isEmpty ? 'Retur pelanggan' : reason.trim();
    final retId = generatePosId('RET');

    if (restoreToStock && item.id.isNotEmpty && !item.id.startsWith('POITEM-')) {
      await _supa.adjustStockAtomicRpc(
        productId: item.id,
        deltaQty: returnQty,
        reason: 'Retur Layak Jual (${tx.id}): $cleanReason',
        refId: retId,
        actor: _actorName,
        branchId: activeBranchId,
        preventNegative: false,
      );
    } else if (!restoreToStock && item.id.isNotEmpty) {
      final loss = ((returnQty / unitDivisor(item.unit)) * item.cost).round();
      final w = await _supa.saveWasteLogRecord(PosWasteLog(
        id: generatePosId('WST'),
        date: DateTime.now().toUtc(),
        branchId: activeBranchId,
        productId: item.id,
        productName: item.name,
        unit: item.unit,
        qty: returnQty,
        lossCost: loss,
        reason: 'Retur Rusak (${tx.id}): $cleanReason',
        actionType: '🗑️ Retur Rusak (${tx.id}): $cleanReason',
        logCategory: 'waste',
        staffName: _actorName,
      ));
      wasteLogs = [w, ...wasteLogs];
    }

    if (refundFromCashDrawer && refundAmount > 0) {
      final exp = await _supa.saveExpenseRecord(
        branchId: activeBranchId,
        cashier: _actorName,
        description: 'Refund Retur ${tx.id} — ${item.name} ($cleanReason)',
        amount: refundAmount,
        category: 'retur_penjualan',
      );
      expenses = [exp, ...expenses];
    }

    final nextLogs = [
      ...tx.returnLogs,
      {
        'id': retId,
        'at': DateTime.now().toUtc().toIso8601String(),
        'itemId': item.id,
        'itemName': item.name,
        'qty': returnQty,
        'unit': item.unit,
        'refundAmount': refundAmount,
        'restoreToStock': restoreToStock,
        'refundFromCashDrawer': refundFromCashDrawer,
        'reason': cleanReason,
        'actor': _actorName,
      },
    ];
    await _supa.updateTransactionRecord(
      tx,
      patch: {'returns': nextLogs, 'returnLogs': nextLogs},
    );

    transactions = await _supa.fetchRecentTransactions(activeBranchId);
    await refreshInventoryOnly();
    unawaited(_supa.logAuditEventRpc(
      action: 'CUSTOMER_RETURN',
      entityType: 'transactions',
      entityId: tx.id,
      summary: 'Retur ${item.name} (${formatQtyUnit(returnQty, item.unit)}) refund ${formatRupiah(refundAmount)}',
      reason: cleanReason,
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  /// Pelunasan Nota Piutang + sinkron otomatis ke Office!
  Future<void> settlePiutangTransaction({
    required PosTransaction tx,
    required String paidMethod, // Tunai | QRIS | Transfer
  }) async {
    if (!tx.isUnpaidPiutang) return;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _supa.updateTransactionRecord(
      tx,
      patch: {
        'piutangStatus': 'lunas',
        'piutangPaidMethod': paidMethod,
        'piutangPaidAt': nowIso,
        'piutangPaidBy': _actorName,
      },
    );
    await _supa.bridgeSettlePiutangSyncRpc(
      txId: tx.id,
      paidMethod: paidMethod,
      actorName: _actorName,
    );
    transactions = await _supa.fetchRecentTransactions(activeBranchId);
    unawaited(_supa.logAuditEventRpc(
      action: 'SETTLE_PIUTANG',
      entityType: 'transactions',
      entityId: tx.id,
      summary: 'Pelunasan Piutang ${tx.id} (${tx.customerName}) ${formatRupiah(tx.netDue)} via $paidMethod',
      reason: 'Pelunasan Piutang POS',
      actorName: _actorName,
      actorRole: _actorRole,
      branchId: activeBranchId,
    ));
    _notify();
  }

  Future<void> toggleTxQrisVerified(PosTransaction tx) async {
    final nextVal = !tx.qrisVerified;
    await _supa.updateTransactionRecord(tx, patch: {'qrisVerified': nextVal});
    transactions = await _supa.fetchRecentTransactions(activeBranchId);
    _notify();
  }

  // === 9. KARTU STOK & KOMPUTASI LAPORAN ===

  Future<List<PosStockMovement>> loadProductStockCard(String productId) =>
      _supa.fetchStockCardRpc(productId);

  Future<({List<PosStockMovement> rows, bool missingRpc})> loadStockFlowServerLogs(
    PosReportPeriod period,
  ) =>
      _supa.fetchStockMovementsReportRpc(
        startUtc: period.startUtc,
        endUtc: period.endUtc,
        branchId: activeBranchId,
      );

  /// Rekap Pergerakan Buah Keluar-Masuk deterministik per produk dari data rentang server.
  List<PosStockFlowRow> computeStockFlowRowsFromData({
    required PosReportPeriod period,
    required List<PosPurchase> rangePurchases,
    required List<PosTransaction> rangeTxs,
    required List<PosWasteLog> rangeWaste,
    required List<PosSupplyUsage> rangeSupplies,
  }) {
    final inMap = <String, double>{};
    final soldMap = <String, double>{};
    final wasteMap = <String, double>{};
    final otherMap = <String, double>{};

    for (final p in rangePurchases) {
      if (p.isVoided || !period.contains(p.date)) continue;
      for (final it in p.effectiveItems) {
        inMap[it.productId] = (inMap[it.productId] ?? 0) + it.baseQty;
      }
    }

    for (final tx in rangeTxs) {
      if (tx.isCancelled || !period.contains(tx.date)) continue;
      for (final it in tx.items) {
        if (it.isShippingItem) continue;
        if (it.skipStockDeduction && it.juiceRecipe.isNotEmpty) {
          for (final ing in it.juiceRecipe) {
            otherMap[ing.id] = (otherMap[ing.id] ?? 0) + (ing.qty * it.qty);
          }
        } else {
          soldMap[it.id] = (soldMap[it.id] ?? 0) + it.qty;
        }
      }
    }

    for (final w in rangeWaste) {
      if (w.isVoided || !period.contains(w.date)) continue;
      if (w.isKitchenProduction) {
        for (final ing in w.recipeSnapshot) {
          if (ing.id.isNotEmpty && ing.qty > 0) {
            otherMap[ing.id] = (otherMap[ing.id] ?? 0) + (ing.qty * w.qty);
          }
        }
      } else if (w.isPriveOwner) {
        otherMap[w.productId] = (otherMap[w.productId] ?? 0) + w.qty;
      } else {
        wasteMap[w.productId] = (wasteMap[w.productId] ?? 0) + w.qty;
      }
    }

    for (final u in rangeSupplies) {
      if (u.isVoided || !period.contains(u.date)) continue;
      otherMap[u.itemId] = (otherMap[u.itemId] ?? 0) + u.qty;
    }

    for (final c in cfdSessions) {
      final dt = c.closedAt ?? c.departedAt;
      if (dt == null || !period.contains(dt)) continue;
      for (final it in c.items) {
        final outQty = c.isActive ? it.broughtQty : it.soldQty;
        otherMap[it.productId] = (otherMap[it.productId] ?? 0) + outQty;
      }
    }

    final rows = products
        .map((p) => PosStockFlowRow(
              productId: p.id,
              name: p.name,
              category: p.category,
              unit: p.unit,
              inKulak: inMap[p.id] ?? 0,
              outSold: soldMap[p.id] ?? 0,
              outWaste: wasteMap[p.id] ?? 0,
              outOther: otherMap[p.id] ?? 0,
              currentStock: p.stock,
            ))
        .toList();

    rows.sort((a, b) {
      if (a.isMinus != b.isMinus) return a.isMinus ? -1 : 1;
      if (a.hasMove != b.hasMove) return a.hasMove ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }

  /// Rekap Pergerakan Buah Keluar-Masuk (shortcut cache lokal).
  List<PosStockFlowRow> computeStockFlowRows(PosReportPeriod period) =>
      computeStockFlowRowsFromData(
        period: period,
        rangePurchases: purchases,
        rangeTxs: transactions,
        rangeWaste: wasteLogs,
        rangeSupplies: supplyUsages,
      );
}
