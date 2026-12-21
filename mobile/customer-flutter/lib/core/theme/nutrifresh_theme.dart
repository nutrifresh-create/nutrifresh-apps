import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palet mood kategori agar warna header & dock ikut berubah lembut seperti aplikasi Alan.
class NfCategoryMood {
  const NfCategoryMood({
    required this.key,
    required this.label,
    required this.icon,
    required this.accent,
    required this.lightBg,
    required this.darkBg,
  });

  final String key;
  final String label;
  final IconData icon;
  final Color accent;
  final Color lightBg;
  final Color darkBg;

  static const NfCategoryMood all = NfCategoryMood(
    key: 'all',
    label: 'Semua',
    icon: Icons.grid_view_rounded,
    accent: Color(0xFF1B4332),
    lightBg: Color(0xFFEAF4EC),
    darkBg: Color(0xFF0D1D16),
  );

  static const NfCategoryMood promo = NfCategoryMood(
    key: 'promo',
    label: 'Obral',
    icon: Icons.local_offer_rounded,
    accent: Color(0xFFB4322B),
    lightBg: Color(0xFFFDF0ED),
    darkBg: Color(0xFF211010),
  );

  static const NfCategoryMood lokal = NfCategoryMood(
    key: 'lokal',
    label: 'Lokal',
    icon: Icons.eco_rounded,
    accent: Color(0xFF2D6A4F),
    lightBg: Color(0xFFE8F5ED),
    darkBg: Color(0xFF0C1E17),
  );

  static const NfCategoryMood impor = NfCategoryMood(
    key: 'impor',
    label: 'Impor',
    icon: Icons.public_rounded,
    accent: Color(0xFF5B3A7D),
    lightBg: Color(0xFFF3EEFA),
    darkBg: Color(0xFF181123),
  );

  static const NfCategoryMood jus = NfCategoryMood(
    key: 'jus',
    label: 'Jus Segar',
    icon: Icons.local_drink_rounded,
    accent: Color(0xFFC2640E),
    lightBg: Color(0xFFFFF4E8),
    darkBg: Color(0xFF21160B),
  );

  static const NfCategoryMood durian = NfCategoryMood(
    key: 'durian',
    label: 'Durian',
    icon: Icons.workspace_premium_rounded,
    accent: Color(0xFFB45309),
    lightBg: Color(0xFFFEF6E7),
    darkBg: Color(0xFF211709),
  );

  static const NfCategoryMood potong = NfCategoryMood(
    key: 'potong',
    label: 'Potong',
    icon: Icons.restaurant_rounded,
    accent: Color(0xFF0F766E),
    lightBg: Color(0xFFE9F7F5),
    darkBg: Color(0xFF0A1F1D),
  );

  static const NfCategoryMood parsel = NfCategoryMood(
    key: 'parsel',
    label: 'Parsel',
    icon: Icons.card_giftcard_rounded,
    accent: Color(0xFF255F6E),
    lightBg: Color(0xFFEAF5F8),
    darkBg: Color(0xFF0D1C21),
  );

  static const List<NfCategoryMood> list = [
    all,
    promo,
    durian,
    lokal,
    impor,
    jus,
    potong,
    parsel,
  ];

  /// Variasi lembut bernuansa Natural botanical saat di tab "Semua"
  /// (tanpa melompat ke biru/ungu mencolok yang mengubah karakter alami NutriFresh).
  static const List<NfCategoryMood> naturalAmbient = [
    all,
    lokal,
    NfCategoryMood(
      key: 'natural_sage',
      label: 'Segar',
      icon: Icons.eco_rounded,
      accent: Color(0xFF235D43),
      lightBg: Color(0xFFECF6EE),
      darkBg: Color(0xFF0D1E16),
    ),
    NfCategoryMood(
      key: 'natural_leaf',
      label: 'Daun',
      icon: Icons.spa_rounded,
      accent: Color(0xFF2F6F4E),
      lightBg: Color(0xFFEEF7F0),
      darkBg: Color(0xFF0E2118),
    ),
  ];

  static List<NfCategoryMood> listForCatalog({required bool hasDurian}) =>
      hasDurian
          ? list
          : list.where((m) => m.key != 'durian').toList(growable: false);

  static NfCategoryMood fromKey(String key) {
    for (final m in list) {
      if (m.key == key) return m;
    }
    return all;
  }
}

/// Token desain NutriFresh Botanical Modern (Light & Dark mode).
abstract final class NfColors {
  static const Color forest = Color(0xFF1B4332);
  static const Color pine = Color(0xFF2D6A4F);
  static const Color leaf = Color(0xFF40916C);
  static const Color sage = Color(0xFF52B788);
  static const Color mint = Color(0xFF95D5B2);
  static const Color limeMist = Color(0xFFD8F3DC);
  static const Color citrus = Color(0xFFB7E4C7);
  static const Color freshLime = Color(0xFF84CC16);

  // Netral Light
  static const Color ivory = Color(0xFFF6F8F5);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color inkLight = Color(0xFF102218);
  static const Color mutedLight = Color(0xFF5F7167);
  static const Color hairlineLight = Color(0xFFDDE5DF);

  // Netral Dark
  static const Color obsidian = Color(0xFF0A1410);
  static const Color surfaceDark = Color(0xFF12211B);
  static const Color elevatedDark = Color(0xFF192E25);
  static const Color inkDark = Color(0xFFF0F7F3);
  static const Color mutedDark = Color(0xFF95ABA0);
  static const Color hairlineDark = Color(0xFF243B31);

  // Semantik
  static const Color danger = Color(0xFFD64545);
  static const Color amber = Color(0xFFD97706);
}

abstract final class NfTheme {
  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: NfColors.ivory,
      colorScheme: const ColorScheme.light(
        primary: NfColors.forest,
        onPrimary: Colors.white,
        primaryContainer: NfColors.limeMist,
        onPrimaryContainer: NfColors.forest,
        secondary: NfColors.leaf,
        onSecondary: Colors.white,
        secondaryContainer: NfColors.citrus,
        onSecondaryContainer: NfColors.forest,
        surface: NfColors.surfaceLight,
        onSurface: NfColors.inkLight,
        onSurfaceVariant: NfColors.mutedLight,
        outline: NfColors.hairlineLight,
        error: NfColors.danger,
        onError: Colors.white,
      ),
    );
    return base.copyWith(
      textTheme: _buildTextTheme(base.textTheme, NfColors.inkLight),
      dividerTheme: const DividerThemeData(
        color: NfColors.hairlineLight,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: NfColors.inkLight,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: NfColors.forest,
        contentTextStyle: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: NfColors.obsidian,
      colorScheme: const ColorScheme.dark(
        primary: NfColors.mint,
        onPrimary: NfColors.obsidian,
        primaryContainer: NfColors.forest,
        onPrimaryContainer: NfColors.limeMist,
        secondary: NfColors.sage,
        onSecondary: NfColors.obsidian,
        surface: NfColors.surfaceDark,
        onSurface: NfColors.inkDark,
        onSurfaceVariant: NfColors.mutedDark,
        outline: NfColors.hairlineDark,
        error: Color(0xFFF07171),
        onError: NfColors.obsidian,
      ),
    );
    return base.copyWith(
      textTheme: _buildTextTheme(base.textTheme, NfColors.inkDark),
      dividerTheme: const DividerThemeData(
        color: NfColors.hairlineDark,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: NfColors.inkDark,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: NfColors.elevatedDark,
        contentTextStyle: GoogleFonts.plusJakartaSans(
          color: NfColors.inkDark,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: NfColors.hairlineDark),
        ),
      ),
    );
  }

  static TextTheme _buildTextTheme(TextTheme base, Color ink) {
    final t = GoogleFonts.plusJakartaSansTextTheme(base);
    return t.copyWith(
      displaySmall: t.displaySmall?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        height: 1.08,
      ),
      headlineMedium: t.headlineMedium?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.12,
      ),
      titleLarge: t.titleLarge?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: t.titleMedium?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      bodyLarge: t.bodyLarge?.copyWith(color: ink, fontWeight: FontWeight.w500),
      bodyMedium: t.bodyMedium?.copyWith(color: ink, fontWeight: FontWeight.w500),
      labelLarge: t.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.1,
      ),
    );
  }
}
