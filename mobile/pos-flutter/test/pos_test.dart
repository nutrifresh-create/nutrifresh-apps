import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nutrifresh_pos/core/utils/pos_image_watermark.dart';
import 'package:nutrifresh_pos/core/services/pos_permission_helper.dart';
import 'package:nutrifresh_pos/core/config/pos_config.dart';
import 'package:nutrifresh_pos/core/services/pos_update_service.dart';
import 'package:nutrifresh_pos/core/services/nf_file_share.dart';
import 'package:nutrifresh_pos/core/utils/escpos_builder.dart';
import 'package:nutrifresh_pos/core/utils/pos_input_formatters.dart';
import 'package:nutrifresh_pos/core/utils/pos_wa_po_parser.dart';
import 'package:nutrifresh_pos/core/utils/qris_engine.dart';
import 'package:nutrifresh_pos/core/utils/terbilang.dart';
import 'package:nutrifresh_pos/data/services/pos_storage_service.dart';
import 'package:nutrifresh_pos/domain/models/pos_models.dart';
import 'package:nutrifresh_pos/ui/features/laporan/views/pos_report_exporter.dart';
import 'package:nutrifresh_pos/ui/features/shell/view_models/pos_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('QRIS EMVCo Dynamic Engine', () {
    test('builds valid dynamic Mandiri & BRI QRIS with CRC16', () {
      final mandiri = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultMandiriPayload,
        125000,
      );
      expect(mandiri.contains('5406125000'), isTrue);
      expect(QrisEngine.isValidTlv(mandiri), isTrue);

      final bri = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultBriPayload,
        85000,
      );
      expect(bri.contains('540585000'), isTrue);
      expect(QrisEngine.isValidTlv(bri), isTrue);
    });
  });

  group('Durian Bundle & Weighing Pricing', () {
    test('calculates 100k/4 (25k single) & 100k/3 (35k single) with remainder', () {
      // 4 butir = 100.000
      expect(
        calculateLineAmount(
          price: 25000,
          unit: 'Butir',
          qty: 4,
          bundleQty: 4,
          bundlePrice: 100000,
        ),
        100000,
      );
      // 5 butir = 100.000 + 25.000 = 125.000
      expect(
        calculateLineAmount(
          price: 25000,
          unit: 'Butir',
          qty: 5,
          bundleQty: 4,
          bundlePrice: 100000,
        ),
        125000,
      );
      // 3 butir = 100.000; 1 butir = 35.000; 4 butir = 135.000
      expect(
        calculateLineAmount(
          price: 35000,
          unit: 'Butir',
          qty: 3,
          bundleQty: 3,
          bundlePrice: 100000,
        ),
        100000,
      );
      expect(
        calculateLineAmount(
          price: 35000,
          unit: 'Butir',
          qty: 4,
          bundleQty: 3,
          bundlePrice: 100000,
        ),
        135000,
      );
      // Paket Durian Lokal resmi NutriFresh (25k->5=100k, 30k->4=100k, 40k->3=100k, 50k->2=100k)
      expect(calculateLineAmount(price: 25000, unit: 'Butir', qty: 5, bundleQty: 5, bundlePrice: 100000), 100000);
      expect(calculateLineAmount(price: 25000, unit: 'Butir', qty: 6, bundleQty: 5, bundlePrice: 100000), 125000);
      expect(calculateLineAmount(price: 30000, unit: 'Butir', qty: 4, bundleQty: 4, bundlePrice: 100000), 100000);
      expect(calculateLineAmount(price: 40000, unit: 'Butir', qty: 3, bundleQty: 3, bundlePrice: 100000), 100000);
      expect(calculateLineAmount(price: 50000, unit: 'Butir', qty: 2, bundleQty: 2, bundlePrice: 100000), 100000);

      final tierSku = PosProduct.fromRow({
        'id': 'NF-PARCEL-KERANJANG-200K',
        'name': 'Parcel Keranjang 200rb',
        'category': 'Parsel & Gift',
        'unit': 'Pcs',
        'price': 200000,
        'data': {'parcelTierVariant': true, 'parcelParentKey': 'Parcel Keranjang'},
      });
      expect(tierSku.isParcel, isTrue);
      expect(tierSku.isParcelTierVariant, isTrue);
      expect(tierSku.parcelParentKey, 'Parcel Keranjang');

      // Resolver URL foto katalog & visibilitas Thinwall vs Set Keranjang Parsel
      expect(
        resolvePosMediaUrl('assets/catalog/apel-candy.jpg'),
        'https://nutrifresh.my.id/assets/catalog/apel-candy.jpg',
      );
      expect(
        resolvePosMediaUrl('https://nutrifresh.my.id/assets/catalog/manggis.jpg?v=167'),
        'https://nutrifresh.my.id/assets/catalog/manggis.jpg?v=167',
      );
      final thinwall = PosProduct.fromRow({
        'id': 'BHN-THINWALL-3K',
        'name': 'Thinwall 3rb',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Pcs',
        'price': 3000,
        'cost': 2000,
        'img_url': 'assets/catalog/buah-potong-10k.jpg',
      });
      expect(thinwall.isSupply, isTrue);
      expect(thinwall.isHiddenInternal, isFalse);
      expect(thinwall.imgUrl, 'https://nutrifresh.my.id/assets/catalog/buah-potong-10k.jpg');

      final parcelSet = PosProduct.fromRow({
        'id': 'BHN-PARCEL-SET-25K',
        'name': 'Keranjang + Bunga & Wrap 25rb',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Pcs',
        'price': 0,
        'cost': 25000,
      });
      expect(parcelSet.isSupply, isTrue);
      expect(parcelSet.isHiddenInternal, isTrue);
    });

    test('isolates Durian portion inside mixed-fruit receipts', () {
      final tx = PosTransaction(
        id: 'TRX-1',
        date: DateTime.now(),
        cashier: 'Kasir',
        salesChannel: 'Offline / Toko',
        paymentMethod: 'QRIS',
        customerName: 'Budi',
        customerPhone: '081234567890',
        buyerMode: 'reguler',
        items: const [
          PosTxLineItem(
            id: 'dur-1',
            name: 'Durian Bawor Banyumas',
            category: 'Durian',
            unit: 'Gram',
            price: 100000,
            cost: 70000,
            totalLineCost: 70000,
            qty: 1000,
            subtotal: 100000,
          ),
          PosTxLineItem(
            id: 'apl-1',
            name: 'Apel Fuji',
            category: 'Buah Impor',
            unit: 'Gram',
            price: 50000,
            cost: 35000,
            totalLineCost: 35000,
            qty: 1000,
            subtotal: 50000,
          ),
        ],
        subtotalItems: 150000,
        total: 150000,
        totalCost: 105000,
        grossProfit: 45000,
        status: 'success',
      );
      final recap = PosDurianRecap.compute([tx]);
      expect(recap.txCount, 1);
      expect(recap.mixedTxCount, 1);
      expect(recap.totalNet, 100000);
      expect(recap.qris, 100000);
      expect(recap.totalProfit, 30000);
    });
  });

  group('ESC/POS Builder & Offline PIN Hash', () {
    test('builds sales & test receipts ending with partial cut command', () {
      final bytes = EscPosBuilder.buildTestPrint(
        printerName: 'RPP02N',
        thermalWidth: '58mm',
        storeName: 'NutriFresh',
      );
      expect(bytes.length, greaterThan(40));
      expect(bytes.sublist(bytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    });

    test('hashes offline PIN deterministically', () {
      final h1 = PosStorageService.hashPinOffline('EMP-1', '123456');
      final h2 = PosStorageService.hashPinOffline('EMP-1', '123456');
      final h3 = PosStorageService.hashPinOffline('EMP-1', '654321');
      expect(h1, equals(h2));
      expect(h1, isNot(equals(h3)));
    });
  });

  group('Negative Stock & Formatting', () {
    test('formats negative gram stock accurately', () {
      expect(formatQtyUnit(-2500, 'Gram'), '-2,5 Kg');
      expect(formatQtyUnit(500, 'Gram'), '500 gr');
    });
  });

  group('Mutable Cart & Bluetooth Printer Classification', () {
    test('upsertCartItem works even if cart starts from empty storage or const list', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final vm = PosViewModel();
      // Simulasikan state pasca-loadCartDraft & bahkan const [] sekalipun
      vm.cart = await PosStorageService.instance.loadCartDraft();
      const item = PosCartItem(
        productId: 'prod-blueberry',
        name: 'Blueberry',
        category: 'Buah Impor',
        unit: 'Pack',
        price: 50000,
        normalPrice: 50000,
        cost: 35000,
        qty: 1,
      );
      vm.upsertCartItem(item);
      expect(vm.cartItemCount, 1);
      expect(vm.cartGrandTotal, 50000);

      // Pastikan juga kebal jika list sempat berisi const []
      vm.cart = const [];
      vm.upsertCartItem(item);
      expect(vm.cartItemCount, 1);
      vm.stepCartItemQty(0, 1);
      expect(vm.cart.first.qty, 2);
      vm.removeCartItem(0);
      expect(vm.cartItemCount, 0);
      vm.dispose();
    });

    test('separates real thermal printers from earbuds, watch & PC', () {
      const rpp = PosBluetoothPrinter(name: 'RPP02N', address: '00:11:22:33:44:55', majorClass: 1536);
      const genericImaging = PosBluetoothPrinter(name: 'BT-Device', address: '00:11:22:33:44:56', majorClass: 1536);
      const earbuds = PosBluetoothPrinter(name: 'Haylou-GT1_R', address: '00:11:22:33:44:57', majorClass: 1024);
      const watch = PosBluetoothPrinter(name: 'HUAWEI Band 11 Pro-511', address: '00:11:22:33:44:58', majorClass: 1792);
      const pc = PosBluetoothPrinter(name: 'DESKTOP-7OG8NN7', address: '00:11:22:33:44:59', majorClass: 256);

      expect(rpp.isLikelyPrinter, isTrue);
      expect(genericImaging.isLikelyPrinter, isTrue);
      expect(earbuds.isLikelyPrinter, isFalse);
      expect(earbuds.isAudioDevice, isTrue);
      expect(watch.isLikelyPrinter, isFalse);
      expect(watch.isWearable, isTrue);
      expect(pc.isLikelyPrinter, isFalse);
      expect(pc.isComputerOrPhone, isTrue);
    });
  });

  group('Wave 3 Online Orders, PO Parsel & Thermal Labels', () {
    test('parses OnlineOrder lifecycle states & builds shipping label', () {
      final ord = PosOnlineOrder.fromRow({
        'id': 'ORD-101',
        'branch_id': 'cabang-1',
        'order_code': 'NF-101',
        'receipt_token': 'ABC123',
        'customer_name': 'Siti',
        'customer_phone': '081234567890',
        'delivery_mode': 'Kirim ke Rumah',
        'address': 'Jl. Rinjani No. 10 Cilacap',
        'payment_method': 'COD / Tunai',
        'order_status': 'Terkirim • Tunggu Setor COD',
        'estimated_total': 90000,
        'final_total': 95000,
        'shipping_fee': 5000,
        'items': [
          {'id': 'p1', 'name': 'Mangga Manalagi', 'unit': 'Gram', 'qty': 1000, 'price': 25000, 'subtotal': 25000},
        ],
      });
      expect(ord.grandTotal, 100000);
      expect(ord.isWaitingCodDeposit, isTrue);
      expect(ord.canSettleNow, isTrue);
      expect(ord.mapsUrl.contains('google.com/maps'), isTrue);

      final labelBytes = EscPosBuilder.buildShippingLabel(
        order: ord,
        settings: const PosStoreSettings(),
        branchName: 'Cabang 1',
      );
      expect(labelBytes.length, greaterThan(60));
      expect(labelBytes.sublist(labelBytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    });

    test('parses PO Parsel remainingDue & builds PO thermal sticker', () {
      final po = PosParcelOrder.fromRow({
        'id': 'PO-55',
        'order_code': 'PO-55',
        'customer_name': 'Dinas Pendidikan',
        'customer_phone': '081299998888',
        'delivery_date': '2026-12-24',
        'delivery_time': '09:00',
        'total_amount': 300000,
        'dp_amount': 100000,
        'payment_status': 'DP',
        'order_status': 'Selesai Dirakit',
        'items': [
          {
            'title': 'Parsel Premium',
            'qty': 2,
            'unitPrice': 150000,
            'subtotal': 300000,
            'deliveryMode': 'Diantar',
            'cardMessage': 'Selamat Hari Ibu',
          },
        ],
      });
      expect(po.remainingDue, 200000);
      expect(po.isAssembledReady, isTrue);
      final sticker = EscPosBuilder.buildPoSticker(
        po: po,
        settings: const PosStoreSettings(),
        branchName: 'Cabang 1',
      );
      expect(sticker.length, greaterThan(60));
      expect(sticker.sublist(sticker.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    });
  });

  group('Wave 4 Stock Flow, Financial Anti Double-Count & RBAC Excel Exports', () {
    test('does not double-count Prive & Kulakan Cash against Net Profit (Web Bug #4 fix)', () {
      final now = DateTime.now().toUtc();
      final txs = [
        PosTransaction(
          id: 'TRX-1',
          date: now,
          cashier: 'Kasir A',
          salesChannel: 'Offline / Toko',
          paymentMethod: 'Tunai',
          customerName: 'Budi',
          customerPhone: '',
          buyerMode: 'reguler',
          items: const [
            PosTxLineItem(
              id: 'p1',
              name: 'Durian Bawor',
              category: 'Durian',
              unit: 'Gram',
              price: 100000,
              cost: 60000,
              totalLineCost: 60000,
              qty: 1000,
              subtotal: 100000,
            ),
          ],
          subtotalItems: 100000,
          total: 100000,
          totalCost: 60000,
          grossProfit: 40000,
          status: 'success',
        ),
      ];
      final expenses = [
        PosExpense(
          id: 'EXP-1',
          date: now,
          cashier: 'Kasir A',
          description: 'Beli Plastik',
          amount: 5000,
          category: 'operasional',
        ),
        PosExpense(
          id: 'EXP-2',
          date: now,
          cashier: 'Owner',
          description: 'Tarik Prive Owner',
          amount: 20000,
          category: 'prive',
        ),
        PosExpense(
          id: 'EXP-3',
          date: now,
          cashier: 'Kasir A',
          description: 'Kulak Cash Pasar',
          amount: 30000,
          category: 'kulakan_cash',
          linkedPurchaseId: 'PUR-1',
        ),
      ];
      final waste = [
        PosWasteLog(
          id: 'WST-1',
          date: now,
          branchId: 'cabang-1',
          productId: 'p1',
          productName: 'Durian Bawor',
          unit: 'Gram',
          qty: 100,
          lossCost: 6000,
          reason: 'Susut',
        ),
      ];

      final fin = PosFinancialSummary.compute(
        txs: txs,
        expenses: expenses,
        wasteLogs: waste,
        cfdSessions: const [],
      );
      expect(fin.grossProfit, 40000);
      expect(fin.operatingExpenses, 5000);
      expect(fin.priveTotal, 20000);
      expect(fin.kulakanCashTotal, 30000);
      // Laba Bersih = 40.000 - 5.000 (operasional) - 6.000 (waste) = 29.000
      // (Prive 20rb & Kulakan Cash 30rb TIDAK mengurangi Laba Bersih!)
      expect(fin.netProfit, 29000);
    });

    test('hides HPP/Modal columns in Durian & Financial Excel exports for non-Owner RBAC', () {
      final now = DateTime.now().toUtc();
      final period = PosReportPeriod.fromKey('today');
      final txs = [
        PosTransaction(
          id: 'TRX-D1',
          date: now,
          cashier: 'Kasir A',
          salesChannel: 'Offline / Toko',
          paymentMethod: 'QRIS',
          customerName: 'Rina',
          customerPhone: '081234567890',
          buyerMode: 'reguler',
          items: const [
            PosTxLineItem(
              id: 'd1',
              name: 'Durian Musang King',
              category: 'Durian',
              unit: 'Gram',
              price: 200000,
              cost: 120000,
              totalLineCost: 120000,
              qty: 1000,
              subtotal: 200000,
            ),
            PosTxLineItem(
              id: 'f1',
              name: 'Apel Fuji',
              category: 'Buah Impor',
              unit: 'Gram',
              price: 50000,
              cost: 30000,
              totalLineCost: 30000,
              qty: 1000,
              subtotal: 50000,
            ),
          ],
          subtotalItems: 250000,
          total: 250000,
          totalCost: 150000,
          grossProfit: 100000,
          status: 'success',
        ),
      ];

      final staffBytes = PosReportExporter.buildDurianReportBytes(
        branchName: 'Cabang 1',
        period: period,
        periodTxs: txs,
        periodWaste: const [],
        periodHolds: const [],
        includeCost: false,
      );
      expect(staffBytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final staffXml = utf8.decode(staffBytes, allowMalformed: true);
      expect(staffXml.contains('Ringkasan_Durian'), isTrue);
      expect(staffXml.contains('Durian Musang King'), isTrue);
      expect(staffXml.contains('HPP Durian'), isFalse);
      expect(staffXml.contains('Laba Kotor Durian'), isFalse);

      final ownerBytes = PosReportExporter.buildDurianReportBytes(
        branchName: 'Cabang 1',
        period: period,
        periodTxs: txs,
        periodWaste: const [],
        periodHolds: const [],
        includeCost: true,
      );
      expect(ownerBytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final ownerXml = utf8.decode(ownerBytes, allowMalformed: true);
      expect(ownerXml.contains('HPP Durian'), isTrue);
      expect(ownerXml.contains('Laba Kotor Durian'), isTrue);
    });

    test('computes multi-item Smart Purchase effectiveItems & Stock Flow minus tracking', () {
      final now = DateTime.now().toUtc();
      final pur = PosPurchase.fromRow({
        'id': 'PUR-99',
        'purchase_date': now.toIso8601String(),
        'branch_id': 'cabang-1',
        'supplier_name': 'Petani Salak',
        'product_id': 'p-salak',
        'total_cost': 500000,
        'data': {
          'items': [
            {
              'productId': 'p-salak',
              'productName': 'Salak Pondoh',
              'unit': 'Gram',
              'mode': 'local',
              'baseQty': 40000,
              'unitCost': 10000,
              'subtotal': 400000,
            },
            {
              'productId': 'p-jeruk',
              'productName': 'Jeruk Medan',
              'unit': 'Gram',
              'mode': 'regular',
              'baseQty': 5000,
              'unitCost': 20000,
              'subtotal': 100000,
            },
          ],
        },
      });
      expect(pur.effectiveItems.length, 2);
      expect(pur.effectiveItems[0].baseQty, 40000);
      expect(pur.effectiveItems[1].productId, 'p-jeruk');
    });
  });

  group('Wave 4.1 & Wave 5: Internal Critical Stock, Cart Undo & CRM Models', () {
    test('marks internal Bahan & Perlengkapan with stock <= minStock as critical stock', () {
      final wrap = PosProduct.fromRow({
        'id': 'mat-wrap-20',
        'name': 'Wrapping Film 20',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Roll',
        'price': 0,
        'cost': 105070,
        'stock': 0,
        'min_stock': 1,
        'active': true,
      });
      expect(wrap.isSupply, isTrue);
      expect(wrap.isHiddenInternal, isTrue); // tersembunyi di etalase Kasir
      expect(wrap.isCriticalStock, isTrue); // TAMPIL di Stok Kritis & alert merah!

      final healthy = PosProduct.fromRow({
        'id': 'mat-wrap-35',
        'name': 'Wrapping Film 35',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Roll',
        'price': 0,
        'cost': 152924,
        'stock': 5,
        'min_stock': 1,
        'active': true,
      });
      expect(healthy.isCriticalStock, isFalse);
    });

    test('restores deleted or cleared cashier cart items via Undo', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final vm = PosViewModel();
      const itemA = PosCartItem(
        productId: 'p-alpukat',
        name: 'Alpukat Mentega',
        category: 'Buah Lokal',
        unit: 'Gram',
        price: 35000,
        normalPrice: 35000,
        cost: 22000,
        qty: 1000,
      );
      const itemB = PosCartItem(
        productId: 'p-apel',
        name: 'Apel Fuji',
        category: 'Buah Impor',
        unit: 'Gram',
        price: 45000,
        normalPrice: 45000,
        cost: 30000,
        qty: 500,
      );
      vm.upsertCartItem(itemA);
      vm.upsertCartItem(itemB);
      expect(vm.cartItemCount, 2);

      // 1. Hapus satu item lalu Urungkan
      vm.removeCartItem(0);
      expect(vm.cartItemCount, 1);
      expect(vm.canUndoCart, isTrue);
      expect(vm.undoCartLabel.contains('Alpukat Mentega'), isTrue);
      vm.undoLastCartRemoval();
      expect(vm.cartItemCount, 2);
      expect(vm.canUndoCart, isFalse);

      // 2. Kosongkan keranjang lalu Urungkan (pembulatan Gram 500gr x 45rb -> 23rb; 35rb + 23rb = 58rb)
      vm.clearCart(allowUndo: true);
      expect(vm.cartItemCount, 0);
      expect(vm.canUndoCart, isTrue);
      vm.undoLastCartRemoval();
      expect(vm.cartItemCount, 2);
      expect(vm.cartGrandTotal, 58000);
      vm.dispose();
    });

    test('parses Wave 5 PromoCode, PointReward & WaBroadcastItem accurately', () {
      final promo = PosPromoCode.fromRow({
        'id': 'prm-1',
        'code': 'ramadhan10',
        'title': 'Promo Ramadhan',
        'discount_rp': 15000,
        'min_spend': 100000,
        'max_uses': 50,
        'used_count': 3,
        'active': true,
      });
      expect(promo.code, 'RAMADHAN10');
      expect(promo.discountRp, 15000);
      expect(promo.minSpend, 100000);

      final reward = PosPointReward.fromRow({
        'id': 'rwd-1',
        'title': 'Voucher Belanja Rp 10.000',
        'points_cost': 100,
        'reward_type': 'voucher_rp',
        'discount_rp': 10000,
        'active': true,
      });
      expect(reward.pointsCost, 100);
      expect(reward.discountRp, 10000);

      final wa = PosWaBroadcastItem.fromRow({
        'id': 'wa-1',
        'campaign_id': 'CMP-1',
        'customer_name': 'Budi',
        'phone': '08123456789',
        'message_text': 'Halo Kak Budi',
        'status': 'pending',
        'created_at': DateTime.now().toIso8601String(),
      });
      expect(wa.isPending, isTrue);
      expect(wa.customerName, 'Budi');
    });

    test('uses permanent packageId and single active transfer bank account', () {
      expect(PosConfig.packageId, 'id.my.nutrifresh.pos');
      expect(PosConfig.oauthRedirectUrl, 'id.my.nutrifresh.pos://login-callback');
      expect(PosConfig.updateManifestUrl.endsWith('/update-pos.json'), isTrue);

      final sDefault = PosStoreSettings.fromRow(const {});
      expect(sDefault.transferActiveBank, 'bri');
      expect(sDefault.activeBankAccount.isBri, isTrue);
      expect(sDefault.activeBankAccount.accountNumber, '667001015597536');

      final sMandiri = PosStoreSettings.fromRow(const {'transferActiveBank': 'mandiri'});
      expect(sMandiri.transferActiveBank, 'mandiri');
      expect(sMandiri.activeBankAccount.isMandiri, isTrue);
      expect(sMandiri.activeBankAccount.accountNumber, '1350021037211');
      expect(sMandiri.bankAccountFor('bri').accountNumber, '667001015597536');
    });

    test('encodes monochrome RGBA to ESC/POS GS v 0 logo raster and prevents 58mm unit clipping', () {
      // 8x2 RGBA buffer: pixel (0,0) & (7,1) hitam pekat, lainnya putih
      final rgba = Uint8List(8 * 2 * 4);
      for (var i = 0; i < rgba.length; i += 4) {
        rgba[i] = 255;
        rgba[i + 1] = 255;
        rgba[i + 2] = 255;
        rgba[i + 3] = 255;
      }
      // (0,0) black -> bit 0x80 at byte 0
      rgba[0] = 0;
      rgba[1] = 0;
      rgba[2] = 0;
      // (7,1) black -> bit 0x01 at byte 1
      final idx71 = (1 * 8 + 7) * 4;
      rgba[idx71] = 0;
      rgba[idx71 + 1] = 0;
      rgba[idx71 + 2] = 0;

      final raster = EscPosBuilder.encodeRgbaToEscPosRaster(
        rgba: rgba,
        width: 8,
        height: 2,
      );
      expect(raster.sublist(0, 8), [0x1D, 0x76, 0x30, 0x00, 0x01, 0x00, 0x02, 0x00]);
      expect(raster[8], 0x80);
      expect(raster[9], 0x01);

      final receipt = EscPosBuilder.buildSalesReceipt(
        tx: PosTransaction(
          id: 'TRX-TEST-1',
          date: DateTime(2026, 12, 22, 21, 50),
          cashier: 'Kasir',
          branchId: 'cabang-1',
          salesChannel: 'Offline / Toko',
          buyerMode: 'reguler',
          customerName: 'Pelanggan Umum',
          customerPhone: '',
          paymentMethod: 'Tunai',
          status: 'active',
          subtotalItems: 150000,
          total: 150000,
          totalCost: 120000,
          grossProfit: 30000,
          cash: 200000,
          change: 50000,
          items: const [
            PosTxLineItem(
              id: 'p1',
              name: 'Durian Duri Hitam (Butiran)',
              category: 'Durian',
              unit: 'Pcs',
              qty: 1,
              price: 200000,
              cost: 120000,
              subtotal: 150000,
              totalLineCost: 120000,
              itemDiscount: 50000,
            ),
          ],
        ),
        settings: const PosStoreSettings(thermalWidth: '58mm'),
        branchName: 'Cabang 1',
        branchAddress: 'Jl. Rinjani',
        branchWa: '6289508011241',
        logoRasterBytes: raster,
      );
      // Pastikan perintah logo GS v 0 tertanam di awal struk & satuan '/Pcs' tidak terpotong!
      expect(receipt.contains(0x76), isTrue);
      final asciiStr = String.fromCharCodes(receipt.where((c) => c >= 32 && c < 127 || c == 10));
      expect(asciiStr.contains('200.000/Pcs'), isTrue);
    });

    test('enforces manual price + Berat/Butir options for Durian and clean 58mm Butir receipt', () {
      final durGram = PosProduct.fromRow(const {
        'id': 'NF-DURIAN-BAWOR',
        'name': 'Durian Bawor',
        'category': 'Durian',
        'unit': 'Gram',
        'price': 120000,
        'cost': 90000,
        'stock': 10000,
      });
      final durButir = PosProduct.fromRow(const {
        'id': 'NF-DURIAN-DURI-HITAM-BTR',
        'name': 'Durian Duri Hitam (Butiran)',
        'category': 'Durian',
        'unit': 'Pcs',
        'price': 200000,
        'cost': 140000,
        'stock': 10,
      });
      final apel = PosProduct.fromRow(const {
        'id': 'NF-APEL-FUJI',
        'name': 'Apel Fuji',
        'category': 'Buah Impor',
        'unit': 'Gram',
        'price': 40000,
        'cost': 30000,
        'stock': 5000,
      });

      // Semua Durian otomatis isManualPrice walau isDynamicPrice false/null di DB!
      expect(durGram.isDurian, isTrue);
      expect(durGram.isManualPrice, isTrue);
      expect(durButir.isDurian, isTrue);
      expect(durButir.isManualPrice, isTrue);
      expect(apel.isDurian, isFalse);
      expect(apel.isManualPrice, isFalse);

      // Durian manual via Berat (1.5 Kg x Rp 110.000/Kg = Rp 165.000)
      final cartGram = PosCartItem(
        productId: durGram.id,
        name: durGram.name,
        category: durGram.category,
        unit: 'Gram',
        price: 110000,
        normalPrice: durGram.price,
        cost: durGram.cost,
        qty: 1500,
        isCustomPrice: true,
        isDynamicPrice: true,
      );
      expect(cartGram.grossAmount, 165000);
      expect(formatQtyUnit(cartGram.qty, cartGram.unit), '1,5 Kg');

      // Durian manual via Butir Total Deal (2 Butir deal Rp 150.000 -> Rp 75.000/Butir)
      const dealNom = 150000;
      final derivedPerButir = (dealNom * unitDivisor('Butir') / 2.0).roundToDouble();
      final cartButir = PosCartItem(
        productId: durButir.id,
        name: durButir.name,
        category: durButir.category,
        unit: 'Butir',
        price: derivedPerButir,
        normalPrice: durButir.price,
        cost: durButir.cost,
        qty: 2,
        isCustomPrice: true,
        isDynamicPrice: true,
        customNominal: dealNom,
      );
      expect(derivedPerButir, 75000);
      expect(cartButir.grossAmount, 150000);
      expect(formatQtyUnit(cartButir.qty, cartButir.unit), '2 Butir');

      // Durian Total Deal via Berat (1.5 Kg deal Rp 150.000 -> Rp 100.000/Kg, BUKAN Rp 100/Kg!)
      final derivedPerKg = (dealNom * unitDivisor('Gram') / 1500.0).roundToDouble();
      expect(derivedPerKg, 100000);

      // Verifikasi struk 58mm untuk Durian Butir tidak terpotong (auto-ringkas ke Btr)
      final receipt = EscPosBuilder.buildSalesReceipt(
        tx: PosTransaction(
          id: 'TRX-DUR-1',
          date: DateTime(2026, 12, 22, 22, 0),
          cashier: 'Kasir',
          branchId: 'cabang-1',
          salesChannel: 'Offline / Toko',
          buyerMode: 'reguler',
          customerName: 'Pelanggan Umum',
          customerPhone: '',
          paymentMethod: 'Tunai',
          status: 'active',
          subtotalItems: 315000,
          total: 315000,
          totalCost: 225000,
          grossProfit: 90000,
          cash: 350000,
          change: 35000,
          items: [
            PosTxLineItem(
              id: durButir.id,
              name: durButir.name,
              category: 'Durian',
              unit: 'Butir',
              qty: 2,
              price: 75000,
              cost: 140000,
              subtotal: 150000,
              totalLineCost: 280000,
            ),
            PosTxLineItem(
              id: durGram.id,
              name: durGram.name,
              category: 'Durian',
              unit: 'Gram',
              qty: 1500,
              price: 110000,
              cost: 90000,
              subtotal: 165000,
              totalLineCost: 135000,
            ),
          ],
        ),
        settings: const PosStoreSettings(thermalWidth: '58mm'),
        branchName: 'Cabang 1',
        branchAddress: 'Jl. Rinjani',
        branchWa: '6289508011241',
      );
      final asciiStr = String.fromCharCodes(receipt.where((c) => c >= 32 && c < 127 || c == 10));
      expect(asciiStr.contains('75.000/Btr'), isTrue);
      expect(asciiStr.contains('110.000/Kg'), isTrue);
    });

    test('v2.7.0 formatter & Web-Flutter parity fixes (thousands, shipping, prive/prod, transfer, supplier, shift)', () {
      // 1. Auto titik ribuan & parser aman (fix bug 1.500 terbaca 1.5!)
      expect(formatIntThousands(1500), '1.500');
      expect(formatIntThousands(250000), '250.000');
      expect(parseFormattedInt('1.500'), 1500);
      expect(parseFormattedInt('Rp 250.000'), 250000);
      expect(parseFormattedDecimal('1.500'), 1500.0);
      expect(parseFormattedDecimal('250.000'), 250000.0);
      expect(parseFormattedDecimal('1,5'), 1.5);
      expect(parseFormattedDecimal('1.250,5'), 1250.5);
      expect(parseFormattedDecimal('1.5'), 1.5);
      expect(parseFormattedDecimal('0.500'), 0.5);
      expect(parseKgDecimal('5.255'), 5.255);
      expect(parseKgDecimal('0.500'), 0.5);
      expect(parseKgDecimal('1.500'), 1.5);

      const fmt = NfThousandsInputFormatter();
      final resFmt = fmt.formatEditUpdate(
        const TextEditingValue(text: '150', selection: TextSelection.collapsed(offset: 3)),
        const TextEditingValue(text: '1500', selection: TextSelection.collapsed(offset: 4)),
      );
      expect(resFmt.text, '1.500');
      expect(resFmt.selection.baseOffset, 5);

      // 2. Prive & Produksi Dapur TIDAK mengurangi Laba Bersih di PosFinancialSummary
      final wasteTrue = PosWasteLog.fromRow(const {
        'id': 'WST-1',
        'productName': 'Semangka',
        'qty': 500,
        'totalLoss': 5000,
        'actionType': '🗑️ Buah Rusak (Busuk)',
        'logCategory': 'waste',
      });
      final wastePrive = PosWasteLog.fromRow(const {
        'id': 'PRV-1',
        'productName': 'Durian Bawor',
        'qty': 1000,
        'totalLoss': 90000,
        'actionType': '🏠 Prive / Ke Rumah Owner',
        'logCategory': 'prive_owner',
      });
      final wasteProd = PosWasteLog.fromRow(const {
        'id': 'PTG-1',
        'productName': 'Buah Potong Mix',
        'qty': 5,
        'totalLoss': 25000,
        'actionType': '🥗 Produksi Buah Potong (+5 Pack)',
        'logCategory': 'kitchen_production',
      });
      expect(wasteTrue.isTrueWaste, isTrue);
      expect(wastePrive.isPriveOwner, isTrue);
      expect(wastePrive.isTrueWaste, isFalse);
      expect(wasteProd.isKitchenProduction, isTrue);
      expect(wasteProd.isTrueWaste, isFalse);

      final fin = PosFinancialSummary.compute(
        txs: const [],
        expenses: const [],
        wasteLogs: [wasteTrue, wastePrive, wasteProd],
        cfdSessions: const [],
      );
      expect(fin.wasteLossCost, 5000);

      // 3. Transfer Cabang toJson menyertakan receivedQty
      const trItem = PosStockTransferItem(
        productId: 'p1',
        name: 'Apel Fuji',
        unit: 'Gram',
        qty: 4850,
        cost: 30000,
      );
      final trJson = trItem.toJson();
      expect(trJson['receivedQty'], 4850);
      expect(trJson['received_qty'], 4850);

      // 4. Supplier membaca key Web 'commodity' & mempertahankan rawData
      final sup = PosSupplier.fromRow(const {
        'id': 'SUP-1',
        'name': 'Agen Buah A',
        'commodity': 'Apel, Anggur',
        'bankName': 'BRI',
        'bankAccount': '123456',
      });
      expect(sup.commodities, 'Apel, Anggur');
      expect(sup.bankAccount, '123456');

      // 5. Retur membaca key Web 'returns' & Shift membaca 'totalOmset' + 'recordStatus'
      final txRet = PosTransaction.fromRow(const {
        'id': 'TRX-R1',
        'total': 50000,
        'returns': [
          {'itemId': 'p1', 'qty': 500}
        ],
      });
      expect(txRet.returnLogs.length, 1);

      final shVoid = PosShiftLog.fromRow(const {
        'id': 'SHF-1',
        'recordStatus': 'voided',
        'voidReason': 'Dobel input',
        'durianRecap': {'txCount': 2, 'totalOmset': 300000, 'cashOmset': 150000},
      });
      expect(shVoid.isVoided, isTrue);
      expect(shVoid.durianRecap?.totalNet, 300000);
      expect(shVoid.durianRecap?.cash, 150000);

      // 6. Ongkir Maxim tercetak bersih 1 baris di struk thermal
      final shipReceipt = EscPosBuilder.buildSalesReceipt(
        tx: PosTransaction(
          id: 'TRX-SHIP-1',
          date: DateTime(2026, 12, 22, 23, 0),
          cashier: 'Kasir',
          branchId: 'cabang-1',
          salesChannel: 'WhatsApp',
          buyerMode: 'reguler',
          customerName: 'Bu Ani',
          customerPhone: '081234567890',
          paymentMethod: 'Transfer',
          status: 'success',
          subtotalItems: 65000,
          total: 65000,
          totalCost: 45000,
          grossProfit: 20000,
          items: const [
            PosTxLineItem(
              id: 'NF-APEL',
              name: 'Apel Fuji',
              category: 'Buah Impor',
              unit: 'Gram',
              qty: 1000,
              price: 50000,
              cost: 30000,
              subtotal: 50000,
              totalLineCost: 30000,
            ),
            PosTxLineItem(
              id: 'ONGKIR-MAXIM',
              name: 'Ongkir Maxim',
              category: 'Layanan',
              unit: 'Paket',
              qty: 1,
              price: 15000,
              cost: 15000,
              subtotal: 15000,
              totalLineCost: 15000,
              skipStockDeduction: true,
            ),
          ],
        ),
        settings: const PosStoreSettings(thermalWidth: '58mm'),
        branchName: 'Cabang 1',
        branchAddress: 'Jl. Rinjani',
        branchWa: '6289508011241',
      );
      final shipAscii = String.fromCharCodes(shipReceipt.where((c) => c >= 32 && c < 127 || c == 10));
      expect(shipAscii.contains('Ongkir Maxim'), isTrue);
      expect(shipAscii.contains('15.000/Paket'), isFalse);
    });
  });

  group('Gelombang 2 v2.7.1 — Smart Kulakan, Dapur, Obral & Stock Ops', () {
    test('parses PosPurchase voidReason/paidDate and PosDurianHold resolvedBy accurately', () {
      final pur = PosPurchase.fromRow(const {
        'id': 'PUR-W2-1',
        'supplierName': 'Agen Apel Malang',
        'productName': 'Apel Fuji (+1 item lain)',
        'qty': 10000,
        'unit': 'Gram',
        'totalCost': 350000,
        'paymentStatus': 'Lunas',
        'paidDate': '2026-12-22T12:00:00Z',
        'status': 'voided',
        'voidReason': 'Dobel input nota',
        'items': [
          {
            'productId': 'p-apel',
            'productName': 'Apel Fuji',
            'unit': 'Gram',
            'mode': 'import',
            'baseQty': 10000,
            'unitCost': 25000,
            'subtotal': 250000,
          },
          {
            'productId': 'p-pear',
            'productName': 'Pear Century',
            'unit': 'Gram',
            'mode': 'regular',
            'baseQty': 5000,
            'unitCost': 20000,
            'subtotal': 100000,
          },
        ],
      });
      expect(pur.isVoided, isTrue);
      expect(pur.voidReason, 'Dobel input nota');
      expect(pur.paidDate, isNotNull);
      expect(pur.effectiveItems.length, 2);

      final hold = PosDurianHold.fromRow(const {
        'id': 'DUR-W2-1',
        'holdType': 'retur',
        'customerName': 'Pak Joko',
        'customerPhone': '081234567890',
        'itemLabel': 'Durian Bawor 2,1 Kg',
        'totalPrice': 185000,
        'paymentStatus': 'Garansi Tukar',
        'status': 'picked_up',
        'createdBy': 'Kasir A',
        'resolvedBy': 'Kasir B',
      });
      expect(hold.isRetur, isTrue);
      expect(hold.isActive, isFalse);
      expect(hold.paymentStatus, 'Garansi Tukar');
      expect(hold.resolvedBy, 'Kasir B');
    });

    test('separates Partial Obral production log from true Waste loss log', () {
      final obralLog = PosWasteLog.fromRow(const {
        'id': 'OBR-1',
        'productId': 'p-obral',
        'productName': '[OBRAL] Mangga Manalagi',
        'unit': 'Gram',
        'qty': 2500,
        'totalLoss': 0,
        'actionType': '🔥 Terbitkan Promo Obral (2,5 Kg @Rp 18.000)',
        'logCategory': 'kitchen_production',
      });
      expect(obralLog.isKitchenProduction, isTrue);
      expect(obralLog.isTrueWaste, isFalse);

      final bongkarWaste = PosWasteLog.fromRow(const {
        'id': 'WST-BGK-1',
        'productId': 'p-apel',
        'productName': 'Apel Fuji',
        'unit': 'Gram',
        'qty': 1250,
        'totalLoss': 35000,
        'actionType': '🗑️ Busuk Bongkar Kulakan (Agen Malang • 1,25 Kg)',
        'logCategory': 'waste',
      });
      expect(bongkarWaste.isKitchenProduction, isFalse);
      expect(bongkarWaste.isPriveOwner, isFalse);
      expect(bongkarWaste.isTrueWaste, isTrue);
    });

    test('parses formatted Gram and Rupiah values without decimal misinterpretation', () {
      expect(parseFormattedInt('1.250'), 1250);
      expect(parseFormattedInt('250.000'), 250000);
      expect(formatIntThousands(1250), '1.250');
      expect(formatIntThousands(150000), '150.000');
      expect(parseFormattedDecimal('12,5'), 12.5);
    });
  });

  group('Gelombang 3 & 4 v2.8.0 — 14-Sheet .xlsx OOXML, Stock Valuation, PO & CRM', () {
    test('generates valid OOXML .xlsx ZIP with all 14 sheets and strict RBAC filtering', () {
      final now = DateTime.now().toUtc();
      final period = PosReportPeriod.fromKey('all');
      expect(period.label, 'Semua');
      expect(period.contains(DateTime.utc(2023, 6, 1)), isTrue);

      final products = [
        const PosProduct(
          id: 'p1',
          name: 'Apel Fuji',
          category: 'Buah Impor',
          unit: 'Gram',
          barcode: '20001',
          price: 40000,
          cost: 28000,
          stock: 5000, // 5 Kg -> modal 140k, rev 200k
          minStock: 1000,
          active: true,
        ),
        const PosProduct(
          id: 'p2',
          name: 'Anggur Minus',
          category: 'Buah Impor',
          unit: 'Gram',
          barcode: '20002',
          price: 65000,
          cost: 45000,
          stock: -1000,
          minStock: 1000,
          active: true,
        ),
      ];
      final val = PosStockValuation.compute(products);
      expect(val.totalModalValue, 140000);
      expect(val.totalPotentialRevenue, 200000);
      expect(val.activeSkuCount, 2);
      expect(val.minusSkuCount, 1);

      final txs = [
        PosTransaction(
          id: 'TRX-VOID-1',
          date: now,
          cashier: 'Kasir A',
          salesChannel: 'Offline / Toko',
          paymentMethod: 'Tunai',
          customerName: 'Test Void',
          customerPhone: '',
          buyerMode: 'reguler',
          items: const [],
          subtotalItems: 50000,
          total: 50000,
          totalCost: 30000,
          grossProfit: 20000,
          status: 'cancelled',
          voidReason: 'Salah ketik qty',
        ),
      ];
      final exps = [
        PosExpense(
          id: 'EXP-PRV',
          date: now,
          cashier: 'Owner',
          description: 'Prive Pribadi Owner',
          amount: 100000,
          category: 'prive',
        ),
      ];
      final fin = PosFinancialSummary.compute(
        txs: txs,
        expenses: exps,
        wasteLogs: const [],
        cfdSessions: const [],
      );

      final ownerXlsx = PosReportExporter.buildFull14SheetWorkbookBytes(
        branchName: 'Cabang 1',
        period: period,
        summary: fin,
        valuation: val,
        periodTxs: txs,
        periodExpenses: exps,
        periodShifts: const [],
        periodPurchases: const [],
        stockFlowRows: const [],
        periodWasteLogs: const [],
        periodSupplyUsages: const [],
        products: products,
        members: const [],
        includeCost: true,
      );
      expect(ownerXlsx.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final ownerStr = utf8.decode(ownerXlsx, allowMalformed: true);
      for (final sheet in const [
        '1_Ringkasan_Keuangan',
        '2_Penjualan_Nota',
        '3_Detail_Item_Terjual',
        '4_Produk_Terlaris',
        '5_Kas_Keluar_Masuk',
        '6_Tutup_Shift',
        '7_Kulakan_Supplier',
        '8_Buah_Keluar_Masuk',
        '9_Dapur_Jus_Potong_Parsel',
        '10_Buah_Rusak_Susut',
        '11_Pemakaian_Bahan',
        '12_Stok_Aset_Saat_Ini',
        '13_Database_Member',
        '14_Catatan_VOID',
      ]) {
        expect(ownerStr.contains(sheet), isTrue, reason: 'Missing sheet $sheet');
      }
      expect(ownerStr.contains('LABA BERSIH USAHA'), isTrue);
      expect(ownerStr.contains('Prive Pribadi Owner'), isTrue);
      expect(ownerStr.contains('Salah ketik qty'), isTrue);

      final staffXlsx = PosReportExporter.buildFull14SheetWorkbookBytes(
        branchName: 'Cabang 1',
        period: period,
        summary: fin,
        valuation: val,
        periodTxs: txs,
        periodExpenses: exps,
        periodShifts: const [],
        periodPurchases: const [],
        stockFlowRows: const [],
        periodWasteLogs: const [],
        periodSupplyUsages: const [],
        products: products,
        members: const [],
        includeCost: false,
      );
      final staffStr = utf8.decode(staffXlsx, allowMalformed: true);
      expect(staffStr.contains('14_Catatan_VOID'), isTrue);
      expect(staffStr.contains('LABA BERSIH USAHA'), isFalse);
      expect(staffStr.contains('Prive Pribadi Owner'), isFalse);
      expect(staffStr.contains('Total Modal Stok Aktif'), isFalse);
    });

    test('supports PO multi-destination delivered toggle & free_product point reward', () {
      const dest = PosParcelDestination(
        recipientName: 'Ibu Sari',
        recipientPhone: '081234567890',
        address: 'Jl. Rinjani 12',
        qty: 2,
      );
      expect(dest.delivered, isFalse);
      final doneDest = dest.copyWith(delivered: true);
      expect(doneDest.delivered, isTrue);
      expect(doneDest.recipientName, 'Ibu Sari');

      final reward = PosPointReward.fromRow(const {
        'id': 'RWD-FREE-1',
        'title': 'Gratis 1 Cup Jus Mangga',
        'description': 'Tukarkan langsung di kasir',
        'reward_type': 'free_product',
        'points_cost': 150,
        'product_id': 'PRD-JUS-MANGGA',
        'product_name': 'Jus Mangga Segar',
        'valid_days': 30,
      });
      expect(reward.rewardType, 'free_product');
      expect(reward.productId, 'PRD-JUS-MANGGA');
      expect(reward.productName, 'Jus Mangga Segar');
      expect(reward.description, 'Tukarkan langsung di kasir');
    });
  });

  group('v2.8.1 — WA Multi-PO Batch Parser & Single-PO Templates', () {
    test('parses multi-PO numbered chat with global date header into separate entries', () {
      final ref = DateTime(2026, 12, 22, 10, 0);
      final list = PosWaPoParser.parseBatch(PosWaPoParser.sampleMultiTemplate, nowRef: ref);

      expect(list.length, 3);
      // Semua mewarisi header tanggal "PO Besok:" -> 23 Des 2026
      for (final e in list) {
        expect(e.deliveryDate, DateTime(2026, 12, 23));
      }

      expect(list[0].customerName, 'Bu Rina');
      expect(list[0].qty, 2);
      expect(list[0].unitPrice, 200000);
      expect(list[0].subtotal, 400000);
      expect(list[0].deliveryTime, '09:00');
      expect(list[0].deliveryMode, 'Diantar');
      expect(list[0].address, 'Jl. Rinjani 12');
      expect(list[0].paymentStatus, 'Lunas');
      expect(list[0].dpAmount, 400000);

      expect(list[1].customerName, 'Pak Budi');
      expect(list[1].institution, 'PT Pertamina');
      expect(list[1].qty, 3);
      expect(list[1].unitPrice, 300000);
      expect(list[1].paymentStatus, 'DP');
      expect(list[1].dpAmount, 300000);
      expect(list[1].deliveryTime, '10:30');
      expect(list[1].address, 'Kantor Pertamina');
      expect(list[1].cardMessage, 'Selamat Sukses');

      expect(list[2].customerName, 'Mba Sari');
      expect(list[2].customerPhone, '081234567890');
      expect(list[2].qty, 1);
      expect(list[2].unitPrice, 150000);
      expect(list[2].deliveryTime, '14:00');
      expect(list[2].deliveryMode, 'Diambil');
      expect(list[2].address, 'DIAMBIL DI TOKO');
    });

    test('parses single labeled PO and jt/juta unit pricing without false split', () {
      final ref = DateTime(2026, 12, 22, 10, 0);
      const singleMsg = '''
Nama: Ibu Dewi
WA: 081338082277
Instansi: RSUD Cilacap
Tanggal: 25 Des
Jam: 15:30
Paket: 2 Hampers Buah VIP 1,5jt + Pita
Alamat: Jl. Gatot Subroto No. 28
Ucapan: Semoga Lekas Sembuh
DP 500rb
''';
      final list = PosWaPoParser.parseBatch(singleMsg, nowRef: ref);
      expect(list.length, 1);
      final e = list.first;
      expect(e.customerName, 'Ibu Dewi');
      expect(e.customerPhone, '081338082277');
      expect(e.institution, 'RSUD Cilacap');
      expect(e.deliveryDate, DateTime(2026, 12, 25));
      expect(e.deliveryTime, '15:30');
      expect(e.qty, 2);
      expect(e.unitPrice, 1500000);
      expect(e.paymentStatus, 'DP');
      expect(e.dpAmount, 500000);
      expect(e.address, 'Jl. Gatot Subroto No. 28');
      expect(e.cardMessage, 'Semoga Lekas Sembuh');
    });

    test('splits blank-line separated multi-PO blocks and preserves single-owner numbered list', () {
      final ref = DateTime(2026, 12, 22, 10, 0);
      const blankSep = '''
Nama: Bu Ani
Paket: 1 parsel keranjang 250rb
Tanggal: 25 Des
Alamat: Jl. S. Parman 5

Nama: Pak Hendra
Paket: 2 parsel box 300rb
Diambil di toko
''';
      final multi = PosWaPoParser.parseBatch(blankSep, nowRef: ref);
      expect(multi.length, 2);
      expect(multi[0].customerName, 'Bu Ani');
      expect(multi[0].deliveryDate, DateTime(2026, 12, 25));
      expect(multi[0].unitPrice, 250000);
      expect(multi[1].customerName, 'Pak Hendra');
      expect(multi[1].deliveryMode, 'Diambil');

      const singleOwner = '''
Nama: Bu Rina
WA: 081234567890
1. Parsel keranjang 200rb
2. Tambahan pita & kartu ucapan
Alamat: Jl. Rinjani 12
''';
      final one = PosWaPoParser.parseBatch(singleOwner, nowRef: ref);
      expect(one.length, 1);
      expect(one.first.customerName, 'Bu Rina');
    });
  });

  group('v2.8.3 — Direct File Download Metadata & Excel Save', () {
    test('formats downloaded file sizes accurately and writes .xlsx bytes safely', () async {
      const fB = NfDownloadedFile(
        fileName: 'a.txt',
        displayPath: 'Download/NutriFresh/a.txt',
        mimeType: 'text/plain',
        sizeBytes: 512,
      );
      const fKb = NfDownloadedFile(
        fileName: 'b.xlsx',
        displayPath: 'Download/NutriFresh/b.xlsx',
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        sizeBytes: 15360,
      );
      const fMb = NfDownloadedFile(
        fileName: 'c.json',
        displayPath: 'Download/NutriFresh/c.json',
        mimeType: 'application/json',
        sizeBytes: 2 * 1024 * 1024,
      );
      expect(fB.formattedSize, '512 B');
      expect(fKb.formattedSize, '15.0 KB');
      expect(fMb.formattedSize, '2.00 MB');

      final sampleBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4]);
      final saved = await PosReportExporter.downloadExcelBytes(
        bytes: sampleBytes,
        fileName: 'Test_Laporan_NutriFresh.xls',
      );
      expect(saved.fileName.endsWith('.xlsx'), isTrue);
      expect(saved.sizeBytes, sampleBytes.length);
    });
  });

  group('PosImageCompressor — Auto-Compress Foto Anti 413', () {
    test('mengecilkan foto resolusi besar menjadi JPEG ringan <= 180 KB & <= 800 px', () async {
      final big = img.Image(width: 1600, height: 1200);
      for (var y = 0; y < big.height; y += 2) {
        for (var x = 0; x < big.width; x += 2) {
          big.setPixelRgb(x, y, (x * 7) % 256, (y * 13) % 256, ((x + y) * 5) % 256);
        }
      }
      final rawPng = Uint8List.fromList(img.encodePng(big));
      final res = await PosImageCompressor.compressForUpload(
        rawPng,
        maxDimension: 800,
        maxBytes: 180 * 1024,
      );
      expect(res.ext, 'jpg');
      expect(res.contentType, 'image/jpeg');
      expect(res.bytes.length, lessThanOrEqualTo(180 * 1024));
      expect(res.bytes[0], 0xFF);
      expect(res.bytes[1], 0xD8);
      final outImg = img.decodeJpg(res.bytes);
      expect(outImg, isNotNull);
      expect(outImg!.width, lessThanOrEqualTo(800));
      expect(outImg.height, lessThanOrEqualTo(800));
    });
  });

  group('Desktop Auto-Update Manifest & Config (POS v2.8.7)', () {
    test('resolves Windows .exe & MacBook .dmg download URLs cleanly', () {
      expect(PosConfig.desktopUpdateManifestUrl, contains('latest-desktop/update-desktop-pos.json'));
      final m = <String, dynamic>{
        'downloadUrl': 'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-desktop/NutriFresh_POS.exe',
      };
      expect(PosUpdateService.resolveDesktopDownloadUrl(m, isMac: false), endsWith('NutriFresh_POS.exe'));
      expect(PosUpdateService.resolveDesktopDownloadUrl(m, isMac: true), endsWith('NutriFresh_POS_MacBook.dmg'));

      final mExplicit = <String, dynamic>{
        ...m,
        'macDownloadUrl': 'https://example.com/custom.dmg',
      };
      expect(PosUpdateService.resolveDesktopDownloadUrl(mExplicit, isMac: true), 'https://example.com/custom.dmg');
    });
  });

  group('v2.8.8 — Parcel Tier Folding on Search & Version', () {
    test('keeps 14 parcel tier SKUs folded on text search ("par") and reveals on price/barcode', () {
      SharedPreferences.setMockInitialValues({});
      final vm = PosViewModel();
      vm.products = [
        PosProduct.fromRow({
          'id': 'NF-PARCEL-PIRINGAN',
          'name': 'Parcel Piringan',
          'category': 'Parsel & Gift',
          'unit': 'Pcs',
          'price': 50000,
          'barcode': '40002',
          'data': {'parcelTierVariant': false, 'parcelParentKey': 'Parcel Piringan'},
        }),
        PosProduct.fromRow({
          'id': 'NF-PARCEL-PIRINGAN-50K',
          'name': 'Parcel Piringan 50rb',
          'category': 'Parsel & Gift',
          'unit': 'Pcs',
          'price': 50000,
          'barcode': '40101',
          'data': {'parcelTierVariant': true, 'parcelParentKey': 'Parcel Piringan'},
        }),
        PosProduct.fromRow({
          'id': 'NF-PARCEL-KERANJANG',
          'name': 'Parcel Keranjang',
          'category': 'Parsel & Gift',
          'unit': 'Pcs',
          'price': 120000,
          'barcode': '40001',
          'data': {'parcelTierVariant': false, 'parcelParentKey': 'Parcel Keranjang'},
        }),
        PosProduct.fromRow({
          'id': 'NF-PARCEL-KERANJANG-200K',
          'name': 'Parcel Keranjang 200rb',
          'category': 'Parsel & Gift',
          'unit': 'Pcs',
          'price': 200000,
          'barcode': '40203',
          'data': {'parcelTierVariant': true, 'parcelParentKey': 'Parcel Keranjang'},
        }),
      ];

      // Empty query -> only 2 parent cards
      vm.searchQuery = '';
      expect(vm.filteredCatalogProducts.map((e) => e.id).toSet(),
          {'NF-PARCEL-PIRINGAN', 'NF-PARCEL-KERANJANG'});

      // Text search "par" -> still only 2 parent cards (no duplicate Piringan 50rb!)
      vm.searchQuery = 'par';
      expect(vm.filteredCatalogProducts.map((e) => e.id).toSet(),
          {'NF-PARCEL-PIRINGAN', 'NF-PARCEL-KERANJANG'});

      // Specific price search "200" -> reveals Parcel Keranjang 200rb
      vm.searchQuery = '200';
      expect(vm.filteredCatalogProducts.map((e) => e.id).toList(),
          ['NF-PARCEL-KERANJANG-200K']);

      // Exact variant barcode "40101" -> reveals Parcel Piringan 50rb
      vm.searchQuery = '40101';
      expect(vm.filteredCatalogProducts.map((e) => e.id).toList(),
          ['NF-PARCEL-PIRINGAN-50K']);

      expect(PosConfig.appVersion, '2.8.14');
      expect(PosConfig.buildNumber, 20000035);
    });
  });

  group('v2.8.9 — Kulakan 1-Form Universal, Tare & Blind Receiving', () {
    test('PosPurchaseItem & PosPurchase serialize Tare, Crate & Pending Owner cleanly', () {
      const it = PosPurchaseItem(
        productId: 'NF-ANGGUR-LONG-CRIMSON',
        productName: 'Anggur Long Crimson',
        unit: 'Gram',
        mode: 'universal',
        baseQty: 5255,
        unitCost: 0,
        subtotal: 0,
        grossBaseQty: 5255,
        tareBaseQty: 0,
        includesCrate: true,
      );
      final roundTrip = PosPurchaseItem.fromJson(it.toJson());
      expect(roundTrip.effectiveGrossBaseQty, 5255);
      expect(roundTrip.includesCrate, isTrue);

      final pur = PosPurchase.fromRow({
        'id': 'PUR-TEST-1',
        'supplier_name': 'ABC Cilacap',
        'payment_status': 'Menunggu Harga',
        'data': {
          'pricingStatus': 'pending_owner',
          'cashFromDrawer': 50000,
          'items': [it.toJson()],
        },
      });
      expect(pur.isPendingOwner, isTrue);
      expect(pur.hasUnweighedCrate, isTrue);
      expect(pur.cashFromDrawer, 50000);
    });
  });

  group('v2.8.10 — Granular POS Role Permissions & Mobile Kasir Guard', () {
    test('Kasir defaults to Mode HP without Kasir tab, and can be granted Edit Harga independently', () {
      SharedPreferences.setMockInitialValues({});
      final vm = PosViewModel();
      vm.profile = const PosUserProfile(
        email: 'kasir@nutrifresh.id',
        name: 'Kasir A',
        role: 'Kasir & Operasional',
        employeeId: 'EMP-KASIR-1',
        isOwner: false,
        loginContext: 'personal_phone',
        branchId: 'cabang-1',
      );
      expect(vm.canUseKasirOnPhone, isFalse);

      vm.customRoles = [
        PosCustomRole.fromMap({
          'name': 'Kasir & Operasional',
          'tabs': ['absensi', 'kasir', 'pesanan', 'stok'],
          'permissions': ['edit_price', 'stock_opname_waste'],
        }),
      ];

      expect(vm.canAccessTab('kasir'), isTrue);
      expect(vm.canAccessTab('stok'), isTrue);
      expect(vm.canAccessTab('laporan'), isFalse);
      expect(vm.canUseKasirOnPhone, isFalse);
      expect(vm.canEditPrice, isTrue);
      expect(vm.canStockOpnameWaste, isTrue);
      expect(vm.canVoidReturn, isFalse);
      expect(vm.canManageProducts, isFalse);
      expect(vm.canSeeHpp, isFalse);
      expect(() => vm.setOverallDiscount(type: 'nominal', value: 5000), throwsException);
    });
  });

  group('v2.8.12 — Wadah Olahan, 14 Resep Jus, Buah Potong 2-Tap & Pengingat Parsel', () {
    test('PosProduct parses olahanStock, isCutFruit, defaultThinwallFee & PosPendingParcelTask', () async {
      final p = PosProduct.fromRow({
        'id': 'PRD-ALPUKAT',
        'name': 'Alpukat',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 35000,
        'cost': 26000,
        'stock': 8500,
        'olahan_stock': 1300,
        'active': true,
      });
      expect(p.olahanStock, 1300);
      expect(p.isCutFruit, isFalse);

      final cut15 = PosProduct.fromRow({
        'id': 'NF-BUAH-POTONG-15K',
        'name': 'Paket Buah Potong',
        'category': 'Buah Potong / Pack',
        'unit': 'Pcs',
        'price': 15000,
        'stock': 0,
        'active': true,
        'data': {'cutFruitThinwallFee': 2000, 'cutFruitThinwallId': 'BHN-THINWALL-3K'},
      });
      expect(cut15.isCutFruit, isTrue);
      expect(cut15.defaultThinwallFee, 2000);
      expect(cut15.defaultThinwallId, 'BHN-THINWALL-3K');

      const ing = PosRecipeIngredient(id: 'NF-NANAS-KELUD', qty: 0.25, name: 'Nanas Kelud', unit: 'Pcs');
      final ingRt = PosRecipeIngredient.fromJson(ing.toJson());
      expect(ingRt.qty, 0.25);
      expect(ingRt.unit, 'Pcs');

      const taskRt = PosPendingParcelTask(
        id: 'PPR-1',
        txId: 'TX-1',
        productId: 'NF-PARCEL-KERANJANG-200K',
        productName: 'Parcel Keranjang 200rb',
        qty: 1,
        createdAtIso: '2026-12-27T03:00:00Z',
      );
      final parsedTask = PosPendingParcelTask.fromJson(taskRt.toJson());
      expect(parsedTask.productName, 'Parcel Keranjang 200rb');
      expect(parsedTask.qty, 1);

      // v2.8.13: Wadah Habis (0) preserves display stock and guards empty olahan
      final cleared = p.copyWith(olahanStock: 0);
      expect(cleared.olahanStock, 0);
      expect(cleared.stock, 8500);
      final vmGuard = PosViewModel();
      await expectLater(vmGuard.clearOlahanStock(product: cleared), throwsException);

      // v2.8.14: Smart Pre-Permission 3-day cooldown
      const dayMs = 24 * 60 * 60 * 1000;
      const now = 1700000000000;
      expect(
        PosPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: now - dayMs,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        PosPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: now - dayMs * 3,
          nowMs: now,
        ),
        isTrue,
      );
    });
  });
}
