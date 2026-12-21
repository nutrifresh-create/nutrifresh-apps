import 'package:flutter_test/flutter_test.dart';
import 'package:nutrifresh_pos/core/utils/escpos_builder.dart';
import 'package:nutrifresh_pos/core/utils/qris_engine.dart';
import 'package:nutrifresh_pos/core/utils/terbilang.dart';
import 'package:nutrifresh_pos/data/services/pos_storage_service.dart';
import 'package:nutrifresh_pos/domain/models/pos_models.dart';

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
}
