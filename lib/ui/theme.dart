import 'package:material_ui/material_ui.dart';

/// Raw color tokens. Screens should not use these directly; read them through
/// [AppColors.of] (theme-aware) or [CallPalette] (the always-dark call screen).
abstract final class AppPalette {
  // Brand
  static const Color indigo600 = Color(0xFF4F46E5);
  static const Color indigo500 = Color(0xFF6366F1);
  static const Color indigo400 = Color(0xFF818CF8);

  // Status, dark-mode tones (bright on dark surfaces)
  static const Color emerald500 = Color(0xFF10B981);
  static const Color emerald400 = Color(0xFF34D399);
  static const Color amber500 = Color(0xFFF59E0B);
  static const Color amber400 = Color(0xFFFBBF24);
  static const Color rose500 = Color(0xFFF43F5E);
  static const Color red500 = Color(0xFFEF4444);
  static const Color sky400 = Color(0xFF38BDF8);
  static const Color blue300 = Color(0xFF93C5FD);

  // Status, light-mode tones (darker for contrast on white)
  static const Color emerald600 = Color(0xFF059669);
  static const Color amber600 = Color(0xFFD97706);
  static const Color rose600 = Color(0xFFE11D48);
  static const Color sky600 = Color(0xFF0284C7);

  // Slate neutrals
  static const Color slate50 = Color(0xFFF8FAFC);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate800 = Color(0xFF1E293B);
  static const Color slate900 = Color(0xFF0F172A);
  static const Color navy950 = Color(0xFF0B1120);
  static const Color navyCard = Color(0xFF111C33);
  static const Color navyInput = Color(0xFF16223C);
  static const Color navyRaised = Color(0xFF131D35);
  static const Color navyDeep = Color(0xFF070B16);

  // Third-party
  static const Color android = Color(0xFF3DDC84);
}

/// Semantic, theme-aware colors. Read with `AppColors.of(context)`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  /// Done, granted, connected, healthy.
  final Color success;

  /// Needs attention, medium priority, pending permission.
  final Color warning;

  /// Errors, high priority, overdue.
  final Color danger;

  /// Informational highlights, scheduled times.
  final Color info;

  /// Brand accent used for icons and highlights.
  final Color accent;

  /// Low-emphasis status (low priority, neutral badges).
  final Color muted;

  /// Start and end of the brand gradient (logo tile).
  final Color brandGradientStart;
  final Color brandGradientEnd;

  /// Foreground placed on top of [brandGradientStart]/[brandGradientEnd].
  final Color onBrand;

  const AppColors({
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.accent,
    required this.muted,
    required this.brandGradientStart,
    required this.brandGradientEnd,
    required this.onBrand,
  });

  static const dark = AppColors(
    success: AppPalette.emerald500,
    warning: AppPalette.amber500,
    danger: AppPalette.rose500,
    info: AppPalette.sky400,
    accent: AppPalette.indigo400,
    muted: AppPalette.slate400,
    brandGradientStart: AppPalette.indigo500,
    brandGradientEnd: AppPalette.emerald500,
    onBrand: Colors.white,
  );

  static const light = AppColors(
    success: AppPalette.emerald600,
    warning: AppPalette.amber600,
    danger: AppPalette.rose600,
    info: AppPalette.sky600,
    accent: AppPalette.indigo600,
    muted: AppPalette.slate500,
    brandGradientStart: AppPalette.indigo500,
    brandGradientEnd: AppPalette.emerald500,
    onBrand: Colors.white,
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  LinearGradient get brandGradient =>
      LinearGradient(colors: [brandGradientStart, brandGradientEnd]);

  @override
  AppColors copyWith({
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    Color? accent,
    Color? muted,
    Color? brandGradientStart,
    Color? brandGradientEnd,
    Color? onBrand,
  }) {
    return AppColors(
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      accent: accent ?? this.accent,
      muted: muted ?? this.muted,
      brandGradientStart: brandGradientStart ?? this.brandGradientStart,
      brandGradientEnd: brandGradientEnd ?? this.brandGradientEnd,
      onBrand: onBrand ?? this.onBrand,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      brandGradientStart:
          Color.lerp(brandGradientStart, other.brandGradientStart, t)!,
      brandGradientEnd:
          Color.lerp(brandGradientEnd, other.brandGradientEnd, t)!,
      onBrand: Color.lerp(onBrand, other.onBrand, t)!,
    );
  }
}

/// Colors for the full-screen incoming-call alarm. It is always dark, whatever
/// the app theme, so these are fixed rather than theme-aware.
abstract final class CallPalette {
  static const Color background = AppPalette.navyDeep;
  static const Color pill = AppPalette.slate800;
  static const Color remarkCard = AppPalette.navyRaised;
  static const Color remarkBorder = AppPalette.slate700;
  static const Color messageCard = AppPalette.slate900;
  static const Color messageBorder = AppPalette.slate800;

  static const Color header = AppPalette.emerald400;
  static const Color time = AppPalette.amber400;
  static const Color snooze = AppPalette.amber400;
  static const Color remark = AppPalette.blue300;
  static const Color messageLabel = AppPalette.slate400;

  static const Color accept = AppPalette.emerald500;
  static const Color decline = AppPalette.red500;

  static const Color text = Colors.white;
  static const Color textSecondary = Colors.white70;
}

class AppTheme {
  static const Color primarySeed = AppPalette.indigo600;

  /// Latin text uses Inter; Chinese glyphs fall back to Noto Sans SC so both
  /// languages render with bundled, consistent fonts on Windows and Android.
  static const String fontFamily = 'Inter';
  static const List<String> fontFamilyFallback = ['NotoSansSC'];

  /// The app's type scale. Colors come from the theme; only size, weight,
  /// line height and tracking are set here.
  static const TextTheme _textTheme = TextTheme(
    displaySmall: TextStyle(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      height: 1.2,
      letterSpacing: -0.5,
    ),
    headlineMedium: TextStyle(
      fontSize: 26,
      fontWeight: FontWeight.w700,
      height: 1.25,
      letterSpacing: -0.3,
    ),
    headlineSmall: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      height: 1.25,
      letterSpacing: -0.2,
    ),
    titleLarge: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      height: 1.3,
      letterSpacing: -0.2,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 1.35,
      letterSpacing: 0,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      height: 1.35,
      letterSpacing: 0,
    ),
    bodyLarge: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.45,
      letterSpacing: 0,
    ),
    bodyMedium: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 1.45,
      letterSpacing: 0,
    ),
    bodySmall: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      height: 1.4,
      letterSpacing: 0.1,
    ),
    labelLarge: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      height: 1.3,
      letterSpacing: 0.1,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.3,
      letterSpacing: 0.2,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      height: 1.3,
      letterSpacing: 0.2,
    ),
  );

  static ThemeData darkTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.dark,
      surface: AppPalette.slate900,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      textTheme: _textTheme,
      extensions: const [AppColors.dark],
      scaffoldBackgroundColor: AppPalette.navy950,
      cardTheme: CardThemeData(
        color: AppPalette.navyCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppPalette.navy950,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppPalette.slate900,
        indicatorColor: primarySeed.withValues(alpha: 0.28),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppPalette.slate900,
        indicatorColor: primarySeed.withValues(alpha: 0.28),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.navyInput,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              const BorderSide(color: AppPalette.indigo400, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData lightTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.light,
      surface: AppPalette.slate50,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      textTheme: _textTheme,
      extensions: const [AppColors.light],
      scaffoldBackgroundColor: AppPalette.slate100,
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.07)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppPalette.slate100,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.white,
        indicatorColor: primarySeed.withValues(alpha: 0.14),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: primarySeed.withValues(alpha: 0.14),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.slate50,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primarySeed, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
