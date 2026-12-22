import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Unified Choa design tokens aligned with Forui (Zinc + Choa Blue) across
/// Home / Stock / Fin / Doc / Work / Me, semantic status colors, and
/// Korean stock market conventions (red = up/profit, blue = down/loss).
class ChoaColors {
  const ChoaColors._();

  // Brand accent (unified across all tabs)
  static const Color primary = Color(0xFF2563EB);
  static const Color primaryDark = Color(0xFF3B82F6);
  static const Color primaryTextDark = Color(0xFF60A5FA);

  // Market & semantic colors
  static const Color priceUp = Color(0xFFEF4444);
  static const Color priceDown = Color(0xFF3B82F6);
  static const Color priceFlatLight = Color(0xFF71717A);
  static const Color priceFlatDark = Color(0xFFA1A1AA);

  static const Color starActive = Color(0xFFF59E0B);
  static const Color liveGreen = Color(0xFF10B981);

  static Color accent(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? primaryTextDark
          : primary;

  static Color accentBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? primaryDark : primary;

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
        return isDark ? const Color(0xFF27272A) : const Color(0xFFF4F4F5);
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
        return isDark ? const Color(0xFFD4D4D8) : const Color(0xFF52525B);
    }
  }
}

/// Shared Forui-aligned spacing & radius tokens across all Choa service tabs.
class ChoaLayout {
  const ChoaLayout._();

  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(14, 12, 14, 24);
  static const EdgeInsets cardPadding = EdgeInsets.all(14);
  static const double cardRadius = 12;
  static const double innerRadius = 9;
  static const double sectionGap = 12;
  static const double itemGap = 8;
}

/// Unified Forui (`FThemeData`) + Material 3 light & dark themes.
/// Both Forui widgets (`FHeader`, `FBottomNavigationBar`, `FCard`, `FButton`,
/// `FBadge`, `FAlert`, `FSwitch`) and Material widgets share the exact same
/// Zinc neutral canvas, crisp 1px borders, Choa Blue primary, and dark surface ramp.
class AppTheme {
  const AppTheme._();

  static FThemeData foruiLight() {
    final colors = FColors(
      brightness: Brightness.light,
      systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      barrier: const Color(0x5209090B),
      background: const Color(0xFFFAFAFA),
      foreground: const Color(0xFF09090B),
      primary: ChoaColors.primary,
      primaryForeground: Colors.white,
      secondary: const Color(0xFFF4F4F5),
      secondaryForeground: const Color(0xFF18181B),
      muted: const Color(0xFFF4F4F5),
      mutedForeground: const Color(0xFF71717A),
      destructive: const Color(0xFFDC2626),
      destructiveForeground: Colors.white,
      error: const Color(0xFFDC2626),
      errorForeground: Colors.white,
      card: const Color(0xFFFFFFFF),
      border: const Color(0xFFE4E4E7),
    );
    return FThemeData(
      touch: true,
      debugLabel: 'Choa Forui Light',
      colors: colors,
    );
  }

  static FThemeData foruiDark() {
    final colors = FColors(
      brightness: Brightness.dark,
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      barrier: const Color(0x7A000000),
      background: const Color(0xFF09090B),
      foreground: const Color(0xFFFAFAFA),
      primary: ChoaColors.primaryDark,
      primaryForeground: Colors.white,
      secondary: const Color(0xFF1C1C21),
      secondaryForeground: const Color(0xFFF4F4F5),
      muted: const Color(0xFF18181B),
      mutedForeground: const Color(0xFFA1A1AA),
      destructive: const Color(0xFFEF4444),
      destructiveForeground: Colors.white,
      error: const Color(0xFFF87171),
      errorForeground: const Color(0xFF1F0909),
      card: const Color(0xFF111114),
      border: const Color(0xFF27272A),
    );
    return FThemeData(
      touch: true,
      debugLabel: 'Choa Forui Dark',
      colors: colors,
    );
  }

  static TextTheme _scaledTextTheme(TextTheme base, Color onSurface) {
    return base.copyWith(
      headlineMedium: base.headlineMedium?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.4,
        color: onSurface,
      ),
      headlineSmall: base.headlineSmall?.copyWith(
        fontSize: 21,
        fontWeight: FontWeight.w900,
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
        fontWeight: FontWeight.w800,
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
    const scaffoldBg = Color(0xFFFAFAFA);
    const cardBg = Color(0xFFFFFFFF);
    const containerBg = Color(0xFFF4F4F5);
    const containerHigh = Color(0xFFECECEF);
    const containerHighest = Color(0xFFE4E4E7);
    const onSurface = Color(0xFF09090B);
    const onSurfaceVariant = Color(0xFF71717A);
    const borderCol = Color(0xFFE4E4E7);
    const outlineCol = Color(0xFFD4D4D8);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: ChoaColors.primary,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFDBEAFE),
      onPrimaryContainer: const Color(0xFF1E3A8A),
      secondary: const Color(0xFF3B82F6),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFF4F4F5),
      onSecondaryContainer: const Color(0xFF18181B),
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
      navBg: cardBg,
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
    const scaffoldBg = Color(0xFF09090B);
    const cardBg = Color(0xFF111114);
    const navBg = Color(0xFF09090B);
    const containerBg = Color(0xFF18181B);
    const containerHigh = Color(0xFF1F1F24);
    const containerHighest = Color(0xFF27272A);
    const onSurface = Color(0xFFFAFAFA);
    const onSurfaceVariant = Color(0xFFA1A1AA);
    const borderCol = Color(0xFF27272A);
    const outlineCol = Color(0xFF3F3F46);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: ChoaColors.primaryDark,
      brightness: Brightness.dark,
    ).copyWith(
      primary: ChoaColors.primaryTextDark,
      onPrimary: const Color(0xFF09090B),
      primaryContainer: const Color(0xFF172554),
      onPrimaryContainer: const Color(0xFFBFDBFE),
      secondary: ChoaColors.primaryTextDark,
      onSecondary: const Color(0xFF09090B),
      secondaryContainer: const Color(0xFF1C1C21),
      onSecondaryContainer: const Color(0xFFF4F4F5),
      surface: scaffoldBg,
      surfaceContainerLowest: const Color(0xFF09090B),
      surfaceContainerLow: cardBg,
      surfaceContainer: containerBg,
      surfaceContainerHigh: containerHigh,
      surfaceContainerHighest: containerHighest,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      outline: outlineCol,
      outlineVariant: borderCol,
      error: const Color(0xFFF87171),
      onError: const Color(0xFF1F0909),
      errorContainer: const Color(0xFF451419),
      onErrorContainer: const Color(0xFFFECACA),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: scaffoldBg,
      cardBg: cardBg,
      navBg: navBg,
      inputFill: containerBg,
      borderColor: borderCol,
      buttonBg: ChoaColors.primaryDark,
      navActive: ChoaColors.primaryTextDark,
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
      iconTheme: IconThemeData(color: colorScheme.onSurface, size: 21),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyle,
        iconTheme: IconThemeData(color: colorScheme.onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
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
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: borderColor, width: 1),
        ),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: 1),
        ),
        textStyle: textTheme.bodyMedium,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colorScheme.surfaceContainerHigh),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: inputFill,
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
        backgroundColor: isDark ? colorScheme.surfaceContainerHigh : const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: navActive.withValues(alpha: isDark ? 0.18 : 0.12),
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected ? navActive : colorScheme.onSurfaceVariant,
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ChoaLayout.innerRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: borderColor, width: 1),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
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
          borderSide: BorderSide(color: navActive, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      ),
    );
  }
}
