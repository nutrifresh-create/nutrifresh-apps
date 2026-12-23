import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/pos_config.dart';
import 'core/motion/nf_motion.dart';
import 'core/theme/nutrifresh_theme.dart';
import 'data/services/pos_storage_service.dart';
import 'ui/features/auth/views/pos_auth_view.dart';
import 'ui/features/shell/view_models/pos_view_model.dart';
import 'ui/features/shell/views/pos_shell_view.dart';
import 'ui/features/splash/views/pos_splash_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      await Firebase.initializeApp();
    } catch (_) {}
  }

  await Supabase.initialize(
    url: PosConfig.supabaseUrl,
    anonKey: PosConfig.supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
    ),
  );

  runApp(const NutriFreshPosApp());
}

class NutriFreshPosApp extends StatefulWidget {
  const NutriFreshPosApp({super.key});

  @override
  State<NutriFreshPosApp> createState() => _NutriFreshPosAppState();
}

class _NutriFreshPosAppState extends State<NutriFreshPosApp> {
  final PosViewModel _vm = PosViewModel();
  final _storage = PosStorageService.instance;
  bool _darkMode = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final dark = await _storage.loadDarkMode();
    final red = await _storage.loadReducedMotion();
    NfMotion.reducedMotion = red;
    if (mounted) setState(() => _darkMode = dark);
    await _vm.bootstrap();
  }

  Future<void> _toggleTheme() async {
    final next = !_darkMode;
    setState(() => _darkMode = next);
    await _storage.saveDarkMode(next);
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NutriFresh POS',
      debugShowCheckedModeBanner: false,
      theme: NfTheme.light(),
      darkTheme: NfTheme.dark(),
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      home: AnimatedBuilder(
        animation: _vm,
        builder: (context, _) {
          if (_vm.initializing) {
            return const PosSplashView();
          }
          if (!_vm.isAuthenticated) {
            return PosAuthView(
              vm: _vm,
              onAuthenticated: () => setState(() {}),
            );
          }
          return PosShellView(
            vm: _vm,
            onToggleTheme: _toggleTheme,
            onLogout: () async {
              await _vm.logout();
            },
          );
        },
      ),
    );
  }
}
