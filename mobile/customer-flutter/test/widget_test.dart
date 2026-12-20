import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrifresh_customer/core/theme/nutrifresh_theme.dart';
import 'package:nutrifresh_customer/core/utils/qris_engine.dart';
import 'package:nutrifresh_customer/core/widgets/nf_fruit_loader.dart';
import 'package:nutrifresh_customer/data/repositories/member_repository.dart';
import 'package:nutrifresh_customer/data/repositories/shop_repository.dart';
import 'package:nutrifresh_customer/data/services/catalog_service.dart';
import 'package:nutrifresh_customer/data/services/session_storage_service.dart';
import 'package:nutrifresh_customer/data/services/supabase_auth_service.dart';
import 'package:nutrifresh_customer/domain/models/member_account.dart';
import 'package:nutrifresh_customer/domain/models/store_models.dart';
import 'package:nutrifresh_customer/ui/features/auth/view_models/auth_view_model.dart';
import 'package:nutrifresh_customer/ui/features/auth/views/auth_shell_view.dart';
import 'package:nutrifresh_customer/ui/features/catalog/view_models/shop_view_model.dart';

class _FakeAuthService extends SupabaseAuthService {
  @override
  Future<Map<String, dynamic>> loginMemberPin({
    required String phone,
    required String pin,
  }) async {
    return {
      'ok': true,
      'member': {
        'id': 'm-1',
        'phone': phone,
        'name': 'Ibu Sari',
        'points': 125,
      },
    };
  }

  @override
  Future<List<Map<String, dynamic>>> fetchPublicProducts({
    int limit = 120,
  }) async {
    return const [];
  }
}

class _FakeCatalogService extends CatalogService {
  @override
  Future<List<Map<String, dynamic>>> fetchProducts({int limit = 150}) async {
    return const [
      {
        'id': 'p1',
        'name': 'Alpukat Mentega',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 36000,
        'stock': 5000,
        'img_url': '',
        'data': {'desc': 'Pulen dan creamy'},
      },
      {
        'id': 'p2',
        'name': '[OBRAL] Apel Fuji',
        'category': 'Buah Impor',
        'unit': 'Gram',
        'price': 42000,
        'stock': 3000,
        'img_url': '',
        'data': {'origPrice': 52000},
      },
      {
        'id': 'p3',
        'name': 'Durian 100K 3',
        'category': 'Buah Lokal',
        'unit': 'Butir',
        'price': 35000,
        'stock': 12,
        'img_url': '',
        'data': {'bundleQty': 3, 'bundlePrice': 100000},
      },
    ];
  }

  @override
  Future<Map<String, dynamic>> fetchStoreSettings() async => const {};

  @override
  Future<List<Map<String, dynamic>>> fetchCustomerOrders({
    required List<String> refs,
    String phone = '',
  }) async =>
      const [];

  @override
  Future<Map<String, dynamic>> fetchMemberPortal({
    required String phone,
    String pin = '',
  }) async =>
      const {'vouchers': []};
}

class _FakeStorage extends SessionStorageService {
  MemberAccount? _saved;
  bool _guest = false;
  List<CartItem> _cart = const [];
  final List<String> _refs = [];

  @override
  Future<void> saveMember(MemberAccount member) async {
    _saved = member;
    _guest = false;
  }

  @override
  Future<MemberAccount?> readMember() async => _saved;

  @override
  Future<void> clearSession() async {
    _saved = null;
    _guest = false;
  }

  @override
  Future<void> setGuestMode(bool enabled) async {
    _guest = enabled;
  }

  @override
  Future<bool> isGuestMode() async => _guest;

  @override
  Future<void> saveCart(List<CartItem> items) async {
    _cart = List<CartItem>.from(items);
  }

  @override
  Future<List<CartItem>> readCart() async => _cart;

  @override
  Future<void> addOrderRef(String code) async {
    _refs.add(code);
  }

  @override
  Future<List<String>> readOrderRefs() async => _refs;
}

void main() {
  group('Domain models', () {
    test('MemberAccount.fromMap parses numeric and string points', () {
      final a = MemberAccount.fromMap({
        'id': '1',
        'phone': '08123456789',
        'name': 'Budi',
        'points': '42',
      });
      expect(a.name, 'Budi');
      expect(a.points, 42);
    });

    test('CatalogProduct formats Gram price unit as Kg and detects promo', () {
      final p = CatalogProduct.fromMap({
        'id': 'p1',
        'name': '[OBRAL] Durian Bawor',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 120000,
        'stock': 1500,
        'img_url': 'https://example.com/d.jpg',
        'data': {'origPrice': 150000},
      });
      expect(p.displayPriceUnit, 'Kg');
      expect(p.isPromo, isTrue);
      expect(p.discountPercent, 20);
      expect(p.moodKey, 'promo');
    });
  });

  group('QrisEngine & pricing helpers', () {
    test('builds valid dynamic QRIS Mandiri and BRI preserving spaces', () {
      final mandiri = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultMandiriPayload,
        45000,
      );
      expect(mandiri.contains('010212'), isTrue);
      expect(mandiri.contains('540545000'), isTrue);
      expect(mandiri.contains('6013Cilacap (Kab)'), isTrue);
      final mBody = mandiri.substring(0, mandiri.length - 4);
      final mCrc = mandiri.substring(mandiri.length - 4);
      expect(mCrc, QrisEngine.computeCrc16(mBody));

      final bri = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultBriPayload,
        125000,
      );
      expect(bri.contains('010212'), isTrue);
      expect(bri.contains('5406125000'), isTrue);
      expect(bri.contains('5912NUTRI FRESH.'), isTrue);
      final bBody = bri.substring(0, bri.length - 4);
      final bCrc = bri.substring(bri.length - 4);
      expect(bCrc, QrisEngine.computeCrc16(bBody));
    });

    test('roundToThousand and calculateLineAmount handle bundles', () {
      expect(roundToThousand(0), 0);
      expect(roundToThousand(400), 1000);
      expect(roundToThousand(17499), 17000);
      expect(roundToThousand(17500), 18000);

      // Durian 100K 3 (satuan 35K): beli 3 = 100K, beli 4 = 135K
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
  });

  group('AuthViewModel validation', () {
    test('rejects short WhatsApp number and non-6-digit PIN', () async {
      final vm = AuthViewModel(
        repository: MemberRepository(
          authService: _FakeAuthService(),
          storage: _FakeStorage(),
        ),
      );

      final badPhone = await vm.login(phone: '123', pin: '123456');
      expect(badPhone, isFalse);
      expect(vm.errorMessage, isNotNull);

      final badPin = await vm.login(phone: '081234567890', pin: '123');
      expect(badPin, isFalse);
      expect(vm.errorMessage, contains('6 digit'));
    });

    test('logs in member and persists session', () async {
      final vm = AuthViewModel(
        repository: MemberRepository(
          authService: _FakeAuthService(),
          storage: _FakeStorage(),
        ),
      );

      final ok = await vm.login(phone: '081234567890', pin: '654321');
      expect(ok, isTrue);
      expect(vm.member?.name, 'Ibu Sari');
      expect(vm.member?.points, 125);
    });
  });

  group('ShopViewModel', () {
    test('filters categories, manages cart, and caps voucher discount', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      expect(vm.allProducts.length, 3);

      vm.selectCategory('promo');
      expect(vm.filteredProducts.length, 1);
      expect(vm.filteredProducts.first.cleanName, 'Apel Fuji');

      vm.selectCategory('all');
      vm.setSearchQuery('durian');
      expect(vm.filteredProducts.length, 1);

      final alpukat = vm.allProducts.first;
      await vm.quickAdd(alpukat); // 500 gr -> 18.000
      expect(vm.cartSubtotal, 18000);

      vm.selectVoucher(
        const MemberVoucher(
          voucherCode: 'BIG50',
          title: 'Voucher Besar',
          discountRp: 50000,
        ),
      );
      expect(vm.voucherDiscount, 18000);
      expect(vm.cartEstimatedTotal, 0);

      await vm.stepCartItem(alpukat.id, 1); // 750 gr -> 27.000
      expect(vm.cartSubtotal, 27000);
      await vm.clearCart();
      expect(vm.cartItemCount, 0);
      expect(vm.selectedVoucher, isNull);
    });
  });

  testWidgets('NfFruitMorphLoader animates fruit morph smoothly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: NfTheme.light(),
        home: const Scaffold(
          body: Center(
            child: NfFruitMorphLoader(
              size: 48,
              label: 'Memuat buah segar...',
            ),
          ),
        ),
      ),
    );
    expect(find.text('Memuat buah segar...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AuthShellView renders 3D fruit hero and switches modes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final vm = AuthViewModel(
      repository: MemberRepository(
        authService: _FakeAuthService(),
        storage: _FakeStorage(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: NfTheme.light(),
        home: AuthShellView(
          viewModel: vm,
          onAuthenticated: () {},
          onToggleTheme: () {},
          themeMode: ThemeMode.light,
        ),
      ),
    );

    // Daftarkan frame awal ticker lalu selesaikan animasi masuk (780ms).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Selamat Datang'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);

    await tester.ensureVisible(find.text('Daftar baru'));
    await tester.pump();
    await tester.tap(find.text('Daftar baru'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 850));

    expect(find.text('Mulai\nBelanja Segar'), findsOneWidget);
    expect(find.text('Buat Akun Member'), findsOneWidget);
  });
}
