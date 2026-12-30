import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nutrifresh_customer/core/utils/nf_image_compressor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nutrifresh_customer/core/data/cilacap_places.dart';
import 'package:nutrifresh_customer/core/motion/nf_motion.dart';
import 'package:nutrifresh_customer/core/services/nf_permission_helper.dart';
import 'package:nutrifresh_customer/core/services/app_update_service.dart';
import 'package:nutrifresh_customer/core/services/map_link_resolver.dart';
import 'package:nutrifresh_customer/core/theme/nutrifresh_theme.dart';
import 'package:nutrifresh_customer/core/utils/qris_engine.dart';
import 'package:nutrifresh_customer/core/widgets/nf_animations.dart';
import 'package:nutrifresh_customer/core/widgets/nf_fruit_image.dart';
import 'package:nutrifresh_customer/core/widgets/nf_fruit_loader.dart';
import 'package:nutrifresh_customer/core/widgets/nf_glass.dart';
import 'package:nutrifresh_customer/core/widgets/nf_pull_refresh.dart';
import 'package:nutrifresh_customer/ui/features/catalog/views/nf_floating_pill.dart';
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
import 'package:nutrifresh_customer/ui/features/catalog/views/app_update_dialog.dart';
import 'package:nutrifresh_customer/ui/features/catalog/views/product_detail_page.dart';
import 'package:nutrifresh_customer/ui/features/catalog/views/store_info_card.dart';
import 'package:nutrifresh_customer/ui/features/splash/views/splash_view.dart';

class _FakeAuthService extends SupabaseAuthService {
  @override
  Future<Map<String, dynamic>> loginMemberPin({
    required String phone,
    required String pin,
  }) async {
    return {
      'ok': true,
      'sessionToken': 'fake-session-tok',
      'member': {
        'id': 'm-1',
        'phone': phone,
        'name': 'Ibu Sari',
        'points': 125,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> fetchWaVerifyConfig() async =>
      const {'enabled': false, 'bot_phone': ''};

  @override
  Future<Map<String, dynamic>> startWaRegisterVerification({
    required String phone,
    required String name,
    required String pin,
    String address = '',
    String addressNote = '',
    String email = '',
  }) async =>
      const {'ok': false, 'fallback_direct': true};

  @override
  Future<List<Map<String, dynamic>>> fetchPublicProducts({
    int limit = 120,
  }) async {
    return const [];
  }
}

class _FakeCatalogService extends CatalogService {
  @override
  Future<List<Map<String, dynamic>>> fetchPublicPointRewards() async => const [];

  @override
  Future<bool> registerPushDevice({
    required String token,
    String customerPhone = '',
    String userEmail = '',
    String? platform,
    String branchId = 'cabang-1',
  }) async =>
      true;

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
      {
        'id': 'sup-1',
        'name': 'Plastik Kresek Besar',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Pcs',
        'price': 500,
        'stock': 200,
        'img_url': '',
        'data': {},
      },
      {
        'id': 'zero-1',
        'name': 'Nanas Madu Habis',
        'category': 'Buah Lokal',
        'unit': 'Pcs',
        'price': 15000,
        'stock': 0,
        'img_url': '',
        'data': {},
      },
    ];
  }

  @override
  Future<Map<String, dynamic>> fetchStoreSettings() async => const {
        'qrisActiveBank': 'bri',
      };

  @override
  Future<Map<String, dynamic>> fetchCustomerOrdersPayload({
    required List<Map<String, String>> refs,
    String phone = '',
    String sessionToken = '',
  }) async =>
      const {'orders': [], 'paymentInfo': {}};

  @override
  Future<Map<String, dynamic>> fetchMemberPortal({
    required String phone,
    String pin = '',
    String sessionToken = '',
  }) async =>
      const {
        'member': {
          'id': 'm-1',
          'phone': '081234567890',
          'name': 'Ibu Sari',
          'points': 125,
          'savedAddresses': [
            {
              'id': 'web-addr-1',
              'label': 'Rumah Web',
              'address': 'Jl. Gatot Subroto No. 12 Cilacap',
              'note': 'Pagar hijau',
              'lat': -7.705,
              'lng': 109.015,
              'isDefault': true,
            },
          ],
        },
        'vouchers': [],
        'rewards': [
          {
            'id': 'rew-1',
            'title': 'Potongan Rp 10.000',
            'description': 'Berlaku semua buah segar',
            'pointsCost': 50,
            'rewardType': 'discount_rp',
            'minSpend': 50000,
            'validDays': 30,
            'active': true,
          },
        ],
        'ledger': [
          {'id': 'l-1', 'delta': 25, 'reason': 'Belanja Buah #NF-1001'},
        ],
      };

  @override
  Future<Map<String, dynamic>> submitParcelOrder({
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> items,
    String institution = '',
    String note = '',
    String paymentPlan = 'Konfirmasi WA',
    String branchId = 'cabang-1',
    String? idempotencyKey,
  }) async =>
      const {'orderCode': 'PO-261220-ABCD', 'receiptToken': 'TOKEN1'};

  @override
  Future<List<Map<String, dynamic>>> fetchBranchInventory(
    String branchId,
  ) async =>
      const [];

  @override
  Future<Map<String, dynamic>> callSendPushEdge(
    Map<String, dynamic> body,
  ) async =>
      const {'ok': true};

  @override
  Future<Map<String, dynamic>> validateManualVoucherCode({
    required String code,
    required int subtotal,
    String phone = '',
  }) async {
    if (code.trim().toUpperCase() == 'SEGAR10') {
      return {
        'ok': true,
        'title': 'Promo Segar 10rb',
        'discount_rp': 10000,
        'min_spend': 0,
      };
    }
    return {'ok': false, 'error': 'Kode tidak ditemukan.'};
  }

  @override
  Future<bool> cancelCustomerOrder({
    required String orderId,
    required String token,
    required String reason,
  }) async =>
      true;

  @override
  Future<Map<String, dynamic>> submitOrderReviewRemote({
    required String orderCode,
    required int rating,
    required List<String> tags,
    required String comment,
    required List<String> productNames,
    required String reviewerName,
    String token = '',
  }) async =>
      const {'ok': true, 'bonus_points': 5};

  @override
  Future<Map<String, dynamic>> fetchProductReviews(
    String productName, {
    int limit = 20,
  }) async =>
      const {'avg_rating': 0, 'total_reviews': 0, 'reviews': []};

  @override
  Future<Map<String, dynamic>?> fetchLatestReleaseManifest() async => null;
}

class _FakeStorage extends SessionStorageService {
  MemberAccount? _saved;
  String _tok = '';
  bool _guest = false;
  List<CartItem> _cart = const [];
  List<SavedAddress> _addrs = const [];
  String? _selAddr;
  final List<Map<String, String>> _refs = [];

  @override
  Future<void> saveMember(MemberAccount member) async {
    _saved = member;
    _guest = false;
  }

  @override
  Future<MemberAccount?> readMember() async => _saved;

  @override
  Future<void> saveSessionToken(String token) async {
    _tok = token;
  }

  @override
  Future<String> readSessionToken() async => _tok;

  @override
  Future<void> clearSession() async {
    _saved = null;
    _tok = '';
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
  Future<void> saveAddresses(List<SavedAddress> addresses) async {
    _addrs = List<SavedAddress>.from(addresses);
  }

  @override
  Future<List<SavedAddress>> readAddresses() async => _addrs;

  @override
  Future<void> saveSelectedAddressId(String id) async {
    _selAddr = id;
  }

  @override
  Future<String?> readSelectedAddressId() async => _selAddr;

  @override
  Future<void> addOrderRef(String code, {String token = ''}) async {
    _refs.add({'id': code, 'token': token});
  }

  @override
  Future<List<Map<String, String>>> readOrderRefs() async => _refs;

  String? _activeBranch;
  bool _reducedMotion = false;
  Map<String, String> _guestDraft = const {};
  String _seenBroadcast = '';

  @override
  Future<void> saveActiveBranchId(String id) async {
    _activeBranch = id.trim();
  }

  @override
  Future<String?> readActiveBranchId() async => _activeBranch;

  @override
  Future<void> saveReducedMotion(bool enabled) async {
    _reducedMotion = enabled;
  }

  @override
  Future<bool> readReducedMotion() async => _reducedMotion;

  @override
  Future<void> saveGuestDraft({
    required String name,
    required String phone,
  }) async {
    _guestDraft = {'name': name.trim(), 'phone': phone.trim()};
  }

  @override
  Future<Map<String, String>> readGuestDraft() async => _guestDraft;

  @override
  Future<void> saveSeenBroadcastTitle(String title) async {
    _seenBroadcast = title.trim();
  }

  @override
  Future<String> readSeenBroadcastTitle() async => _seenBroadcast;

  Map<String, dynamic> _parcelDraft = const {};
  List<AppNotificationItem> _notifs = const [];
  List<OrderReview> _reviews = const [];

  @override
  Future<void> saveParcelDraft(Map<String, dynamic> draft) async {
    _parcelDraft = Map<String, dynamic>.from(draft);
  }

  @override
  Future<Map<String, dynamic>> readParcelDraft() async => _parcelDraft;

  @override
  Future<void> clearParcelDraft() async {
    _parcelDraft = const {};
  }

  @override
  Future<void> saveNotifications(List<AppNotificationItem> items) async {
    _notifs = List<AppNotificationItem>.from(items);
  }

  @override
  Future<List<AppNotificationItem>> readNotifications() async => _notifs;

  @override
  Future<void> saveReviews(List<OrderReview> reviews) async {
    _reviews = List<OrderReview>.from(reviews);
  }

  @override
  Future<List<OrderReview>> readReviews() async => _reviews;

  List<CatalogProduct> _catalogCache = const [];
  String _dismissedTicker = '';

  @override
  Future<void> saveCatalogCache(List<CatalogProduct> products) async {
    _catalogCache = List<CatalogProduct>.from(products);
  }

  @override
  Future<List<CatalogProduct>> readCatalogCache() async => _catalogCache;

  @override
  Future<void> saveDismissedTicker(String text) async {
    _dismissedTicker = text.trim();
  }

  @override
  Future<String> readDismissedTicker() async => _dismissedTicker;

  @override
  Future<void> clearAccountScopedData() async {
    _cart = const [];
    _addrs = const [];
    _selAddr = null;
    _refs.clear();
    _parcelDraft = const {};
    _notifs = const [];
    _reviews = const [];
  }
}

void main() {
  group('Domain models', () {
    test('MemberAccount.fromMap parses points and fallback saved address', () {
      final a = MemberAccount.fromMap({
        'id': '1',
        'phone': '08123456789',
        'name': 'Budi',
        'points': '42',
        'address': 'Jl. Merapi No. 1',
      });
      expect(a.name, 'Budi');
      expect(a.points, 42);
      expect(a.savedAddresses.length, 1);
      expect(a.savedAddresses.first.isDefault, isTrue);
    });

    test('CatalogProduct excludes supply/packaging and zero-stock fruits', () {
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
      expect(p.isVisibleInCatalog, isTrue);

      final sup = CatalogProduct.fromMap({
        'id': 's1',
        'name': 'Kresek',
        'category': '📦 Bahan & Perlengkapan',
        'unit': 'Pcs',
        'price': 500,
        'stock': 100,
        'img_url': '',
      });
      expect(sup.isSupplyOrPackaging, isTrue);
      expect(sup.isVisibleInCatalog, isFalse);

      final juice = CatalogProduct.fromMap({
        'id': 'j1',
        'name': 'Jus Alpukat',
        'category': '🍹 Aneka Jus Buah',
        'unit': 'Cup',
        'price': 15000,
        'stock': 0,
        'img_url': '',
      });
      expect(juice.isVisibleInCatalog, isTrue);
    });
  });

  group('QrisEngine, POS active QRIS & Bank Transfer accounts', () {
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

    test('StoreSettings exposes only active POS QRIS and 2 bank accounts', () {
      final sBri = StoreSettings.fromMap({'qrisActiveBank': 'bri'});
      expect(sBri.activeQrisBankLabel, 'Bank BRI');
      expect(sBri.activeQrisPayload, QrisEngine.defaultBriPayload);

      final sMan = StoreSettings.fromMap({'qrisActiveBank': 'mandiri'});
      expect(sMan.activeQrisBankLabel, 'Bank Mandiri');
      expect(sMan.activeQrisPayload, QrisEngine.defaultMandiriPayload);

      expect(sBri.bankAccounts.length, 2);
      expect(sBri.bankAccounts[0].accountNumber, '667001015597536');
      expect(sBri.bankAccounts[0].accountHolder, 'ETIK PURWANINGSIH');
      expect(sBri.bankAccounts[1].accountNumber, '1350021037211');
      expect(sBri.bankAccounts[1].accountHolder, 'BILHUDA FAUZU YUSUF');

      expect(sBri.transferActiveBank, 'bri');
      expect(sBri.activeBankAccount.accountNumber, '667001015597536');
      final sTransferMan = StoreSettings.fromMap({'transferActiveBank': 'mandiri'});
      expect(sTransferMan.transferActiveBank, 'mandiri');
      expect(sTransferMan.activeBankAccount.accountNumber, '1350021037211');
    });

    test('roundToThousand and calculateLineAmount handle bundles', () {
      expect(roundToThousand(0), 0);
      expect(roundToThousand(400), 1000);
      expect(roundToThousand(17499), 17000);
      expect(roundToThousand(17500), 18000);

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
      expect(vm.sessionToken, 'fake-session-tok');
    });
  });

  group('ShopViewModel', () {
    test('filters out supplies, supports saved addresses & undo remove', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      // Plastik Kresek (supply) & Nanas Madu (stok 0) harus tersaring otomatis!
      expect(vm.allProducts.length, 3);
      expect(vm.settings.activeQrisBankLabel, 'Bank BRI');

      vm.selectCategory('promo');
      expect(vm.filteredProducts.length, 1);
      expect(vm.filteredProducts.first.cleanName, 'Apel Fuji');

      // Pencarian lintas kategori
      vm.setSearchQuery('durian');
      expect(vm.filteredProducts.length, 1);
      expect(vm.filteredProducts.first.cleanName, 'Durian 100K 3');
      vm.setSearchQuery('');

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

      final savedItem = vm.findInCart(alpukat.id)!;
      await vm.removeCartItem(alpukat.id);
      expect(vm.cartItemCount, 0);
      await vm.upsertCartItem(savedItem);
      expect(vm.cartItemCount, 1);

      await vm.saveAddress(
        const SavedAddress(
          id: 'a1',
          label: 'Rumah',
          address: 'Jl. Merapi No. 356 Cilacap',
          isDefault: true,
        ),
      );
      expect(vm.selectedAddress?.label, 'Rumah');

      // Sinkron alamat dari web via sessionToken
      await vm.syncMemberPortal(phone: '081234567890', sessionToken: 'abc123');
      expect(vm.addresses.any((a) => a.label == 'Rumah Web'), isTrue);

      // Submit PO Parsel langsung ke RPC
      final poCode = await vm.submitParcelOrder(
        customerName: 'Ibu Sari',
        customerPhone: '081234567890',
        items: const [
          {
            'parcelType': 'Parcel Keranjang',
            'qty': 1,
            'unitPrice': 250000,
          },
        ],
      );
      expect(poCode, 'PO-261220-ABCD');

      await vm.clearCart();
      expect(vm.cartItemCount, 0);
    });
  });

  testWidgets('NfSlidingSegment slides smoothly between options', (
    tester,
  ) async {
    var selected = 'QRIS';
    await tester.pumpWidget(
      MaterialApp(
        theme: NfTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(16),
              child: NfSlidingSegment(
                options: const ['QRIS', 'Transfer', 'COD'],
                selected: selected,
                onSelect: (v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Transfer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, 'Transfer');
    expect(tester.takeException(), isNull);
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
    expect(tester.takeException(), isNull);
  });

  testWidgets('SplashView renders Opsi C cleanly without errors', (
    tester,
  ) async {
    final vm = AuthViewModel(
      repository: MemberRepository(
        authService: _FakeAuthService(),
        storage: _FakeStorage(),
      ),
    );
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: NfTheme.light(),
        home: SplashView(
          authViewModel: vm,
          onFinished: () => finished = true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text('NutriFresh'), findsOneWidget);
    expect(finished, isTrue);
  });

  testWidgets('AuthShellView switches Masuk <-> Daftar Member & accepts typing in 3-field register form', (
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
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Masuk Akun Member'), findsOneWidget);
    expect(find.text('Daftar Member'), findsOneWidget);

    await tester.tap(find.text('Daftar Member'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Daftar Member Gratis'), findsOneWidget);
    expect(find.text('1. Nama Panggilan / Lengkap'), findsOneWidget);
    expect(find.text('2. Nomor WhatsApp Aktif'), findsOneWidget);
    expect(find.text('3. Buat PIN 6 Digit'), findsOneWidget);
    expect(find.text('Email Pemulihan (Opsional)'), findsNothing);
    expect(find.text('Alamat Rumah (Opsional)'), findsNothing);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'Ibu Sari');
    await tester.enterText(fields.at(1), '081338082277');
    await tester.enterText(fields.at(2), '123456');
    await tester.enterText(fields.at(3), '123456');
    await tester.pump();

    expect(find.text('Ibu Sari'), findsOneWidget);
    expect(find.text('081338082277'), findsOneWidget);
    expect(find.text('✓ PIN cocok'), findsOneWidget);
  });

  group('v1.4.0 web parity models & helpers', () {
    test('StoreSettings parses bannerSize heights and googleMapsApiKey', () {
      final compact = StoreSettings.fromMap({'bannerSize': 'compact'});
      final normal = StoreSettings.fromMap({'bannerSize': 'normal'});
      final large = StoreSettings.fromMap({
        'bannerSize': 'large',
        'googleMapsApiKey': 'demo-key-placeholder',
      });
      final unknown = StoreSettings.fromMap({'bannerSize': 'xxl'});

      expect(compact.bannerHeight, 134.0);
      expect(normal.bannerHeight, 174.0);
      expect(large.bannerHeight, 226.0);
      expect(unknown.bannerSize, 'normal');
      expect(unknown.bannerHeight, 174.0);
      expect(large.googleMapsApiKey, 'demo-key-placeholder');
      expect(
        large.mergePaymentInfo({'qrisActiveBank': 'bri'}).googleMapsApiKey,
        'demo-key-placeholder',
      );
    });

    test('PromoBannerSlide parses visualMode, chips, ctaText, and focal crop', () {
      final slide = PromoBannerSlide.fromMap({
        'title': 'Obral Mangga',
        'desc': 'Diskon hingga 30%',
        'imgData': 'https://example.com/mangga.png',
        'badge': 'FLASH SALE',
        'theme': 'orange',
        'visualMode': 'poster',
        'ctaText': 'Cek Obral',
        'promoChip': 'Hemat 30%',
        'actionType': 'promo',
        'hideTextOverlay': true,
        'bgPosX': 75,
        'bgPosY': 40,
        'bgZoom': 125,
      });

      expect(slide.theme, 'orange');
      expect(slide.visualMode, 'poster');
      expect(slide.ctaText, 'Cek Obral');
      expect(slide.promoChip, 'Hemat 30%');
      expect(slide.actionType, 'promo');
      expect(slide.hideTextOverlay, isTrue);
      expect(slide.bgPosX, 75.0);
      expect(slide.bgPosY, 40.0);
      expect(slide.bgZoom, 125.0);
    });

    test('quickNoteChipsForProduct adapts for Jus, Potong, and Buah', () {
      final buah = CatalogProduct.fromMap({
        'id': 'b1',
        'name': 'Mangga Harum Manis',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 28000,
        'stock': 4000,
      });
      final jus = CatalogProduct.fromMap({
        'id': 'j1',
        'name': 'Jus Alpukat',
        'category': 'Jus Segar',
        'unit': 'Cup',
        'price': 15000,
        'stock': 0,
      });
      final potong = CatalogProduct.fromMap({
        'id': 'pt1',
        'name': 'Buah Potong Mix',
        'category': 'Buah Potong',
        'unit': 'Box',
        'price': 20000,
        'stock': 10,
      });

      expect(quickNoteChipsForProduct(buah), contains('Siap makan hari ini'));
      expect(quickNoteChipsForProduct(jus), contains('Tanpa gula'));
      expect(quickNoteChipsForProduct(potong), contains('Siap santap dingin'));
    });

    test('ShopViewModel.relatedProducts excludes current product', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      final first = vm.filteredProducts.first;
      final related = vm.relatedProducts(first, max: 6);
      expect(related.any((p) => p.id == first.id), isFalse);
      expect(related, isNotEmpty);
    });

    testWidgets('NfSlidingSegment supports custom fontSize and empty selection', (
      tester,
    ) async {
      String current = '';
      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: 196,
              child: NfSlidingSegment(
                options: const ['simpel', 'bersih', 'satelit'],
                labels: const ['Simpel', 'Bersih', 'Satelit'],
                selected: current,
                height: 30,
                fontSize: 10.5,
                onSelect: (v) => current = v,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Simpel'), findsOneWidget);
      expect(find.text('Bersih'), findsOneWidget);
      expect(find.text('Satelit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v1.5.0 floating pill & smooth fruit image', () {
    testWidgets('NfFloatingStatusPill morphs from Cart Pill to Live Order Pill', (
      tester,
    ) async {
      final order = OnlineOrderSummary.fromMap({
        'order_code': 'NF-9901',
        'order_status': 'Diantar Kurir',
        'final_total': 78000,
        'payment_method': 'QRIS',
        'delivery_mode': 'Kirim ke Rumah',
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: Center(
              child: NfFloatingStatusPill(
                cartItemCount: 2,
                cartSubtotal: 50000,
                freeShippingMinOrder: 100000,
                activeOrders: const [],
                accentColor: NfColors.forest,
                onTapCart: () {},
                onTapOrders: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Keranjang Belanja'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Rp 50.000'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: Center(
              child: NfFloatingStatusPill(
                cartItemCount: 0,
                cartSubtotal: 0,
                freeShippingMinOrder: 100000,
                activeOrders: [order],
                accentColor: NfColors.forest,
                onTapCart: () {},
                onTapOrders: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Keranjang Belanja'), findsNothing);
      expect(find.text('Pesanan #NF-9901'), findsOneWidget);
      expect(find.text('Pantau →'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('NfFruitImage renders fallback gracefully on empty URL', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: const Scaffold(
            body: SizedBox(
              width: 80,
              height: 80,
              child: NfFruitImage(url: ''),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.eco_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Tahap 3 models (order detail, rewards, ledger)', () {
    test('OnlineOrderSummary parses photos, courier, chat, and progress step', () {
      final ord = OnlineOrderSummary.fromMap({
        'id': 'o-1',
        'orderCode': 'NF-888',
        'orderStatus': 'Diantar Kurir',
        'finalTotal': 120000,
        'shippingFee': 12000,
        'courierName': 'Mas Budi',
        'weighPhotoUrl': 'https://example.com/weigh.jpg',
        'paymentProofUrl': 'https://example.com/pay.jpg',
        'deliveryProofUrl': 'https://example.com/deliv.jpg',
        'items': [
          {
            'name': 'Mangga Harum Manis',
            'qty': 1000,
            'unit': 'Gram',
            'price': 30000,
          },
        ],
        'orderChat': [
          {'id': 'm1', 'sender': 'customer', 'name': 'Sari', 'text': 'Pilih manis ya'},
          {'id': 'm2', 'sender': 'staff', 'name': 'Kasir', 'text': 'Siap bu!'},
        ],
      });

      expect(ord.grandTotal, 132000);
      expect(ord.courierName, 'Mas Budi');
      expect(ord.progressStepIndex, 3);
      expect(ord.lineItems.single.qtyLabel, '1 Kg');
      expect(ord.lineItems.single.subtotal, 30000);
      expect(ord.orderChat.length, 2);
      expect(ord.orderChat.first.isCustomer, isTrue);
      expect(ord.orderChat.last.isCustomer, isFalse);
      expect(ord.weighPhotoUrl, 'https://example.com/weigh.jpg');
    });

    test('PointReward & PointLedgerEntry parse portal sync payload', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize(memberPhone: '081234567890', sessionToken: 'tok-1');
      expect(vm.rewards.length, 1);
      expect(vm.rewards.first.pointsCost, 50);
      expect(vm.pointLedger.length, 1);
      expect(vm.pointLedger.first.delta, 25);
    });
  });

  group('v2.0.0 multi-branch, parcel config, voucher & smooth pull refresh', () {
    test('StoreBranch.estimateShipping handles normal, free, out-of-range, and ojol', () {
      const staff = StoreBranch(
        id: 'cabang-1',
        name: 'NutriFresh Pusat',
        deliveryChannel: 'staff',
        shippingBaseFee: 5000,
        shippingBaseKm: 2.0,
        shippingPerKmFee: 2000,
        maxDeliveryKm: 10.0,
        freeShippingMinOrder: 100000,
        freeShippingMaxKm: 5.0,
      );
      expect(staff.estimateShipping(1.5, 50000).fee, 5000);
      expect(staff.estimateShipping(3.2, 50000).fee, 9000);
      expect(staff.estimateShipping(4.0, 120000).fee, 0);
      expect(staff.estimateShipping(12.0, 120000).isOutOfRange, isTrue);

      const ojol = StoreBranch(
        id: 'cabang-2',
        name: 'NutriFresh Barat',
        deliveryChannel: 'ojol',
      );
      final qOjol = ojol.estimateShipping(4.0, 50000);
      expect(qOjol.isOjol, isTrue);
      expect(qOjol.fee, 0);
    });

    test('ParcelTypeConfig matches fixed-tier presets and minimum budgets', () {
      final pir = ParcelTypeConfig.forKey('Parcel Piringan');
      expect(pir.minBudget, 50000);
      expect(pir.fixedTierOnly, isTrue);
      expect(pir.presets, [50000, 75000, 100000]);
      expect(pir.snapBudget(63000), 50000);
      expect(pir.snapBudget(75000), 75000);

      final ker = ParcelTypeConfig.forKey('Parcel Keranjang');
      expect(ker.minBudget, 120000);
      expect(ker.fixedTierOnly, isTrue);
      expect(ker.presets, [120000, 150000, 200000, 250000, 300000, 350000, 400000]);

      final box = ParcelTypeConfig.forKey('Parcel Box');
      expect(box.minBudget, 120000);
      expect(box.fixedTierOnly, isTrue);
      expect(box.presets, [120000, 150000, 200000, 250000]);

      expect(ParcelTypeConfig.forKey('Buket Buah').minBudget, 200000);
      expect(ParcelTypeConfig.forKey('Buket Buah').fixedTierOnly, isFalse);
      expect(ParcelTypeConfig.forKey('Custom').minBudget, 50000);
      expect(ParcelTypeConfig.forKey('Custom').fixedTierOnly, isFalse);
    });

    test('MemberVoucher.minSpend is enforced in ShopViewModel', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      final alpukat = vm.allProducts.first; // Rp 36.000/kg -> 500gr = Rp 18.000
      await vm.quickAdd(alpukat);

      vm.selectVoucher(
        const MemberVoucher(
          voucherCode: 'MIN50K',
          title: 'Diskon 10rb min 50rb',
          discountRp: 10000,
          minSpend: 50000,
        ),
      );
      expect(vm.isSelectedVoucherEligible, isFalse);
      expect(vm.voucherDiscount, 0);

      await vm.stepCartItem(alpukat.id, 4); // 1.500gr = Rp 54.000
      expect(vm.cartSubtotal >= 50000, isTrue);
      expect(vm.isSelectedVoucherEligible, isTrue);
      expect(vm.voucherDiscount, 10000);
    });

    test('PromoBannerSlide.isVisibleNow respects active, obral, and schedule', () {
      const inactive = PromoBannerSlide(title: 'Off', subtitle: '', active: false);
      expect(inactive.isVisibleNow(hasObralStock: true), isFalse);

      const obralOnly = PromoBannerSlide(
        title: 'Obral',
        subtitle: '',
        autoOnlyWhenObral: true,
      );
      expect(obralOnly.isVisibleNow(hasObralStock: false), isFalse);
      expect(obralOnly.isVisibleNow(hasObralStock: true), isTrue);

      const expired = PromoBannerSlide(
        title: 'Old',
        subtitle: '',
        endDate: '2020-01-01',
      );
      expect(expired.isVisibleNow(hasObralStock: true), isFalse);
    });

    test('MemberAccount, CatalogProduct & OnlineOrderSummary parse v2 fields', () {
      final m = MemberAccount.fromMap({
        'id': 'm-9',
        'phone': '08123456789',
        'name': 'Rina',
        'points': 200,
        'tier': 'Gold',
        'visits': 12,
        'totalSpend': 1450000,
      });
      expect(m.tier, 'Gold');
      expect(m.visits, 12);
      expect(m.totalSpend, 1450000);

      final durian = CatalogProduct.fromMap({
        'id': 'd1',
        'name': 'Durian Bawor',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 110000,
        'stock': 2000,
      });
      expect(durian.isDurian, isTrue);
      final overridden = durian.withBranchOverride(priceOverride: 95000, stockOverride: 0);
      expect(overridden.price, 95000);
      expect(overridden.stock, 0);

      final o = OnlineOrderSummary.fromMap({
        'orderCode': 'PO-261220-01',
        'orderStatus': 'Dibatalkan',
        'deliveryMode': 'Ojol Maxim',
        'voidReason': 'Stok habis',
        'discountRp': 15000,
        'courierLat': -7.705,
        'courierLng': 109.015,
      });
      expect(o.isParcelPo, isTrue);
      expect(o.isOjolDelivery, isTrue);
      expect(o.canConfirmOjolReceived, isFalse);
      expect(o.isDoneOrCancelled, isTrue);
      expect(o.voidReason, 'Stok habis');
      expect(o.discountRp, 15000);
      expect(o.courierLat, -7.705);

      final liveCourier = OnlineOrderSummary.fromMap({
        'orderCode': 'NF-LIVE-01',
        'orderStatus': 'Diantar Ojol',
        'deliveryMode': 'Kirim ke Rumah',
        'courierLiveLat': -7.711,
        'courierLiveLng': 109.022,
        'courierLiveAt': '2026-12-21T05:00:00Z',
      });
      expect(liveCourier.canConfirmOjolReceived, isTrue);
      expect(liveCourier.courierLat, -7.711);
      expect(liveCourier.courierLng, 109.022);
      expect(liveCourier.courierUpdatedAt, '2026-12-21T05:00:00Z');

      final codWait = OnlineOrderSummary.fromMap({
        'orderCode': 'NF-COD-01',
        'orderStatus': 'Menunggu Persetujuan',
        'paymentMethod': 'COD / Tunai',
      });
      expect(codWait.needsPayment, isTrue);
      expect(codWait.isCod, isTrue);
    });

    testWidgets('NfFruitPullRefresh wraps child cleanly without errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: NfFruitPullRefresh(
              onRefresh: () async {},
              child: ListView(
                children: const [
                  SizedBox(height: 120, child: Center(child: Text('Katalog'))),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Katalog'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v2.1.0+9 pin merge, manual voucher, notifications & reviews', () {
    test('loadAddresses prefers pinned copy over stale pinless duplicate', () async {
      final storage = _FakeStorage();
      await storage.saveAddresses(const [
        SavedAddress(
          id: 'ADDR-MEM-DEFAULT',
          label: 'Rumah',
          address: 'Jl. Merapi No. 356 Cilacap',
          isDefault: true,
        ),
      ]);
      final repo = ShopRepository(
        catalogService: _FakeCatalogService(),
        storage: storage,
      );
      const mem = MemberAccount(
        id: 'm1',
        phone: '08123456789',
        name: 'Sandi',
        savedAddresses: [
          SavedAddress(
            id: 'ADDR-WEB-1',
            label: 'Rumah',
            address: 'Jl. Merapi No. 356 Cilacap',
            lat: -7.705,
            lng: 109.015,
            isDefault: true,
          ),
        ],
      );
      final merged = await repo.loadAddresses(member: mem);
      expect(merged.length, 1);
      expect(merged.first.hasPin, isTrue);
      expect(merged.first.lat, -7.705);
    });

    test('PointLedgerEntry parses live deltaPoints & balanceAfter keys', () {
      final entry = PointLedgerEntry.fromMap({
        'id': 'PTS-E-F1B5CC2937',
        'note': 'Poin belanja nota TRX-MXQY8J18-KRXM',
        'deltaPoints': 91,
        'balanceAfter': 219,
        'createdAt': '2026-12-17T02:37:33.760391+00:00',
      });
      expect(entry.delta, 91);
      expect(entry.balanceAfter, 219);
      expect(entry.reason, 'Poin belanja nota TRX-MXQY8J18-KRXM');
    });

    test('worthRpForPoints matches web 50pt = Rp 1.000 rule', () {
      const s = StoreSettings();
      expect(s.worthRpForPoints(219), 4000);
      expect(s.worthRpForPoints(49), 0);
      expect(s.worthRpForPoints(50), 1000);
      final custom = s.withPointConfig(redeemUnitPoints: 25, redeemUnitRp: 500);
      expect(custom.worthRpForPoints(100), 2000);
    });

    test('naturalAmbient stays green without jarring blue moods', () {
      expect(NfCategoryMood.naturalAmbient.length, greaterThanOrEqualTo(3));
      for (final m in NfCategoryMood.naturalAmbient) {
        final c = m.accent;
        // Pastikan komponen hijau (g) lebih dominan daripada biru (b).
        expect(c.g >= c.b, isTrue);
      }
    });

    test('manual voucher, reviews & notifications work end-to-end', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      await vm.quickAdd(vm.allProducts.first);

      final badErr = await vm.applyManualVoucherCode('SALAH');
      expect(badErr, isNotNull);

      final okErr = await vm.applyManualVoucherCode('segar10');
      expect(okErr, isNull);
      expect(vm.voucherDiscount, 10000);

      final ord = OnlineOrderSummary.fromMap({
        'orderCode': 'NF-REV-1',
        'orderStatus': 'Selesai',
        'items': [
          {'name': 'Alpukat Mentega', 'qty': 1000, 'unit': 'Gram', 'price': 36000},
        ],
      });
      await vm.submitOrderReview(
        order: ord,
        rating: 5,
        tags: const ['Manis', 'Segar'],
        comment: 'Mantap sekali!',
        reviewerName: 'Ibu Sari',
      );
      expect(vm.reviewForOrder('NF-REV-1')?.rating, 5);
      expect(vm.averageRatingForProduct('Alpukat'), 5.0);

      await vm.recordBroadcastNotification(
        const BroadcastPromo(title: 'Promo Akhir Pekan', body: 'Diskon 20%!'),
      );
      expect(vm.unreadNotificationCount, 1);
      await vm.markAllNotificationsRead();
      expect(vm.unreadNotificationCount, 0);
    });
  });

  group('v2.5.0+18 audit fixes (QRIS ml/EMVCo, models, WIB time, logout)', () {
    test('calculateLineAmount supports ml volume unit & QrisEngine strips tag 55-57', () {
      expect(
        calculateLineAmount(price: 20000, unit: 'ml', qty: 500),
        10000,
      );
      final qris = QrisEngine.buildDynamicPayload(
        QrisEngine.defaultMandiriPayload,
        32500,
      );
      expect(qris.contains('010212'), isTrue);
      expect(qris.contains('540532500'), isTrue);
      final body = qris.substring(0, qris.length - 4);
      final crc = qris.substring(qris.length - 4);
      expect(crc, QrisEngine.computeCrc16(body));
    });

    test('OnlineOrderSummary parses weighedItems, voucherDiscountRp & PO fields', () {
      final ord = OnlineOrderSummary.fromMap({
        'orderCode': 'NF-WEIGH-1',
        'orderStatus': 'Menunggu Pembayaran',
        'finalTotal': 45000,
        'voucherDiscountRp': 5000,
        'branchId': 'cabang-2',
        'weighedItems': [
          {'name': 'Anggur Muscat', 'qty': 500, 'unit': 'Gram', 'price': 90000},
        ],
        'items': [
          {'name': 'Anggur Muscat', 'qty': 1000, 'unit': 'Gram', 'price': 90000},
        ],
      });
      expect(ord.lineItems.single.qty, 500);
      expect(ord.discountRp, 5000);
      expect(ord.branchId, 'cabang-2');
      expect(ord.progressStepIndex, 2);
    });

    test('CatalogProduct detects all Durian varieties & dynamic price fallback', () {
      final bawor = CatalogProduct.fromMap({
        'id': 'd-bw',
        'name': 'Bawor Banyumas',
        'category': 'Buah Lokal',
        'unit': 'Butir',
        'price': 0,
        'stock': 5,
        'data': {'isDynamicPrice': true},
      });
      expect(bawor.isDurian, isTrue);
      expect(bawor.effectiveDisplayPrice, 50000.0);

      final mk = CatalogProduct.fromMap({
        'id': 'd-mk',
        'name': 'Musang King Pahang',
        'category': 'Buah Impor',
        'unit': 'Kg',
        'price': 280000,
        'stock': 2000,
      });
      expect(mk.isDurian, isTrue);
      expect(mk.unit, 'Gram');
    });

    test('StoreSettings parses dynamic bankTransferInfo & ShopViewModel keeps promo code on sync', () async {
      final st = StoreSettings.fromMap({
        'bankTransferInfo': 'BCA 1234567890 a.n. NUTRIFRESH JAYA\nBNI 9876543210 a.n. ETIK P',
      });
      expect(st.bankAccounts.length, 2);
      expect(st.bankAccounts.first.bankName, 'BCA');
      expect(st.bankAccounts.first.accountNumber, '1234567890');

      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      await vm.quickAdd(vm.allProducts.first);
      final err = await vm.applyManualVoucherCode('SEGAR10');
      expect(err, isNull);
      expect(vm.selectedVoucher?.isPromoCode, isTrue);

      await vm.syncMemberPortal(phone: '081234567890', sessionToken: 'tok-1');
      expect(vm.selectedVoucher?.voucherCode, 'SEGAR10');

      await vm.resetForLogout();
      expect(vm.cart, isEmpty);
      expect(vm.orders, isEmpty);
      expect(vm.selectedVoucher, isNull);
    });

    test('NfTime formats UTC timestamps cleanly without crashing', () {
      final dt = NfTime.formatDateTime('2026-12-21T06:55:00Z');
      expect(dt, contains('2026'));
      expect(dt.length, greaterThanOrEqualTo(16));
      expect(NfTime.formatDate('2026-12-21T06:55:00Z'), contains('/2026'));
      expect(NfTime.formatTime('2026-12-21T06:55:00Z'), contains(':'));
    });

    test('v2.5.1+19 deduplicates FCM vs status-diff notifications & auto-reads by ref/type', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      final nowIso = DateTime.now().toIso8601String();

      // 1. Generic status diff arrives first, then richer FCM push replaces it (zero duplicates!)
      await vm.recordIncomingNotification(
        AppNotificationItem(
          id: 'ord_ORD-261221-TEST_1',
          title: 'Pesanan #ORD-261221-TEST',
          body: 'Status berubah: Menunggu → Diantar Kurir',
          createdAt: nowIso,
          type: 'order',
          refCode: 'ORD-261221-TEST',
        ),
      );
      await vm.recordIncomingNotification(
        AppNotificationItem(
          id: 'fcm_1001',
          title: '🛵 Pesanan Sedang Diantar! #ORD-261221-TEST',
          body: 'Kurir sedang menuju alamat Anda.',
          createdAt: nowIso,
          type: 'order',
          refCode: 'ORD-261221-TEST',
        ),
      );
      expect(vm.notifications.length, 1);
      expect(vm.notifications.first.title, contains('Sedang Diantar'));

      // 2. Subsequent generic status diff for same order is ignored
      await vm.recordIncomingNotification(
        AppNotificationItem(
          id: 'ord_ORD-261221-TEST_2',
          title: 'Pesanan #ORD-261221-TEST',
          body: 'Status berubah: Diantar Kurir → Dibatalkan',
          createdAt: nowIso,
          type: 'order',
          refCode: 'ORD-261221-TEST',
        ),
      );
      expect(vm.notifications.length, 1);

      // 3. Promo notification + auto-read by ref & by type
      await vm.recordIncomingNotification(
        AppNotificationItem(
          id: 'fcm_promo_1',
          title: 'Promo Durian!',
          body: 'Diskon 30% hari ini',
          createdAt: nowIso,
          type: 'promo',
        ),
      );
      expect(vm.unreadNotificationCount, 2);

      await vm.markNotificationsReadByRef('#ORD-261221-TEST');
      expect(vm.unreadNotificationCount, 1);

      await vm.markNotificationsReadByType('promo');
      expect(vm.unreadNotificationCount, 0);
    });

    test('v2.5.1+19 naturalAmbient provides distinct warm fruit accents', () {
      final accents = NfCategoryMood.naturalAmbient.map((m) => m.accent).toSet();
      expect(accents.length, greaterThanOrEqualTo(5));
    });

    test('v2.6.1 partial cart item selection calculates subtotal & preserves unchecked items', () async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();
      final p1 = vm.allProducts[0];
      final p2 = vm.allProducts[1];
      await vm.quickAdd(p1);
      await vm.quickAdd(p2);

      expect(vm.allCartSelected, isTrue);
      expect(vm.selectedCartItemCount, 2);
      expect(vm.selectedCartSubtotal, vm.cartSubtotal);

      vm.toggleCartItemSelected(p2.id);
      expect(vm.allCartSelected, isFalse);
      expect(vm.selectedCartItemCount, 1);
      expect(vm.isCartItemSelected(p1.id), isTrue);
      expect(vm.isCartItemSelected(p2.id), isFalse);
      expect(vm.selectedCartSubtotal, vm.findInCart(p1.id)!.subtotal);

      vm.toggleSelectAllCart(true);
      expect(vm.allCartSelected, isTrue);
      expect(vm.selectedCartItemCount, 2);
    });

    testWidgets('v2.6.1 animation widgets (NfRollingPrice, NfPinOtpBoxes, NfStrokeCheckmark, NfSpringCheckbox) render cleanly', (tester) async {
      final pinCtrl = TextEditingController(text: '123');
      final boxCtrl = NfPinBoxController();
      addTearDown(pinCtrl.dispose);
      addTearDown(boxCtrl.dispose);
      var checked = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                const NfRollingPrice(amount: 45000),
                const NfRollingText(text: '3 item'),
                NfPinOtpBoxes(controller: pinCtrl, boxController: boxCtrl),
                const NfStrokeCheckmark(size: 48, filledBadge: true),
                NfSpringCheckbox(value: checked, onChanged: () => checked = !checked),
              ],
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      boxCtrl.triggerErrorShake(clearAfter: false);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 1500));
    });

    test('v2.6.2 AppUpdateService.parseRelease detects newer versionCode & force flag', () {
      final newer = AppUpdateService.parseRelease(
        {
          'versionCode': 20000004,
          'versionName': '2.6.3',
          'apkUrl': 'https://example.com/NutriFresh.apk',
          'notes': 'Perbaikan terbaru',
          'force': true,
        },
        localVersionName: '2.6.2',
        localVersionCode: 20000003,
      );
      expect(newer.hasUpdate, isTrue);
      expect(newer.force, isTrue);
      expect(newer.displayLocalVersion, 'v2.6.2');
      expect(newer.displayRemoteVersion, 'v2.6.3');

      final same = AppUpdateService.parseRelease(
        {
          'versionCode': 20000003,
          'versionName': '2.6.2',
          'apkUrl': 'https://example.com/NutriFresh.apk',
        },
        localVersionName: '2.6.2',
        localVersionCode: 20000003,
      );
      expect(same.hasUpdate, isFalse);
    });

    testWidgets('v2.6.2 NfStoreInfoCard & NfUpdateDialog render cleanly', (tester) async {
      final vm = ShopViewModel(
        repository: ShopRepository(
          catalogService: _FakeCatalogService(),
          storage: _FakeStorage(),
        ),
      );
      await vm.initialize();

      const info = AppUpdateInfo(
        localVersionName: '2.6.1',
        localVersionCode: 20000002,
        remoteVersionName: '2.6.2',
        remoteVersionCode: 20000003,
        apkUrl: 'https://example.com/NutriFresh.apk',
        fallbackWebUrl: 'https://nutrifresh.my.id/download',
        notes: 'Update langsung di dalam aplikasi!',
        force: false,
        hasUpdate: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NfTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  NfStoreInfoCard(shopVm: vm),
                  const SizedBox(height: 12),
                  const NfUpdateDialog(info: info),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('NutriFresh'), findsOneWidget);
      expect(find.text('Versi Baru NutriFresh Siap!'), findsOneWidget);
      expect(find.text('Perbarui Sekarang'), findsOneWidget);
      expect(find.text('Nanti Saja'), findsOneWidget);
    });

    test('v2.6.3 SessionStorageService monthly Google Maps quota cap enforces free limit', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = SessionStorageService();
      expect(await storage.readGoogleMapsUsedThisMonth(), 0);
      expect(await storage.canUseGoogleMapsThisMonth(cap: 2), isTrue);
      expect(await storage.recordGoogleMapsLoad(), 1);
      expect(await storage.canUseGoogleMapsThisMonth(cap: 2), isTrue);
      expect(await storage.recordGoogleMapsLoad(), 2);
      expect(await storage.canUseGoogleMapsThisMonth(cap: 2), isFalse);
    });

    test('v2.6.6 CilacapPlacesDirectory finds offices, hospitals & banks in 0 ms', () {
      final rsud = CilacapPlacesDirectory.search('rsud');
      expect(rsud, isNotEmpty);
      expect(rsud.first.place.name, contains('RSUD'));

      final pemkab = CilacapPlacesDirectory.search('kantor bupati');
      expect(pemkab, isNotEmpty);
      expect(pemkab.first.place.name, contains('Bupati'));

      final pertamina = CilacapPlacesDirectory.search('pertamina kilang');
      expect(pertamina, isNotEmpty);
      expect(pertamina.first.place.name, contains('Pertamina'));

      final pnc = CilacapPlacesDirectory.search('pnc');
      expect(pnc, isNotEmpty);
      expect(pnc.first.place.name, contains('Politeknik'));

      final bri = CilacapPlacesDirectory.search('bank bri');
      expect(bri, isNotEmpty);
      expect(bri.first.place.name, contains('BRI'));
    });

    test('v2.6.6 MapLinkResolver parses !3d/!4d, @lat,lng, ?q= and raw coords', () {
      final pinUrl = MapLinkResolver.parseGoogleMapsUrl(
        'https://www.google.com/maps/place/RSUD+Cilacap/@-7.7100,109.0100,16z/data=!3m1!4b1!4m6!3m5!1s0x0!8m2!3d-7.71732!4d109.015834',
      );
      expect(pinUrl.hasCoords, isTrue);
      expect(pinUrl.lat, closeTo(-7.71732, 0.0001));
      expect(pinUrl.lng, closeTo(109.015834, 0.0001));
      expect(pinUrl.placeName, 'RSUD Cilacap');

      final waWrap = MapLinkResolver.parseGoogleMapsUrl(
        'Kirim ke sini kak: https://maps.google.com/?q=-7.725886,109.009527 terima kasih',
      );
      expect(waWrap.hasCoords, isTrue);
      expect(waWrap.lat, closeTo(-7.725886, 0.0001));

      final rawCoords = MapLinkResolver.parseGoogleMapsUrl('-7.705366, 109.014959');
      expect(rawCoords.hasCoords, isTrue);
      expect(rawCoords.lng, closeTo(109.014959, 0.0001));

      expect(
        MapLinkResolver.looksLikeMapLinkOrCoords('https://maps.app.goo.gl/AbCdEf123'),
        isTrue,
      );
      expect(
        MapLinkResolver.looksLikeMapLinkOrCoords('Jl. Gatot Subroto Cilacap'),
        isFalse,
      );

      final sTt = StoreSettings.fromMap({'tomtomApiKey': 'tt-demo-key'});
      expect(sTt.tomtomApiKey, 'tt-demo-key');
    });
  });

  group('NfImageCompressor — Auto-Compress Foto Pelanggan (iPhone/Android/Web)', () {
    test('kompresi foto besar ke JPEG <= 200 KB & <= 960 px', () async {
      final big = img.Image(width: 1600, height: 1200);
      for (var y = 0; y < big.height; y += 3) {
        for (var x = 0; x < big.width; x += 3) {
          big.setPixelRgb(x, y, (x * 11) % 256, (y * 5) % 256, 120);
        }
      }
      final rawPng = Uint8List.fromList(img.encodePng(big));
      final jpg = await NfImageCompressor.compressToJpeg(
        rawPng,
        maxDimension: 960,
        maxBytes: 200 * 1024,
      );
      expect(jpg.length, lessThanOrEqualTo(200 * 1024));
      expect(jpg[0], 0xFF);
      expect(jpg[1], 0xD8);
      final outImg = img.decodeJpg(jpg);
      expect(outImg, isNotNull);
      expect(outImg!.width, lessThanOrEqualTo(960));
    });
  });

  group('v2.6.13 — Strict Indo Phone Filter & Reverse WA Verification', () {
    test('SupabaseAuthService.isValidIndoPhone accepts real numbers and rejects fake patterns', () {
      expect(SupabaseAuthService.normalizeIndoPhone('0813-3808-2277'), '6281338082277');
      expect(SupabaseAuthService.isValidIndoPhone('081338082277'), isTrue);
      expect(SupabaseAuthService.isValidIndoPhone('6289508011241'), isTrue);
      expect(SupabaseAuthService.isValidIndoPhone('081234567890'), isFalse);
      expect(SupabaseAuthService.isValidIndoPhone('08111111111'), isFalse);
      expect(SupabaseAuthService.isValidIndoPhone('08000000000'), isFalse);
      expect(SupabaseAuthService.isValidIndoPhone('0215551234'), isFalse);
      expect(SupabaseAuthService.isValidIndoPhone('12345'), isFalse);
    });
  });

  group('v2.6.16 — Smart Pre-Permission & Anti-Spam Cooldown', () {
    test('NfPermissionHelper enforces 3-day cooldown, max 3 auto prompts & contextual override', () {
      const dayMs = 24 * 60 * 60 * 1000;
      const base = 1700000000000;
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: true,
          dismissCount: 0,
          lastDismissMs: 0,
          nowMs: base,
        ),
        isFalse,
      );
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 0,
          lastDismissMs: 0,
          nowMs: base,
        ),
        isTrue,
      );
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: base,
          nowMs: base + dayMs * 2,
        ),
        isFalse,
      );
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 1,
          lastDismissMs: base,
          nowMs: base + dayMs * 3,
        ),
        isTrue,
      );
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 3,
          lastDismissMs: base,
          nowMs: base + dayMs * 10,
        ),
        isFalse,
      );
      expect(
        NfPermissionHelper.shouldShowAutoNotificationPrompt(
          isGranted: false,
          dismissCount: 3,
          lastDismissMs: base,
          nowMs: base + dayMs,
          contextual: true,
        ),
        isTrue,
      );
      expect(AppUpdateService.currentAppVersion, '2.6.17');
      expect(AppUpdateService.currentBuildNumber, 20000018);

      final st = StoreSettings.fromMap({
        'pointsEnabled': true,
        'pointsRpPerPoint': 1000,
        'pointsRedeemUnit': 50,
        'pointsRedeemRp': 1000,
      });
      expect(st.estimateEarnedPoints(150000), 150);
      expect(st.worthRpForPoints(150), 3000);
    });
  });
}
