import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Token desain NutriFresh Botanical Modern (Light & Dark mode).
abstract final class NfColors {
  // Hijau botani modern — tenang, segar, tidak ramai.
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

  // Netral Dark (true rich botanical obsidian, bukan abu-abu pudar)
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
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: NfColors.inkLight,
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
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: NfColors.inkDark,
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
