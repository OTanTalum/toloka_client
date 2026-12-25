import 'package:flutter/material.dart';

/// Кольори темної теми. Контраст тексту з тлом — понад 7:1.
abstract final class AppColors {
  static const background = Color(0xFF0B0D12);
  static const surface = Color(0xFF171B24);
  static const surfaceHigh = Color(0xFF232936);
  static const text = Color(0xFFF4F5F7);
  static const textSecondary = Color(0xFFA7AFBD);
  static const accent = Color(0xFFFFB224);
}

const tileRadius = BorderRadius.all(Radius.circular(12));

ThemeData appTheme({bool tv = false}) {
  const scheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: AppColors.background,
    primaryContainer: AppColors.accent,
    onPrimaryContainer: AppColors.background,
    secondary: AppColors.accent,
    onSecondary: AppColors.background,
    secondaryContainer: AppColors.surfaceHigh,
    onSecondaryContainer: AppColors.text,
    surface: AppColors.background,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.textSecondary,
    surfaceContainerLowest: AppColors.background,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surface,
    surfaceContainerHighest: AppColors.surfaceHigh,
    outline: Color(0xFF6B7485),
    outlineVariant: Color(0xFF2E3543),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Manrope');
  final text = base.textTheme.copyWith(
    headlineMedium: base.textTheme.headlineMedium?.copyWith(
      fontSize: tv ? 36 : 28,
      fontWeight: FontWeight.w800,
      height: 1.15,
    ),
    titleLarge: base.textTheme.titleLarge?.copyWith(
      fontSize: tv ? 22 : 20,
      fontWeight: FontWeight.w700,
    ),
    titleSmall: base.textTheme.titleSmall?.copyWith(
      fontSize: tv ? 16 : 14,
      fontWeight: FontWeight.w600,
      height: 1.25,
    ),
  );
  const buttonText = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 16,
    fontWeight: FontWeight.w700,
  );
  // На телевізорі видно, де фокус, лише за рамкою.
  final focusBorder = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? const BorderSide(color: AppColors.text, width: 3)
        : null,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.background,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(color: AppColors.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.background,
      indicatorColor: Colors.transparent,
      // «Налаштування» має вміститися в п'яту частину екрана телефона.
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Manrope',
          fontSize: 11,
          letterSpacing: 0,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? AppColors.accent
              : AppColors.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? AppColors.accent
              : AppColors.textSecondary,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: AppColors.background,
      indicatorColor: Colors.transparent,
      selectedIconTheme: IconThemeData(color: AppColors.accent),
      unselectedIconTheme: IconThemeData(color: AppColors.textSecondary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
        shape: shape,
      ).copyWith(side: focusBorder),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ).copyWith(side: focusBorder),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surfaceHigh,
      selectedColor: AppColors.accent,
      checkmarkColor: AppColors.background,
      // На телефоні рамка виглядала б як вибір.
      side: tv
          ? WidgetStateBorderSide.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const BorderSide(color: AppColors.text, width: 2)
                  : BorderSide.none,
            )
          : BorderSide.none,
      shape: const StadiumBorder(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
        borderSide: BorderSide(color: AppColors.accent, width: 2),
      ),
    ),
  );
}

/// Розміри плиток. Для телевізора — із сітки Android TV (960 dp).
class TileMetrics {
  const TileMetrics._({
    required this.poster,
    required this.wide,
    required this.edge,
    required this.heroHeight,
  });

  static const tabletWidth = 600.0;
  static const _smallTablet = 720.0;

  /// Нижчий екран — телефон боком.
  static const lowHeight = 480.0;
  static const gap = 12.0;

  final double poster;
  final double wide;

  /// Відступ від краю екрана.
  final double edge;
  final double heroHeight;

  static TileMetrics of(BuildContext context, {required bool tv}) {
    if (tv) {
      return const TileMetrics._(
        poster: 196,
        wide: 268,
        edge: 48,
        heroHeight: 300,
      );
    }
    final size = MediaQuery.sizeOf(context);
    // Телефон боком: на екрані має вміститися цілий ряд плиток.
    if (size.width >= tabletWidth && size.height < lowHeight) {
      return const TileMetrics._(
        poster: 132,
        wide: 260,
        edge: 24,
        heroHeight: 320,
      );
    }
    // Малий планшет: три плитки в ряд замість двох завеликих.
    if (size.width >= tabletWidth && size.width < _smallTablet) {
      return const TileMetrics._(
        poster: 160,
        wide: 300,
        edge: 24,
        heroHeight: 400,
      );
    }
    return size.width >= tabletWidth
        ? const TileMetrics._(poster: 180, wide: 320, edge: 24, heroHeight: 400)
        : const TileMetrics._(
            poster: 148,
            wide: 280,
            edge: 16,
            heroHeight: 420,
          );
  }

  /// Назва (два рядки, на телевізорі один) і рік з урахуванням системного
  /// розміру шрифту.
  static double captionHeight(BuildContext context, {required bool tv}) {
    final style = Theme.of(context).textTheme.titleSmall!;
    return MediaQuery.textScalerOf(context).scale(style.fontSize!) *
            style.height! *
            (tv ? 2 : 3) +
        10;
  }
}
