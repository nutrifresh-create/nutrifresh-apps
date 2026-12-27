import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nutrifresh_staff/core/config/staff_config.dart';
import 'package:nutrifresh_staff/core/services/staff_permission_helper.dart';
import 'package:nutrifresh_staff/core/utils/staff_image_compressor.dart';

import 'package:nutrifresh_staff/core/utils/qris_engine.dart';
import 'package:nutrifresh_staff/core/utils/terbilang.dart';
import 'package:nutrifresh_staff/domain/models/staff_models.dart';
import 'package:nutrifresh_staff/ui/features/antaran/views/staff_osrm_router.dart';

void main() {
  group('Terbilang & Rupiah Formatter', () {
    test('formatStaffRupiah memformat ribuan & angka negatif', () {
      expect(formatStaffRupiah(0), 'Rp 0');
      expect(formatStaffRupiah(2500000), 'Rp 2.500.000');
      expect(formatStaffRupiah(-150000), '-Rp 150.000');
    });

    test('terbilangRupiah menghasilkan kalimat resmi Bahasa Indonesia', () {
      expect(terbilangRupiah(0), 'Nol Rupiah');
      expect(terbilangRupiah(150000), 'Seratus lima puluh ribu Rupiah');
      expect(
        terbilangRupiah(2750000),
        'Dua juta tujuh ratus lima puluh ribu Rupiah',
      );
      expect(terbilangRupiah(11000), 'Sebelas ribu Rupiah');
    });

    test('formatOrderItemQty memformat gram & kg dengan benar', () {
      expect(formatOrderItemQty(500, 'Gram'), '500 gr');
      expect(formatOrderItemQty(1500, 'gram'), '1.5 Kg');
      expect(formatOrderItemQty(2.0, 'Kg'), '2 Kg');
      expect(formatOrderItemQty(1.25, 'Kg'), '1.3 Kg');
    });

    test('haversineMeters akurat untuk jarak pendek', () {
      final zero = haversineMeters(-7.7219, 109.0154, -7.7219, 109.0154);
      expect(zero, lessThan(0.1));
      final dist = haversineMeters(-7.7219, 109.0154, -7.7210, 109.0154);
      expect(dist, inInclusiveRange(95, 105));
    });
  });

  group('OSRM Indonesian Turn-by-Turn Formatter', () {
    test('menerjemahkan manuver belok, bundaran, & sampai', () {
      expect(
        StaffOsrmRouter.formatIndonesianManeuver(
          type: 'depart',
          modifier: '',
          streetName: 'Jl. Rinjani',
        ),
        'Mulai lewat Jl. Rinjani',
      );
      expect(
        StaffOsrmRouter.formatIndonesianManeuver(
          type: 'turn',
          modifier: 'left',
          streetName: 'Jl. Gatot Subroto',
        ),
        'Belok kiri ke Jl. Gatot Subroto',
      );
      expect(
        StaffOsrmRouter.formatIndonesianManeuver(
          type: 'turn',
          modifier: 'slight right',
          streetName: '',
        ),
        'Serong kanan',
      );
      expect(
        StaffOsrmRouter.formatIndonesianManeuver(
          type: 'roundabout',
          modifier: '',
          streetName: 'Jl. Sudirman',
        ),
        'Masuk bundaran ke Jl. Sudirman',
      );
      expect(
        StaffOsrmRouter.formatIndonesianManeuver(
          type: 'arrive',
          modifier: '',
          streetName: '',
        ),
        'Anda telah sampai di alamat tujuan',
      );
    });
  });

  group('StaffStoreSettings & StaffEmployee Models', () {
    test('resolveGeoForBranch mendukung format branches List dan Map', () {
      final listSettings = StaffStoreSettings.fromMap({
        'branches': [
          {
            'id': 'branch_cilacap',
            'name': 'Cabang 1 - Cilacap Tengah',
            'lat': -7.7219,
            'lng': 109.0154,
            'radius': 120,
          },
        ],
      });
      final geo1 = listSettings.resolveGeoForBranch(
        'branch_cilacap',
        'Cabang 1 - Cilacap Tengah',
      );
      expect(geo1.lat, closeTo(-7.7219, 0.0001));
      expect(geo1.radiusMeters, 120);

      final mapSettings = StaffStoreSettings.fromMap({
        'branches': {
          'branch_2': {
            'name': 'Cabang 2',
            'lat': -7.6901,
            'lng': 109.0302,
            'radius': 80,
          },
        },
      });
      final geo2 = mapSettings.resolveGeoForBranch('branch_2', 'Cabang 2');
      expect(geo2.lat, closeTo(-7.6901, 0.0001));
      expect(geo2.radiusMeters, 80);
    });

    test('StaffEmployee.isIntern mendeteksi PKL / Magang dengan akurat', () {
      final intern1 = StaffEmployee.fromRow({
        'id': 'e1',
        'name': 'Budi',
        'role': 'Magang',
        'employment_type': 'Magang',
      });
      final regular = StaffEmployee.fromRow({
        'id': 'e2',
        'name': 'Ani',
        'role': 'Kasir',
        'employment_type': 'Tetap',
      });
      expect(intern1.isIntern, isTrue);
      expect(regular.isIntern, isFalse);
    });
  });

  group('CourierOrder & QRIS Engine', () {
    test('grandTotal, COD, & cross-check VOID terhitung akurat', () {
      final rawRow = <String, dynamic>{
        'id': 'ORD-TEST-001',
        'customer_name': 'Sandi Rio',
        'order_status': 'Diantar Kurir',
        'final_total': 85000,
        'shipping_fee': 10000,
        'payment_method': 'COD (Bayar di Tempat)',
        'paymentStatus': 'Belum Bayar',
        'items': [
          {'name': 'Alpukat', 'qty': 1, 'unit': 'Kg', 'subtotal': 35000},
        ],
      };
      final ord = CourierOrder.fromRow(rawRow);
      expect(ord.grandTotal, 95000);
      expect(ord.codDueAmount, 95000);
      expect(ord.isUnpaidCod, isTrue);
      expect(ord.isActiveTab, isTrue);
      expect(ord.isCancelledOrVoid, isFalse);

      final voided = CourierOrder.fromRow(
        rawRow,
        voidTxById: const {
          'ORD::ORD-TEST-001': {'id': 'TX-VOID-1'},
        },
      );
      expect(voided.isCancelledOrVoid, isTrue);
      expect(voided.isActiveTab, isFalse);
      expect(voided.orderStatus, 'Dibatalkan (VOID)');
    });

    test('QrisEngine menghasilkan payload dinamis CRC16 valid untuk Mandiri & BRI', () {
      final mandiriDyn = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultMandiriPayload,
        95000,
      );
      final briDyn = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultBriPayload,
        95000,
      );
      expect(QrisEngine.isValidTlv(mandiriDyn), isTrue);
      expect(QrisEngine.isValidTlv(briDyn), isTrue);
      expect(mandiriDyn.contains('540595000'), isTrue);
      expect(briDyn.contains('540595000'), isTrue);
    });
  });

  group('Dzikir Catalog Asset Integrity', () {
    test('assets/data/dzikir_catalog.json memuat 20 Pagi & 18 Petang valid', () {
      final file = File('assets/data/dzikir_catalog.json');
      expect(file.existsSync(), isTrue);
      final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pagi = decoded['pagi'] as List<dynamic>;
      final petang = decoded['petang'] as List<dynamic>;
      expect(pagi.length, 20);
      expect(petang.length, 18);
      final firstPagi = DzikirItem.fromJson(
        Map<String, dynamic>.from(pagi.first as Map),
      );
      expect(firstPagi.arabic.isNotEmpty, isTrue);
      expect(firstPagi.count, greaterThanOrEqualTo(1));
    });
  });

  group('StaffImageCompressor — Auto-Compress Selfie & Bukti Antar', () {
    test('kompresi foto besar ke JPEG <= 150 KB & <= 640 px', () async {
      final big = img.Image(width: 1400, height: 1050);
      for (var y = 0; y < big.height; y += 3) {
        for (var x = 0; x < big.width; x += 3) {
          big.setPixelRgb(x, y, (x * 9) % 256, 100, (y * 7) % 256);
        }
      }
      final rawPng = Uint8List.fromList(img.encodePng(big));
      final jpg = await StaffImageCompressor.compressToJpeg(
        rawPng,
        maxDimension: 640,
        maxBytes: 150 * 1024,
      );
      expect(jpg.length, lessThanOrEqualTo(150 * 1024));
      expect(jpg[0], 0xFF);
      expect(jpg[1], 0xD8);
      final outImg = img.decodeJpg(jpg);
      expect(outImg, isNotNull);
      expect(outImg!.width, lessThanOrEqualTo(640));
    });
  });

  group('v2.1.8 — Smart Pre-Permission & Direct Settings', () {
    test('StaffPermissionHelper enforces 3-day cooldown & max 3 auto prompts', () {
      const dayMs = 24 * 60 * 60 * 1000;
      const now = 1700000000000;
      expect(
        StaffPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: true,
          dismissCount: 0,
          lastDismissMs: 0,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        StaffPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: now - dayMs,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        StaffPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: now - dayMs * 3,
          nowMs: now,
        ),
        isTrue,
      );
      expect(StaffConfig.appVersion, '2.1.8');
      expect(StaffConfig.buildNumber, 20000010);
    });
  });
}
