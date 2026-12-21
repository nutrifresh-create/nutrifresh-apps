import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/motion/nf_motion.dart';
import 'core/theme/nutrifresh_theme.dart';
import 'data/repositories/member_repository.dart';
import 'data/repositories/shop_repository.dart';
import 'data/services/catalog_service.dart';
import 'data/services/session_storage_service.dart';
import 'data/services/supabase_auth_service.dart';
import 'ui/features/auth/view_models/auth_view_model.dart';
import 'ui/features/auth/views/auth_shell_view.dart';
import 'ui/features/catalog/view_models/shop_view_model.dart';
import 'ui/features/catalog/views/shop_shell_view.dart';
import 'ui/features/splash/views/splash_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge penuh agar gelombang & kaca menyatu sampai status bar / gesture bar.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );

  final storage = SessionStorageService();
  final authService = SupabaseAuthService();
  final catalogService = CatalogService();
  final repository = MemberRepository(
    authService: authService,
    storage: storage,
  );
  final shopRepository = ShopRepository(
    catalogService: catalogService,
    storage: storage,
  );
  final authViewModel = AuthViewModel(repository: repository);
  final shopViewModel = ShopViewModel(repository: shopRepository);

  final savedTheme = await repository.readThemeMode();
  // Default tema utama adalah Natural (Light) agar konsisten dengan identitas NutriFresh.
  final initialTheme = savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;
  NfMotion.reducedMotion = await storage.readReducedMotion();
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness:
          initialTheme == ThemeMode.dark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness:
          initialTheme == ThemeMode.dark ? Brightness.light : Brightness.dark,
    ),
  );

  runApp(
    NutriFreshApp(
      repository: repository,
      authViewModel: authViewModel,
      shopViewModel: shopViewModel,
      initialThemeMode: initialTheme,
    ),
  );
}

class NutriFreshApp extends StatefulWidget {
  const NutriFreshApp({
    super.key,
    required this.repository,
    required this.authViewModel,
    required this.shopViewModel,
    required this.initialThemeMode,
  });

  final MemberRepository repository;
  final AuthViewModel authViewModel;
  final ShopViewModel shopViewModel;
  final ThemeMode initialThemeMode;

  @override
  State<NutriFreshApp> createState() => _NutriFreshAppState();
}

class _NutriFreshAppState extends State<NutriFreshApp> {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  late ThemeMode _themeMode = widget.initialThemeMode;

  void _toggleTheme() {
    final sysDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final currentlyDark = _themeMode == ThemeMode.dark ||
        (_themeMode == ThemeMode.system && sysDark);
    final nextMode = currentlyDark ? ThemeMode.light : ThemeMode.dark;
    setState(() {
      _themeMode = nextMode;
    });
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness:
            nextMode == ThemeMode.dark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness:
            nextMode == ThemeMode.dark ? Brightness.light : Brightness.dark,
      ),
    );
    widget.repository
        .saveThemeMode(_themeMode == ThemeMode.dark ? 'dark' : 'light');
  }

  void _openHome() {
    _navKey.currentState?.pushAndRemoveUntil(
      NfMotion.glideRoute<void>(
        ShopShellView(
          authViewModel: widget.authViewModel,
          shopViewModel: widget.shopViewModel,
          onLogoutToAuth: _openAuth,
          onToggleTheme: _toggleTheme,
        ),
      ),
      (_) => false,
    );
  }

  void _openAuth() {
    _navKey.currentState?.pushAndRemoveUntil(
      NfMotion.glideRoute<void>(
        AuthShellView(
          viewModel: widget.authViewModel,
          onAuthenticated: _openHome,
          onToggleTheme: _toggleTheme,
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NutriFresh',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navKey,
      theme: NfTheme.light(),
      darkTheme: NfTheme.dark(),
      themeMode: _themeMode,
      builder: (context, child) {
        if (!kIsWeb || child == null) return child ?? const SizedBox.shrink();
        return LayoutBuilder(
          builder: (ctx, constraints) {
            // Di iPhone / Android / tablet sempit tampil 100% penuh edge-to-edge.
            if (constraints.maxWidth <= 560) return child;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return ColoredBox(
              color: isDark ? const Color(0xFF060D0A) : const Color(0xFFE7EFEA),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.55 : 0.14,
                        ),
                        blurRadius: 38,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: child,
                ),
              ),
            );
          },
        );
      },
      home: SplashView(
        authViewModel: widget.authViewModel,
        onFinished: () async {
          if (kIsWeb && !widget.authViewModel.isAuthenticatedOrGuest) {
            final qp = Uri.base.queryParameters;
            final hasDeepLink = qp.containsKey('cat') ||
                qp.containsKey('order') ||
                qp.containsKey('resi') ||
                qp.containsKey('member') ||
                Uri.base.fragment == 'parsel';
            if (hasDeepLink) {
              await widget.authViewModel.continueAsGuest();
            }
          }
          if (!mounted) return;
          if (widget.authViewModel.isAuthenticatedOrGuest) {
            _openHome();
          } else {
            _openAuth();
          }
        },
      ),
    );
  }
}
