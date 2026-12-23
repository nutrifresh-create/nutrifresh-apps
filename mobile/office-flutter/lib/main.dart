import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/office_config.dart';
import 'core/motion/nf_motion.dart';
import 'core/theme/nutrifresh_theme.dart';
import 'data/services/office_storage_service.dart';
import 'ui/features/auth/views/office_auth_view.dart';
import 'ui/features/shell/view_models/office_view_model.dart';
import 'ui/features/shell/views/office_shell_view.dart';
import 'ui/features/splash/views/office_splash_view.dart';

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
    url: OfficeConfig.supabaseUrl,
    anonKey: OfficeConfig.supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
    ),
  );

  runApp(const NutriFreshOfficeApp());
}

class NutriFreshOfficeApp extends StatefulWidget {
  const NutriFreshOfficeApp({super.key});

  @override
  State<NutriFreshOfficeApp> createState() => _NutriFreshOfficeAppState();
}

class _NutriFreshOfficeAppState extends State<NutriFreshOfficeApp> {
  final OfficeViewModel _vm = OfficeViewModel();
  final _storage = OfficeStorageService.instance;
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
      title: 'NutriFresh Office',
      debugShowCheckedModeBanner: false,
      theme: NfTheme.light(),
      darkTheme: NfTheme.dark(),
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      home: AnimatedBuilder(
        animation: _vm,
        builder: (context, _) {
          if (_vm.initializing) {
            return const OfficeSplashView();
          }
          if (!_vm.isAuthenticated) {
            return OfficeAuthView(vm: _vm);
          }
          return OfficeShellView(
            vm: _vm,
            darkMode: _darkMode,
            onToggleTheme: _toggleTheme,
            onLogout: _vm.logout,
          );
        },
      ),
    );
  }
}
