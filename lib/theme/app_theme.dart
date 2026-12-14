import 'package:material_ui/material_ui.dart';

/// Semantic fintech colors matching choa.info Korean stock market conventions
/// (red = up/profit, blue = down/loss).
class ChoaColors {
  const ChoaColors._();

  static const Color primary = Color(0xFF2563EB);
  static const Color primaryDark = Color(0xFF60A5FA);

  static const Color priceUp = Color(0xFFEF4444);
  static const Color priceDown = Color(0xFF3B82F6);
  static const Color priceFlatLight = Color(0xFF64748B);
  static const Color priceFlatDark = Color(0xFF94A3B8);

  static const Color starActive = Color(0xFFF59E0B);
  static const Color liveGreen = Color(0xFF10B981);

  static Color signColor(num? value, Brightness brightness) {
    if (value == null || value == 0) {
      return brightness == Brightness.dark ? priceFlatDark : priceFlatLight;
    }
    return value > 0 ? priceUp : priceDown;
  }

  static Color etfBadgeBg(String category, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    switch (category) {
      case '4x':
        return isDark ? const Color(0xFF581C87) : const Color(0xFFF3E8FF);
      case '3x':
        return isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2);
      case '2x':
        return isDark ? const Color(0xFF7C2D12) : const Color(0xFFFFEDD5);
      case '1x':
        return isDark ? const Color(0xFF14532D) : const Color(0xFFDCFCE7);
      case '-1x':
        return isDark ? const Color(0xFF164E63) : const Color(0xFFCFFAFE);
      case '-2x':
        return isDark ? const Color(0xFF1E3A8A) : const Color(0xFFDBEAFE);
      case '-3x':
        return isDark ? const Color(0xFF312E81) : const Color(0xFFE0E7FF);
      default:
        return isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    }
  }

  static Color etfBadgeFg(String category, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    switch (category) {
      case '4x':
        return isDark ? const Color(0xFFD8B4FE) : const Color(0xFF7E22CE);
      case '3x':
        return isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
      case '2x':
        return isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C);
      case '1x':
        return isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D);
      case '-1x':
        return isDark ? const Color(0xFF67E8F9) : const Color(0xFF0E7490);
      case '-2x':
        return isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
      case '-3x':
        return isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA);
      default:
        return isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    }
  }
}

/// Galaxy S24-optimized Material 3 light & dark themes.
class AppTheme {
  const AppTheme._();

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primary,
      brightness: Brightness.light,
      surface: const Color(0xFFF5F7FB),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF5F7FB),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: ChoaColors.primary.withValues(alpha: 0.12),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF1F5F9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: ChoaColors.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
    );
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primaryDark,
      brightness: Brightness.dark,
      surface: const Color(0xFF0B0F17),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0B0F17),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B0F17),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF141B27),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF222D40), width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF111824),
        surfaceTintColor: Colors.transparent,
        indicatorColor: ChoaColors.primaryDark.withValues(alpha: 0.18),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1A2333),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: ChoaColors.primaryDark,
            width: 1.5,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
    );
  }
}
