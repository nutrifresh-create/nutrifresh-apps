import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrifresh_customer/core/theme/nutrifresh_theme.dart';
import 'package:nutrifresh_customer/data/repositories/member_repository.dart';
import 'package:nutrifresh_customer/data/services/session_storage_service.dart';
import 'package:nutrifresh_customer/data/services/supabase_auth_service.dart';
import 'package:nutrifresh_customer/domain/models/member_account.dart';
import 'package:nutrifresh_customer/ui/features/auth/view_models/auth_view_model.dart';
import 'package:nutrifresh_customer/ui/features/auth/views/auth_shell_view.dart';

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
    int limit = 24,
  }) async {
    return const [];
  }
}

class _FakeStorage extends SessionStorageService {
  MemberAccount? _saved;
  bool _guest = false;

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

    test('CatalogProduct formats Gram price unit as Kg', () {
      final p = CatalogProduct.fromMap({
        'id': 'p1',
        'name': 'Durian Bawor',
        'category': 'Buah Lokal',
        'unit': 'Gram',
        'price': 120000,
        'stock': 1500,
        'img_url': 'https://example.com/d.jpg',
      });
      expect(p.displayPriceUnit, 'Kg');
      expect(p.price, 120000);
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

  testWidgets('AuthShellView switches smoothly between Masuk and Daftar', (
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

    await tester.ensureVisible(find.text('Daftar baru'));
    await tester.pump();
    final targetRect = tester.getRect(find.text('Daftar baru'));
    final clipRect = tester.getRect(find.byType(ClipPath).first);
    final scrollRect = tester.getRect(find.byType(SingleChildScrollView).first);
    final hit = tester.hitTestOnBinding(targetRect.center);
    // ignore: avoid_print
    print('DIAG target=$targetRect clip=$clipRect scroll=$scrollRect hit=${hit.path.take(6).map((e) => e.target.runtimeType).toList()}');
    await tester.tap(find.text('Daftar baru'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 850));

    expect(find.text('Mulai\nBelanja Segar'), findsOneWidget);
    expect(find.text('Buat Akun Member'), findsOneWidget);
  });
}
