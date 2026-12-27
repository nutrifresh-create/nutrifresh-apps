import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrifresh_office/core/config/office_config.dart';
import 'package:nutrifresh_office/core/services/office_permission_helper.dart';
import 'package:nutrifresh_office/core/services/office_update_service.dart';
import 'package:nutrifresh_office/core/utils/terbilang.dart';
import 'package:nutrifresh_office/domain/models/office_models.dart';
import 'package:nutrifresh_office/ui/features/beranda/views/office_report_exporter.dart';
import 'package:nutrifresh_office/ui/features/payroll/views/office_payslip_pdf.dart';

void main() {
  group('NutriFresh Office Config & RBAC Role Resolution', () {
    test('uses permanent packageId & OTA manifest matching legacy Android upgrade path', () {
      expect(OfficeConfig.packageId, 'id.my.nutrifresh.office');
      expect(OfficeConfig.oauthRedirectUrl, 'id.my.nutrifresh.office://login-callback');
      expect(OfficeConfig.buildNumber, greaterThan(16600116));
      expect(OfficeConfig.updateManifestUrl.endsWith('/update-office.json'), isTrue);
    });

    test('resolves multi-role Tim Inti Office and rejects regular store staff', () {
      expect(resolveOfficeRolesFromText('Owner'), contains('owner'));
      expect(resolveOfficeRolesFromText('Bendahara, HR / Admin SDM'), containsAll(['bendahara', 'hr']));
      expect(resolveOfficeRolesFromText('Kasir & Operasional'), isEmpty);
      expect(resolveOfficeRolesFromText('Kurir Pengantaran'), isEmpty);
      expect(resolveOfficeRolesFromText('Kepala Toko'), isEmpty);
    });
  });

  group('Gelombang 1 & 2 — Accounting, Straight-Line Depreciation & Durian Isolation', () {
    test('computes straight-line asset depreciation accurately across months', () {
      const chiller = OfficeAsset(
        id: 'AST-1',
        branchId: 'cabang-1',
        name: 'Showcase Chiller',
        purchaseDate: '2026-01-10',
        lifeMonths: 36,
        cost: 3600000,
        salvage: 0,
      );
      // Before purchase month
      final before = chiller.calcDepreciationForMonth('2025-12');
      expect(before.monthly, 0);
      expect(before.accumulated, 0);
      expect(before.bookValue, 3600000);

      // Month 1 (Jan 2026) -> 100k/mo
      final m1 = chiller.calcDepreciationForMonth('2026-01');
      expect(m1.monthly, 100000);
      expect(m1.accumulated, 100000);
      expect(m1.bookValue, 3500000);

      // Month 12 (Des 2026) -> 1.2jt accum, 2.4jt book value
      final m12 = chiller.calcDepreciationForMonth('2026-12');
      expect(m12.monthly, 100000);
      expect(m12.accumulated, 1200000);
      expect(m12.bookValue, 2400000);
    });

    test('computes monthly P&L, Balance Sheet & excludes Prive/CAPEX/Kitchen Production from Net Profit', () {
      final txs = [
        const OfficePosTx(
          id: 'TRX-1',
          branchId: 'cabang-1',
          dateStr: '2026-12-10T05:00:00Z',
          cashier: 'Kasir A',
          paymentMethod: 'Split',
          customerName: 'Budi',
          total: 300000,
          totalCost: 180000,
          platformFee: 0,
          status: 'success',
          splitCash: 100000,
          splitQris: 200000,
          items: [
            OfficePosTxItem(
              id: 'dur-1',
              name: 'Durian Bawor',
              category: 'Durian',
              unit: 'Gram',
              qty: 1000,
              price: 200000,
              subtotal: 200000,
              totalLineCost: 120000,
            ),
            OfficePosTxItem(
              id: 'apl-1',
              name: 'Apel Fuji',
              category: 'Buah Impor',
              unit: 'Gram',
              qty: 2000,
              price: 50000,
              subtotal: 100000,
              totalLineCost: 60000,
            ),
          ],
        ),
      ];

      final waste = [
        const OfficePosWaste(
          id: 'W1',
          branchId: 'cabang-1',
          dateStr: '2026-12-11T05:00:00Z',
          productName: 'Semangka',
          totalLoss: 10000,
          status: 'active',
          actionType: 'Buah Rusak',
          logCategory: 'waste',
        ),
        const OfficePosWaste(
          id: 'W2',
          branchId: 'cabang-1',
          dateStr: '2026-12-11T05:00:00Z',
          productName: 'Jus Mangga',
          totalLoss: 50000,
          status: 'active',
          actionType: 'Produksi Jus',
          logCategory: 'kitchen_production',
        ),
      ];

      final posExp = [
        const OfficePosExpense(
          id: 'E1',
          branchId: 'cabang-1',
          dateStr: '2026-12-12T05:00:00Z',
          description: 'Beli Plastik',
          amount: 5000,
          category: 'operasional',
          status: 'active',
        ),
        const OfficePosExpense(
          id: 'E2',
          branchId: 'cabang-1',
          dateStr: '2026-12-12T05:00:00Z',
          description: 'Prive Owner',
          amount: 50000,
          category: 'prive',
          status: 'active',
        ),
      ];

      final cashbook = [
        const OfficeCashbookEntry(
          id: 'CB-1',
          branchId: 'cabang-1',
          date: '2026-12-01',
          kind: 'SETORAN_TOKO',
          category: 'Setoran Kas Toko',
          note: 'Setoran',
          amount: 1000000,
        ),
        const OfficeCashbookEntry(
          id: 'CB-2',
          branchId: 'cabang-1',
          date: '2026-12-05',
          kind: 'BEBAN_PERUSAHAAN',
          category: 'Listrik & Air',
          note: 'PLN',
          amount: 25000,
        ),
        const OfficeCashbookEntry(
          id: 'CB-3',
          branchId: 'cabang-1',
          date: '2026-12-06',
          kind: 'BEBAN_PERUSAHAAN',
          category: 'Prive / Tarik Untung Owner',
          note: 'Tarik untung',
          amount: 100000,
          entryGroup: 'PRIVE_OWNER',
        ),
        const OfficeCashbookEntry(
          id: 'CB-4',
          branchId: 'cabang-1',
          date: '2026-12-07',
          kind: 'BEBAN_PERUSAHAAN',
          category: 'Pembelian Aset',
          note: 'Chiller',
          amount: 360000,
          entryGroup: 'CAPEX_ASET',
        ),
      ];

      final assets = [
        const OfficeAsset(
          id: 'AST-1',
          branchId: 'cabang-1',
          name: 'Timbangan',
          purchaseDate: '2026-12-01',
          lifeMonths: 12,
          cost: 120000,
        ),
      ];

      final fin = OfficeMonthlyFinancials.compute(
        ym: '2026-12',
        branchFilter: 'cabang-1',
        transactions: txs,
        wasteLogs: waste,
        posExpenses: posExp,
        cashbook: cashbook,
        debts: const [],
        assets: assets,
        inventory: const [],
        branchInventory: const [],
      );

      // Omset 300k - HPP 180k - TrueWaste 10k = Gross 110k
      // Ops: POS 5k + Office 25k + Dep 10k = 40k (Prive 100k & Capex 360k & Kitchen 50k TIDAK potong laba!)
      // Net Profit = 110k - 40k = 70k
      expect(fin.posOmset, 300000);
      expect(fin.posOmsetTunai, 100000);
      expect(fin.posOmsetQris, 200000);
      expect(fin.posWasteLoss, 10000);
      expect(fin.grossProfitAfterWaste, 110000);
      expect(fin.monthOfficeOpExp, 25000);
      expect(fin.monthDepTotal, 10000);
      expect(fin.monthPrive, 100000);
      expect(fin.monthCapex, 360000);
      expect(fin.netProfit, 70000);

      // Isolasi Durian dari nota campur (200k / 300k = 2/3)
      expect(fin.durianRecap.txCount, 1);
      expect(fin.durianRecap.mixedTxCount, 1);
      expect(fin.durianRecap.totalOmset, 200000);
      expect(fin.durianRecap.totalCost, 120000);
      expect(fin.durianRecap.totalProfit, 80000);

      // Ekspor OOXML .xlsx valid ZIP header (PK\x03\x04) & RBAC filtering
      final ownerXlsx = OfficeReportExporter.buildOfficeCompleteWorkbookBytes(
        ym: '2026-12',
        branchLabel: 'Cabang 1',
        fin: fin,
        cashbook: cashbook,
        debts: const [],
        assets: assets,
        hrRequests: const [],
        payroll: const [],
        employees: const [],
        includeFinance: true,
        includeHr: true,
      );
      expect(ownerXlsx.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final ownerXml = utf8.decode(ownerXlsx, allowMalformed: true);
      expect(ownerXml.contains('1_Laba_Rugi_Gabungan'), isTrue);
      expect(ownerXml.contains('2_Nutri_Durian_Khusus'), isTrue);
      expect(ownerXml.contains('8_Master_Karyawan'), isTrue);

      final hrOnlyXlsx = OfficeReportExporter.buildOfficeCompleteWorkbookBytes(
        ym: '2026-12',
        branchLabel: 'Cabang 1',
        fin: fin,
        cashbook: cashbook,
        debts: const [],
        assets: assets,
        hrRequests: const [],
        payroll: const [],
        employees: const [],
        includeFinance: false,
        includeHr: true,
      );
      final hrXml = utf8.decode(hrOnlyXlsx, allowMalformed: true);
      expect(hrXml.contains('1_Laba_Rugi_Gabungan'), isFalse);
      expect(hrXml.contains('7_Payroll_Bulanan'), isTrue);
    });

    test('converts Rupiah to Terbilang & WIB YearMonth cleanly', () {
      expect(numberToTerbilang(1500000), 'Satu juta lima ratus ribu Rupiah');
      expect(formatYearMonthId('2026-12'), 'Desember 2026');
      expect(shiftYm('2026-12', 1), '2027-01');
      expect(shiftYm('2026-01', -1), '2025-12');
    });
  });

  group('Gelombang 3 & 4 — HR Schedule, Payroll Exclusions, Slip Gaji PDF A4 & Central Settings', () {
    test('computes weekly schedule ISO dates and Monday boundaries accurately', () {
      expect(mondayOfIso('2026-12-23'), '2026-12-21'); // Wed -> Mon
      expect(addDaysIso('2026-12-21', 6), '2026-12-27');
      expect(addDaysIso('2026-12-30', 3), '2027-01-02');
      final lbl = shortDayMonthId('2026-12-23');
      expect(lbl.day, 'Rab');
      expect(lbl.dm, '23 Des');
    });

    test('identifies device accounts and interns accurately for payroll exclusion', () {
      const kasirDevice = OfficeEmployee(
        id: 'EMP-DEV',
        branchId: 'cabang-1',
        name: 'Perangkat Kasir 1',
        email: 'kasir.cabang1@nutrifresh.id',
        phone: '-',
        role: 'Kasir & Operasional',
        branch: 'Cabang 1',
        status: 'Aktif',
      );
      const intern = OfficeEmployee(
        id: 'EMP-PKL',
        branchId: 'cabang-1',
        name: 'Rani PKL',
        email: 'rani@gmail.com',
        phone: '08123',
        role: 'Magang / PKL',
        branch: 'Cabang 1',
        status: 'Aktif',
        employmentType: 'magang',
      );
      const regular = OfficeEmployee(
        id: 'EMP-1',
        branchId: 'cabang-1',
        name: 'Juliyanti Sonjaya',
        email: 'juli@gmail.com',
        phone: '08123',
        role: 'Kasir & Operasional',
        branch: 'Cabang 1',
        status: 'Aktif',
      );
      expect(kasirDevice.isDeviceAccount, isTrue);
      expect(intern.isIntern, isTrue);
      expect(regular.isDeviceAccount, isFalse);
      expect(regular.isIntern, isFalse);
    });

    test('generates valid official A4 PDF bytes for Slip Gaji with Terbilang', () async {
      const emp = OfficeEmployee(
        id: 'EMP-1',
        branchId: 'cabang-1',
        name: 'Juliyanti Sonjaya',
        email: 'juli@gmail.com',
        phone: '08123456',
        role: 'Kasir & Operasional',
        branch: 'Cabang 1 - Cilacap Tengah',
        status: 'Aktif',
      );
      const calc = OfficePayrollCalc(
        employee: emp,
        ym: '2026-12',
        hadir: 24,
        telat: 1,
        mangkir: 0,
        scheduledWork: 24,
        scheduledOff: 4,
        lemburJam: 3.5,
        kasbonRp: 100000,
        baseSalary: 1800000,
        allowance: 200000,
        overtimeRate: 15000,
        lateDeductionRate: 10000,
        overtimeBonus: 52500,
        lateCut: 10000,
        netPay: 1942500,
        isPaid: true,
        paymentStatus: 'Dibayar',
      );
      final pdfBytes = await OfficePayslipPdfGenerator.buildPdfBytes(
        calc: calc,
        settings: const OfficeStoreSettings(),
        logoBytesOverride: null,
      );
      expect(pdfBytes.length, greaterThan(1000));
      expect(utf8.decode(pdfBytes.sublist(0, 5), allowMalformed: true), '%PDF-');
    });

    test('parses HR request durationLabel & storage maintenance stats safely', () {
      const reqOt = OfficeHrRequest(
        id: 'HR-1',
        branchId: 'cabang-1',
        empName: 'Budi',
        reqType: 'Lembur',
        reqDate: '2026-12-20',
        status: 'Menunggu',
        hours: 2.5,
      );
      expect(reqOt.durationLabel, '2.5 Jam');

      final stats = OfficeStorageStats.fromMap({
        'transactions_total': 1250,
        'inventory_total': 221,
        'proofs_total': 84,
        'proofs_older_6m': 12,
        'proofs_older_12m': 3,
        'error_logs_total': 0,
      });
      expect(stats.transactionsTotal, 1250);
      expect(stats.proofsOlder6m, 12);
    });
  });

  group('Deep Audit Waves 1 & 2 — Parity Regression Suite', () {
    test('normalizes delivery channel, legacy hrd menu migration, & month end dates', () {
      expect(OfficeStoreSettings.normalizeDeliveryChannel('maxim'), 'ojol');
      expect(OfficeStoreSettings.normalizeDeliveryChannel('kurir_toko'), 'staff');
      expect(OfficeStoreSettings.normalizeDeliveryChannel('staff'), 'staff');
      expect(OfficeStoreSettings.normalizeDeliveryChannel(''), 'ojol');

      expect(monthEndDateStr('2026-02'), '2026-02-28');
      expect(monthEndDateStr('2024-02'), '2024-02-29');
      expect(monthEndDateStr('2026-04'), '2026-04-30');
      expect(monthEndDateStr('2026-12'), '2026-12-31');

      final cfg = OfficeConfigModel.fromRow({
        'officeMenuAccess': {
          'hr': ['hrd', 'karyawan'],
          'bendahara': ['ringkasan'],
        },
      });
      expect(
        cfg.menuAccess['hr'],
        containsAll(['hrd', 'absensi_foto', 'jadwal_shift', 'cuti_pinjaman', 'pengumuman', 'karyawan']),
      );
      expect(cfg.menuAccess['bendahara'], ['ringkasan']);

      final attNull = OfficeAttendance.fromRow({
        'id': 'ATT-1',
        'data': {'employeeName': 'Siti', 'dateStr': '2026-12-23'},
      });
      expect(attNull.distanceMeters, isNull);
      expect(attNull.distanceLabel, '- m');
    });

    test('infers legacy cashbook entryGroup and recognizes Debit, Piutang Lunas, & Durian Waste', () {
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-10', kind: 'BEBAN_PERUSAHAAN', category: 'Tarik Untung Owner'),
        'PRIVE_OWNER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-11', kind: 'BEBAN_PERUSAHAAN', category: 'Pelunasan Tempo Supplier'),
        'PELUNASAN_HUTANG_SUPPLIER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-12', kind: 'BEBAN_PERUSAHAAN', category: 'Pelunasan Hutang Supplier'),
        'PELUNASAN_HUTANG_SUPPLIER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-13', kind: 'SETORAN_TOKO', category: 'Pelunasan Piutang Mitra'),
        'PELUNASAN_PIUTANG',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'ASTCB-14', kind: 'BEBAN_PERUSAHAAN', category: 'Pembelian Aset Chiller'),
        'CAPEX_ASET',
      );

      final txs = [
        const OfficePosTx(
          id: 'TRX-DEBIT',
          branchId: 'cabang-1',
          dateStr: '2026-12-15T06:00:00Z',
          cashier: 'Kasir A',
          paymentMethod: 'Debit',
          customerName: 'Andi',
          total: 100000,
          totalCost: 60000,
          platformFee: 0,
          status: 'success',
          items: [
            OfficePosTxItem(
              id: 'dur-2',
              name: 'Durian Musang King',
              category: 'Durian',
              unit: 'Gram',
              qty: 500,
              price: 200000,
              subtotal: 100000,
              totalLineCost: 60000,
            ),
          ],
        ),
        const OfficePosTx(
          id: 'TRX-PIUTANG',
          branchId: 'cabang-1',
          dateStr: '2026-12-16T06:00:00Z',
          cashier: 'Kasir A',
          paymentMethod: 'Piutang',
          customerName: 'Resto B',
          total: 200000,
          totalCost: 120000,
          platformFee: 0,
          status: 'success',
          items: [],
          piutangStatus: 'Lunas',
          piutangPaidMethod: '',
        ),
      ];

      final waste = [
        const OfficePosWaste(
          id: 'W-DUR',
          branchId: 'cabang-1',
          dateStr: '2026-12-16T07:00:00Z',
          productName: 'Durian Bawor Retak',
          totalLoss: 15000,
          status: 'active',
          actionType: 'Buah Rusak',
          logCategory: 'waste',
        ),
      ];

      final fin = OfficeMonthlyFinancials.compute(
        ym: '2026-12',
        branchFilter: 'cabang-1',
        transactions: txs,
        wasteLogs: waste,
        posExpenses: const [],
        cashbook: const [],
        debts: const [],
        assets: const [],
        inventory: const [],
        branchInventory: const [],
      );

      expect(fin.posOmsetTransfer, 300000); // Debit 100k + Piutang Lunas default Transfer 200k
      expect(fin.durianRecap.totalOmset, 100000);
      expect(fin.durianRecap.wasteLoss, 15000);
      expect(fin.durianRecap.profitAfterWaste, 25000);
      expect(fin.durianRecap.itemRows.length, 1);

      final durXlsx = OfficeReportExporter.buildDurianWorkbookBytes(
        ym: '2026-12',
        branchLabel: 'Cabang 1',
        recap: fin.durianRecap,
      );
      expect(durXlsx.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final durXml = utf8.decode(durXlsx, allowMalformed: true);
      expect(durXml.contains('1_Ringkasan_Durian'), isTrue);
      expect(durXml.contains('2_Penjualan_Durian_Murni'), isTrue);
      expect(durXml.contains('xl/styles.xml'), isTrue);
    });

    test('Gelombang 3 & 4 — Paritas Default GPS/Shift, RBAC Legacy, Cashbook Legacy & Parser HR/Payroll', () {
      const defSet = OfficeStoreSettings();
      expect(defSet.storeRadiusMeters, 50);
      expect(defSet.shift1Start, '07:00');
      expect(defSet.shift1End, '14:30');
      expect(defSet.shift2Start, '14:00');
      expect(defSet.shift2End, '21:30');
      expect(OfficeStoreSettings.normalizeDeliveryChannel('kurir_toko'), 'staff');
      expect(OfficeStoreSettings.normalizeDeliveryChannel('staff'), 'staff');
      expect(OfficeStoreSettings.normalizeDeliveryChannel('ojol'), 'ojol');

      // Migrasi legacy key `hrd` -> 4 sub-tab baru HR
      final cfg = OfficeConfigModel.fromRow({
        'data': {
          'officeMenuAccess': {
            'hr': ['hrd', 'payroll'],
            'bendahara': ['ringkasan', 'kewajiban'],
          },
        },
      });
      expect(cfg.menuAccess['hr']!.contains('absensi_foto'), isTrue);
      expect(cfg.menuAccess['hr']!.contains('jadwal_shift'), isTrue);
      expect(cfg.menuAccess['hr']!.contains('cuti_pinjaman'), isTrue);
      expect(cfg.menuAccess['hr']!.contains('pengumuman'), isTrue);
      expect(cfg.menuAccess['bendahara']!.contains('hrd'), isFalse);

      // Klasifikasi Buku Kas Legacy (Anti Dobel Hitung Laba Rugi)
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'ASTCB-001', kind: 'BEBAN_PERUSAHAAN', category: 'Kulkas'),
        'CAPEX_ASET',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-1', kind: 'SETORAN_TOKO', category: 'Modal Awal Owner'),
        'MODAL_OWNER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-2', kind: 'BEBAN_PERUSAHAAN', category: 'Tarik Untung Owner'),
        'PRIVE_OWNER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-3', kind: 'BEBAN_PERUSAHAAN', category: 'Pelunasan Tempo Supplier'),
        'PELUNASAN_HUTANG_SUPPLIER',
      );
      expect(
        OfficeCashbookEntry.inferEntryGroup(id: 'CB-4', kind: 'SETORAN_TOKO', category: 'Cicilan Pinjaman Karyawan'),
        'PELUNASAN_PIUTANG',
      );

      // Parser HR days dari durationLabel, Payroll base fallback, Attendance distanceLabel null
      final hrReq = OfficeHrRequest.fromRow({
        'id': 'HR-1',
        'emp_name': 'Budi',
        'req_type': 'Cuti',
        'req_date': '2026-12-20',
        'status': 'Disetujui',
        'data': {'durationLabel': '3 Hari'},
      });
      expect(hrReq.days, 3);

      final payEntry = OfficePayrollEntry.fromRow({
        'id': '2026-12::Budi',
        'ym': '2026-12',
        'emp_name': 'Budi',
        'data': {'base': 2200000, 'allowance': 250000},
      });
      expect(payEntry.baseSalary, 2200000);
      expect(payEntry.allowance, 250000);

      final attNoDist = OfficeAttendance.fromRow({
        'id': 'ATT-1',
        'employee_name': 'Budi',
        'date_str': '2026-12-20',
        'data': <String, dynamic>{},
      });
      expect(attNoDist.distanceMeters, isNull);
      expect(attNoDist.distanceLabel, '- m');
      expect(formatDateTimeStrId('2026-12-23T07:35:00Z'), contains('14:35 WIB'));
    });
  });

  group('Desktop Auto-Update Manifest & Config (Office v2.3.1)', () {
    test('resolves Windows .exe & MacBook .dmg download URLs cleanly', () {
      expect(OfficeConfig.desktopUpdateManifestUrl, contains('latest-desktop/update-desktop-office.json'));
      final m = <String, dynamic>{
        'downloadUrl': 'https://github.com/nutrifresh-create/nutrifresh-apps/releases/download/latest-desktop/NutriFresh_Office.exe',
      };
      expect(OfficeUpdateService.resolveDesktopDownloadUrl(m, isMac: false), endsWith('NutriFresh_Office.exe'));
      expect(OfficeUpdateService.resolveDesktopDownloadUrl(m, isMac: true), endsWith('NutriFresh_Office_MacBook.dmg'));
    });
  });

  group('v2.3.2 — Verifikasi Kulakan Staf, Tare & Moving Average HPP', () {
    test('OfficePurchase parses pending staff crate receiving & calculates moving average HPP accurately', () {
      final pur = OfficePurchase.fromRow({
        'id': 'PUR-OFF-1',
        'branch_id': 'cabang-1',
        'supplier_name': 'ABC Cilacap',
        'payment_status': 'Menunggu Harga',
        'data': {
          'pricingStatus': 'pending_owner',
          'cashFromDrawer': 100000,
          'items': [
            {
              'productId': 'NF-ANGGUR-LONG-CRIMSON',
              'productName': 'Anggur Long Crimson',
              'unit': 'Gram',
              'baseQty': 5255,
              'grossBaseQty': 5255,
              'tareBaseQty': 0,
              'includesCrate': true,
              'unitCost': 0,
              'subtotal': 0,
            }
          ],
        },
      });
      expect(pur.isPendingOwner, isTrue);
      expect(pur.hasUnweighedCrate, isTrue);
      expect(pur.cashFromDrawer, 100000);

      final avg = OfficePurchase.computeMovingAverageCost(
        currentStockBase: 6500,
        oldUnitCost: 70000,
        incomingBaseQty: 4500,
        incomingUnitCost: 80000,
        unit: 'Gram',
      );
      expect(avg.round(), 76923);

      final freshAvg = OfficePurchase.computeMovingAverageCost(
        currentStockBase: 4500,
        oldUnitCost: 70000,
        incomingBaseQty: 4500,
        incomingUnitCost: 80000,
        unit: 'Gram',
      );
      expect(freshAvg, 80000);
      expect(OfficeConfig.appVersion, '2.3.5');
      expect(OfficeConfig.buildNumber, 20000008);
    });
  });

  group('v2.3.3 — Granular POS Role Permission Matrix & Mobile Kasir Guard', () {
    test('OfficeCustomRole defaults kasir_on_phone OFF for Kasir and ON for Kepala Toko', () {
      final kasirDef = defaultPosPermissionsForRoleName('Kasir & Operasional');
      expect(kasirDef, isNot(contains('kasir_on_phone')));
      expect(kasirDef, contains('stock_opname_waste'));

      final kepalaDef = defaultPosPermissionsForRoleName('Kepala Toko');
      expect(kepalaDef, contains('kasir_on_phone'));
      expect(kepalaDef.length, kAllPosPermissionKeys.length);

      final kasirWithPrice = OfficeCustomRole.fromMap({
        'name': 'Kasir & Operasional',
        'tabs': ['absensi', 'kasir', 'stok'],
        'permissions': ['edit_price', 'stock_opname_waste'],
      });
      expect(kasirWithPrice.permissions, contains('edit_price'));
      expect(kasirWithPrice.permissions, isNot(contains('kasir_on_phone')));
      expect(kasirWithPrice.permissions, isNot(contains('void_return')));

      final lockedRole = OfficeCustomRole.fromMap({
        'name': 'Kepala Toko',
        'tabs': ['absensi', 'kasir'],
        'permissions': <String>[],
      });
      expect(lockedRole.permissions, isEmpty);
    });
  });

  group('v2.3.5 — Smart Pre-Permission & Direct Settings', () {
    test('OfficePermissionHelper enforces 3-day cooldown & max 3 auto prompts', () {
      const dayMs = 24 * 60 * 60 * 1000;
      const now = 1700000000000;
      expect(
        OfficePermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: true,
          dismissCount: 0,
          lastDismissMs: 0,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        OfficePermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: now - dayMs,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        OfficePermissionHelper.shouldShowAutoNotificationPrompt(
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
