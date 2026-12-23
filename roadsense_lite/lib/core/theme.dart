import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// RoadSense Lite design system: colours, spacing, radii, shadows and themes.
/// Screens use these tokens instead of hard-coded values.
class AppColors {
  AppColors._();

  static const primary = Color(0xFF7165F2);
  static const secondary = Color(0xFF8B5CF6);
  static const accent = Color(0xFFA855F7);
  static const rose = Color(0xFFF2588F); // second category colour (reference cards)

  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
  static const noData = Color(0xFF9E9EB4);

  static const primaryGradient = LinearGradient(
    colors: [primary, secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const splashGradient = LinearGradient(
    colors: [primary, accent],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  static const roseGradient = LinearGradient(
    colors: [Color(0xFFF7709B), Color(0xFFEE4A82)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const dangerGradient = LinearGradient(
    colors: [Color(0xFFF87171), danger],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

class AppSpace {
  AppSpace._();
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Horizontal padding of every screen.
  static const page = 20.0;
}

class AppRadius {
  AppRadius._();
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 28.0;
}

/// Colours that differ between light and dark mode.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Color background;
  final Color card;
  final Color field; // input fills, subtle containers
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color shadow;

  const AppPalette({
    required this.background,
    required this.card,
    required this.field,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.shadow,
  });

  // textSecondary is a little darker than the suggested #85859A so small grey
  // text keeps a 4.5:1 contrast ratio on white (WCAG AA).
  static const light = AppPalette(
    background: Color(0xFFF7F7FC),
    card: Colors.white,
    field: Color(0xFFF2F1FA),
    textPrimary: Color(0xFF202033),
    textSecondary: Color(0xFF6B6B82),
    border: Color(0xFFE8E7F3),
    shadow: Color(0x1F5B4FD0),
  );

  static const dark = AppPalette(
    background: Color(0xFF111119),
    card: Color(0xFF1C1B29),
    field: Color(0xFF272638),
    textPrimary: Color(0xFFEDEDF7),
    textSecondary: Color(0xFFA6A6BC),
    border: Color(0xFF302F45),
    shadow: Color(0x66000000),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? card,
    Color? field,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? shadow,
  }) =>
      AppPalette(
        background: background ?? this.background,
        card: card ?? this.card,
        field: field ?? this.field,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
        border: border ?? this.border,
        shadow: shadow ?? this.shadow,
      );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      field: Color.lerp(field, other.field, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
  TextTheme get text => Theme.of(this).textTheme;
  ColorScheme get colors => Theme.of(this).colorScheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

class AppShadows {
  AppShadows._();

  static List<BoxShadow> card(BuildContext context) => [
        BoxShadow(color: context.palette.shadow, blurRadius: 24, offset: const Offset(0, 8)),
      ];

  static List<BoxShadow> soft(BuildContext context) => [
        BoxShadow(color: context.palette.shadow, blurRadius: 12, offset: const Offset(0, 4)),
      ];

  static List<BoxShadow> glow(Color color) => [
        BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8)),
      ];
}

/// Subtle fade + rise for pushed pages.
class _FadeRisePageTransitionsBuilder extends PageTransitionsBuilder {
  const _FadeRisePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light, AppPalette.light);
  static ThemeData dark() => _build(Brightness.dark, AppPalette.dark);

  static ThemeData _build(Brightness brightness, AppPalette p) {
    final dark = brightness == Brightness.dark;
    final primary = dark ? const Color(0xFF8F86F8) : AppColors.primary;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: Colors.white,
      primaryContainer: dark ? const Color(0xFF2E2A58) : const Color(0xFFECEAFE),
      onPrimaryContainer: dark ? const Color(0xFFE4E1FF) : const Color(0xFF2A2170),
      secondary: AppColors.secondary,
      onSecondary: Colors.white,
      secondaryContainer: dark ? const Color(0xFF35295C) : const Color(0xFFF1EAFE),
      onSecondaryContainer: dark ? const Color(0xFFEBDDFF) : const Color(0xFF3B1F7A),
      tertiary: AppColors.accent,
      onTertiary: Colors.white,
      error: AppColors.danger,
      onError: Colors.white,
      surface: p.card,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.card,
      surfaceContainerLow: p.card,
      surfaceContainer: p.field,
      surfaceContainerHigh: p.field,
      surfaceContainerHighest: p.field,
      outline: p.border,
      outlineVariant: p.border,
      shadow: Colors.black,
      inverseSurface: dark ? const Color(0xFFEDEDF7) : const Color(0xFF202033),
      onInverseSurface: dark ? const Color(0xFF202033) : Colors.white,
    );

    final base = ThemeData(brightness: brightness).textTheme.apply(
          bodyColor: p.textPrimary,
          displayColor: p.textPrimary,
        );
    final text = base.copyWith(
      displaySmall: base.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineMedium: base.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.4),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.4),
      bodySmall: base.bodySmall?.copyWith(color: p.textSecondary, height: 1.35),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      labelMedium: base.labelMedium?.copyWith(color: p.textSecondary, fontWeight: FontWeight.w500),
      labelSmall: base.labelSmall?.copyWith(color: p.textSecondary),
    );

    final rounded = BorderRadius.circular(AppRadius.md);
    WidgetStateProperty<T> selected<T>(T on, T off) =>
        WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? on : off);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      textTheme: text,
      extensions: [p],
      iconTheme: IconThemeData(color: p.textPrimary),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        color: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: const StadiumBorder(),
          foregroundColor: primary,
          side: BorderSide(color: p.border, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.field,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 15),
        border: OutlineInputBorder(borderRadius: rounded, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: rounded, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: rounded, borderSide: BorderSide(color: primary, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: rounded, borderSide: const BorderSide(color: AppColors.danger)),
        hintStyle: TextStyle(color: p.textSecondary, fontWeight: FontWeight.w400),
        labelStyle: TextStyle(color: p.textSecondary),
        floatingLabelStyle: TextStyle(color: primary, fontWeight: FontWeight.w600),
        prefixIconColor: p.textSecondary,
        suffixIconColor: p.textSecondary,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: primary.withValues(alpha: dark ? 0.24 : 0.12),
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? primary : p.textSecondary,
            )),
        iconTheme: selected(IconThemeData(color: primary, size: 24), IconThemeData(color: p.textSecondary, size: 24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.border,
        dragHandleSize: const Size(40, 5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: p.textSecondary),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF34334A) : const Color(0xFF202033),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: p.border),
        backgroundColor: p.card,
        selectedColor: primary.withValues(alpha: dark ? 0.28 : 0.14),
        checkmarkColor: primary,
        labelStyle: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 6),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: primary,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        minVerticalPadding: 10,
        titleTextStyle: text.titleSmall?.copyWith(fontSize: 15, color: p.textPrimary),
        subtitleTextStyle: text.bodySmall,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: primary.withValues(alpha: 0.15),
        circularTrackColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: selected(Colors.white, p.textSecondary),
        trackColor: selected(primary, p.field),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF34334A) : const Color(0xFF202033),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: _FadeRisePageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }
}
