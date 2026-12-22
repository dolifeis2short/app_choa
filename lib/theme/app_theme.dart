import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Unified Choa Material 3 design tokens across Home / Stock / Fin / Doc / Work / Me,
/// plus semantic status colors and Korean stock market conventions (red = up, blue = down).
class ChoaColors {
  const ChoaColors._();

  // Bright, vibrant Material 3 brand blue (Google Material Blue / Royal Blue)
  static const Color primary = Color(0xFF1A73E8);
  static const Color primaryDark = Color(0xFF60A5FA);
  static const Color primaryTextDark = Color(0xFF93C5FD);

  // Market & semantic colors
  static const Color priceUp = Color(0xFFEF4444);
  static const Color priceDown = Color(0xFF2563EB);
  static const Color priceFlatLight = Color(0xFF64748B);
  static const Color priceFlatDark = Color(0xFF94A3B8);

  static const Color starActive = Color(0xFFF59E0B);
  static const Color liveGreen = Color(0xFF10B981);

  static Color accent(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? primaryTextDark
          : primary;

  static Color accentBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF2563EB)
          : primary;

  static Color success(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF4ADE80)
      : const Color(0xFF16A34A);

  static Color warning(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFFFBBF24)
      : const Color(0xFFD97706);

  static Color danger(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFFF87171)
      : const Color(0xFFDC2626);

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
        return isDark ? const Color(0xFF243044) : const Color(0xFFEFF4FB);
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

/// Shared Material 3 spacing & corner radius tokens across all Choa service tabs.
class ChoaLayout {
  const ChoaLayout._();

  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(14, 12, 14, 24);
  static const EdgeInsets cardPadding = EdgeInsets.all(15);
  static const double cardRadius = 16;
  static const double innerRadius = 12;
  static const double sectionGap = 12;
  static const double itemGap = 8;
}

/// Pure Material 3 (Material You) Light & Dark themes for app_choa.
/// Uses an airy blue-tinted white canvas + pure white cards in Light mode,
/// and a crisp lifted navy-slate surface ramp in Dark mode.
class AppTheme {
  const AppTheme._();

  static TextTheme _scaledTextTheme(TextTheme base, Color onSurface) {
    return base.copyWith(
      headlineMedium: base.headlineMedium?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: onSurface,
      ),
      headlineSmall: base.headlineSmall?.copyWith(
        fontSize: 21,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        color: onSurface,
      ),
      titleLarge: base.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
        color: onSurface,
      ),
      titleMedium: base.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.15,
        color: onSurface,
      ),
      titleSmall: base.titleSmall?.copyWith(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: onSurface,
      ),
      bodyLarge: base.bodyLarge?.copyWith(
        fontSize: 15,
        height: 1.48,
        color: onSurface,
      ),
      bodyMedium: base.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.45,
        color: onSurface,
      ),
      bodySmall: base.bodySmall?.copyWith(
        fontSize: 13,
        height: 1.4,
        color: onSurface,
      ),
      labelLarge: base.labelLarge?.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
      labelMedium: base.labelMedium?.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
      labelSmall: base.labelSmall?.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  static ThemeData light() {
    // Bright, crisp Material 3 sky-white canvas + pure white elevated cards
    const scaffoldBg = Color(0xFFF5F8FF);
    const cardBg = Color(0xFFFFFFFF);
    const navBg = Color(0xFFFFFFFF);
    const containerBg = Color(0xFFEFF4FC);
    const containerHigh = Color(0xFFE6EFFC);
    const containerHighest = Color(0xFFDCE7F9);
    const onSurface = Color(0xFF111827);
    const onSurfaceVariant = Color(0xFF475569);
    const borderCol = Color(0xFFDCE5F4);
    const outlineCol = Color(0xFFB6C7E2);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: ChoaColors.primary,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFD6E7FF),
      onPrimaryContainer: const Color(0xFF0B3B8C),
      secondary: const Color(0xFF2563EB),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFE8F1FF),
      onSecondaryContainer: const Color(0xFF173A7A),
      tertiary: const Color(0xFF0EA5E9),
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFE0F2FE),
      onTertiaryContainer: const Color(0xFF075985),
      surface: scaffoldBg,
      surfaceContainerLowest: cardBg,
      surfaceContainerLow: cardBg,
      surfaceContainer: containerBg,
      surfaceContainerHigh: containerHigh,
      surfaceContainerHighest: containerHighest,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      outline: outlineCol,
      outlineVariant: borderCol,
      error: const Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: const Color(0xFFFEE2E2),
      onErrorContainer: const Color(0xFF991B1B),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: scaffoldBg,
      cardBg: cardBg,
      navBg: navBg,
      inputFill: containerBg,
      borderColor: borderCol,
      buttonBg: ChoaColors.primary,
      navActive: ChoaColors.primary,
      overlayStyle: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
    );
  }

  static ThemeData dark() {
    // Clean, legible Material 3 navy-slate surface ramp (brighter and clearer than pitch-black)
    const scaffoldBg = Color(0xFF0E1420);
    const cardBg = Color(0xFF172030);
    const navBg = Color(0xFF131B29);
    const containerBg = Color(0xFF1D283A);
    const containerHigh = Color(0xFF243146);
    const containerHighest = Color(0xFF2C3B54);
    const onSurface = Color(0xFFF1F5F9);
    const onSurfaceVariant = Color(0xFF9FB0C8);
    const borderCol = Color(0xFF28364D);
    const outlineCol = Color(0xFF3E5270);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primaryDark,
      brightness: Brightness.dark,
    ).copyWith(
      primary: ChoaColors.primaryDark,
      onPrimary: const Color(0xFF071526),
      primaryContainer: const Color(0xFF1D3B66),
      onPrimaryContainer: const Color(0xFFD6E9FF),
      secondary: const Color(0xFF93C5FD),
      onSecondary: const Color(0xFF0A192F),
      secondaryContainer: const Color(0xFF1E2D45),
      onSecondaryContainer: const Color(0xFFE2EEFF),
      tertiary: const Color(0xFF38BDF8),
      onTertiary: const Color(0xFF082032),
      tertiaryContainer: const Color(0xFF0F354D),
      onTertiaryContainer: const Color(0xFFBAE6FD),
      surface: scaffoldBg,
      surfaceContainerLowest: const Color(0xFF0B111C),
      surfaceContainerLow: cardBg,
      surfaceContainer: containerBg,
      surfaceContainerHigh: containerHigh,
      surfaceContainerHighest: containerHighest,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      outline: outlineCol,
      outlineVariant: borderCol,
      error: const Color(0xFFF87171),
      onError: const Color(0xFF2A0909),
      errorContainer: const Color(0xFF4C181E),
      onErrorContainer: const Color(0xFFFECACA),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: scaffoldBg,
      cardBg: cardBg,
      navBg: navBg,
      inputFill: containerBg,
      borderColor: borderCol,
      buttonBg: const Color(0xFF2563EB),
      navActive: ChoaColors.primaryDark,
      overlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBg,
    required Color cardBg,
    required Color navBg,
    required Color inputFill,
    required Color borderColor,
    required Color buttonBg,
    required Color navActive,
    required SystemUiOverlayStyle overlayStyle,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
    );
    final textTheme = _scaledTextTheme(base.textTheme, colorScheme.onSurface);

    return base.copyWith(
      textTheme: textTheme,
      scaffoldBackgroundColor: scaffoldBg,
      canvasColor: cardBg,
      iconTheme: IconThemeData(color: colorScheme.onSurface, size: 22),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cardBg,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 1,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
        centerTitle: false,
        systemOverlayStyle: overlayStyle,
        iconTheme: IconThemeData(color: colorScheme.onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 0 : 1,
        shadowColor: const Color(0xFF1A73E8).withValues(alpha: 0.08),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ChoaLayout.cardRadius),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        modalBackgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: colorScheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor, width: 1),
        ),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? colorScheme.surfaceContainerHigh : cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor, width: 1),
        ),
        textStyle: textTheme.bodyMedium,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(
            isDark ? colorScheme.surfaceContainerHigh : cardBg,
          ),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: isDark ? inputFill : cardBg,
        selectedColor: colorScheme.primaryContainer,
        secondarySelectedColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        side: BorderSide(color: borderColor, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: colorScheme.onPrimaryContainer,
        ),
        checkmarkColor: colorScheme.onPrimaryContainer,
        iconTheme: IconThemeData(size: 16, color: colorScheme.onSurfaceVariant),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colorScheme.primaryContainer;
            }
            return cardBg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colorScheme.onPrimaryContainer;
            }
            return colorScheme.onSurfaceVariant;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: borderColor, width: 1)),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return colorScheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return buttonBg;
          return colorScheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStatePropertyAll(borderColor),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? colorScheme.surfaceContainerHighest
            : const Color(0xFF1E293B),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: colorScheme.primaryContainer,
        indicatorShape: const StadiumBorder(),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? navActive : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonBg,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: borderColor, width: 1.1),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: navActive,
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: TextStyle(fontSize: 13.5, color: colorScheme.onSurfaceVariant),
        labelStyle: TextStyle(fontSize: 13.5, color: colorScheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          borderSide: BorderSide(color: navActive, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }
}
