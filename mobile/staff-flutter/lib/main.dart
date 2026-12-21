import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/staff_config.dart';
import 'core/motion/nf_motion.dart';
import 'core/theme/nutrifresh_theme.dart';
import 'data/services/staff_storage_service.dart';
import 'data/services/staff_supabase_service.dart';
import 'ui/features/auth/views/staff_auth_view.dart';
import 'ui/features/shell/view_models/staff_view_model.dart';
import 'ui/features/shell/views/staff_shell_view.dart';
import 'ui/features/splash/views/staff_splash_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await Supabase.initialize(
    url: StaffConfig.supabaseUrl,
    anonKey: StaffConfig.supabaseAnonKey,
  );

  final storage = StaffStorageService();
  final service = StaffSupabaseService();
  final vm = StaffViewModel(service: service, storage: storage);

  final savedTheme = await storage.readThemeMode();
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
    NutriFreshStaffApp(
      vm: vm,
      storage: storage,
      initialThemeMode: initialTheme,
    ),
  );
}

class NutriFreshStaffApp extends StatefulWidget {
  const NutriFreshStaffApp({
    super.key,
    required this.vm,
    required this.storage,
    required this.initialThemeMode,
  });

  final StaffViewModel vm;
  final StaffStorageService storage;
  final ThemeMode initialThemeMode;

  @override
  State<NutriFreshStaffApp> createState() => _NutriFreshStaffAppState();
}

class _NutriFreshStaffAppState extends State<NutriFreshStaffApp> {
  final _navKey = GlobalKey<NavigatorState>();
  late ThemeMode _themeMode = widget.initialThemeMode;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    // Tangani callback OAuth Google browser fallback secara otomatis
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      if (data.event == AuthChangeEvent.signedIn && !widget.vm.isAuthenticated) {
        final ok = await widget.vm.completeOAuthCallbackIfReady();
        if (ok && mounted) _openHome();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  void _toggleTheme() {
    final next = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    setState(() => _themeMode = next);
    widget.storage.saveThemeMode(next == ThemeMode.dark ? 'dark' : 'natural');
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness:
            next == ThemeMode.dark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness:
            next == ThemeMode.dark ? Brightness.light : Brightness.dark,
      ),
    );
  }

  void _openHome() {
    _navKey.currentState?.pushAndRemoveUntil(
      NfMotion.glideRoute<void>(
        StaffShellView(
          vm: widget.vm,
          onLogout: () async {
            await widget.vm.logout();
            if (mounted) _openAuth();
          },
          onToggleTheme: _toggleTheme,
        ),
      ),
      (_) => false,
    );
  }

  void _openAuth() {
    _navKey.currentState?.pushAndRemoveUntil(
      NfMotion.glideRoute<void>(
        StaffAuthView(
          vm: widget.vm,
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
      title: 'NutriFresh Staff',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navKey,
      theme: NfTheme.light(),
      darkTheme: NfTheme.dark(),
      themeMode: _themeMode,
      builder: (context, child) {
        if (!kIsWeb || child == null) return child ?? const SizedBox.shrink();
        return LayoutBuilder(
          builder: (ctx, c) {
            if (c.maxWidth <= 560) return child;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return ColoredBox(
              color: isDark ? const Color(0xFF060E0D) : const Color(0xFFE5EFEA),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
                        blurRadius: 36,
                        offset: const Offset(0, 12),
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
      home: StaffSplashView(
        vm: widget.vm,
        onFinished: () {
          if (widget.vm.isAuthenticated) {
            _openHome();
          } else {
            _openAuth();
          }
        },
      ),
    );
  }
}
