import 'package:flutter/material.dart';

/// Semantic colors that automatically adapt to Light and Dark themes.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.wishlist,
    required this.wishlistContainer,
    required this.manualAccent,
    required this.manualContainer,
    required this.cardBorder,
    required this.subtleSurface,
  });

  final Color success;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color wishlist;
  final Color wishlistContainer;
  final Color manualAccent;
  final Color manualContainer;
  final Color cardBorder;
  final Color subtleSurface;

  static const light = AppSemanticColors(
    success: Color(0xFF157A4B),
    successContainer: Color(0xFFE3F5EC),
    warning: Color(0xFFC26D0E),
    warningContainer: Color(0xFFFEF1DF),
    danger: Color(0xFFC93535),
    dangerContainer: Color(0xFFFDE8E8),
    wishlist: Color(0xFF6B3FA0),
    wishlistContainer: Color(0xFFF1E9FA),
    manualAccent: Color(0xFF0E6459),
    manualContainer: Color(0xFFE0F2EE),
    cardBorder: Color(0xFFE5DFD3),
    subtleSurface: Color(0xFFF1EDE4),
  );

  static const dark = AppSemanticColors(
    success: Color(0xFF56D69B),
    successContainer: Color(0xFF143527),
    warning: Color(0xFFF5B257),
    warningContainer: Color(0xFF3A2812),
    danger: Color(0xFFF88080),
    dangerContainer: Color(0xFF3C1A1A),
    wishlist: Color(0xFFC4A1F5),
    wishlistContainer: Color(0xFF2B1E3D),
    manualAccent: Color(0xFF5AD6C0),
    manualContainer: Color(0xFF13332D),
    cardBorder: Color(0xFF273230),
    subtleSurface: Color(0xFF1A2220),
  );

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? wishlist,
    Color? wishlistContainer,
    Color? manualAccent,
    Color? manualContainer,
    Color? cardBorder,
    Color? subtleSurface,
  }) {
    return AppSemanticColors(
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      wishlist: wishlist ?? this.wishlist,
      wishlistContainer: wishlistContainer ?? this.wishlistContainer,
      manualAccent: manualAccent ?? this.manualAccent,
      manualContainer: manualContainer ?? this.manualContainer,
      cardBorder: cardBorder ?? this.cardBorder,
      subtleSurface: subtleSurface ?? this.subtleSurface,
    );
  }

  @override
  AppSemanticColors lerp(covariant ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      wishlist: Color.lerp(wishlist, other.wishlist, t)!,
      wishlistContainer: Color.lerp(wishlistContainer, other.wishlistContainer, t)!,
      manualAccent: Color.lerp(manualAccent, other.manualAccent, t)!,
      manualContainer: Color.lerp(manualContainer, other.manualContainer, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
    );
  }
}

extension AppThemeX on BuildContext {
  AppSemanticColors get semantic =>
      Theme.of(this).extension<AppSemanticColors>() ?? AppSemanticColors.light;
  ColorScheme get cs => Theme.of(this).colorScheme;
  TextTheme get tt => Theme.of(this).textTheme;
}

class AppTheme {
  static const Color brandEmerald = Color(0xFF0E5A50);
  static const Color brandAmber = Color(0xFFD99026);

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: brandEmerald,
      brightness: Brightness.light,
      primary: brandEmerald,
      secondary: const Color(0xFF456660),
      tertiary: brandAmber,
    ).copyWith(
      surface: const Color(0xFFF7F4EE),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFCFBF8),
      surfaceContainer: const Color(0xFFF3EFE6),
      surfaceContainerHigh: const Color(0xFFECE7DC),
      surfaceContainerHighest: const Color(0xFFE4DDD0),
      onSurface: const Color(0xFF171D1B),
      onSurfaceVariant: const Color(0xFF525D59),
      outline: const Color(0xFF7B8581),
      outlineVariant: const Color(0xFFE3DDD1),
    );
    return _buildTheme(baseScheme, AppSemanticColors.light);
  }

  static ThemeData dark() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: brandEmerald,
      brightness: Brightness.dark,
      primary: const Color(0xFF53D4BC),
      onPrimary: const Color(0xFF052B25),
      primaryContainer: const Color(0xFF10463E),
      onPrimaryContainer: const Color(0xFFCCF5EC),
      secondary: const Color(0xFF9AC3BA),
      tertiary: const Color(0xFFF0B44A),
    ).copyWith(
      surface: const Color(0xFF0E1413),
      surfaceContainerLowest: const Color(0xFF0A0F0E),
      surfaceContainerLow: const Color(0xFF151C1B),
      surfaceContainer: const Color(0xFF1B2422),
      surfaceContainerHigh: const Color(0xFF222D2B),
      surfaceContainerHighest: const Color(0xFF2B3835),
      onSurface: const Color(0xFFEBF1EE),
      onSurfaceVariant: const Color(0xFF9FB0AA),
      outline: const Color(0xFF71837D),
      outlineVariant: const Color(0xFF283532),
    );
    return _buildTheme(baseScheme, AppSemanticColors.dark);
  }

  static ThemeData _buildTheme(ColorScheme scheme, AppSemanticColors semantic) {
    final isDark = scheme.brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [semantic],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: semantic.cardBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? scheme.surfaceContainer : scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: semantic.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: semantic.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: BorderSide(color: semantic.cardBorder),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: semantic.cardBorder),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerTheme: DividerThemeData(
        color: semantic.cardBorder,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
