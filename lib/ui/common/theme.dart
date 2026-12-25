import 'package:flutter/material.dart';

import 'focus_cue.dart';

/// Кольори темної теми. Контраст тексту з тлом — понад 7:1.
abstract final class AppColors {
  static const background = Color(0xFF0B0D12);
  static const surface = Color(0xFF171B24);
  static const surfaceHigh = Color(0xFF232936);
  static const text = Color(0xFFF4F5F7);
  static const textSecondary = Color(0xFFA7AFBD);
  static const accent = Color(0xFFFFB224);

  /// Елемент під пультом чи клавіатурою.
  static const focus = Color(0xFFFFFFFF);

  /// Тло рядка, який уже має рамку фокуса.
  static const focusRow = Color(0x26FFFFFF);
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
  // Фокус — біла заливка з темним текстом, вибране — бурштинове.
  // Заливка малюється поверх кольорів, які кнопка задає сама.
  ButtonLayerBuilder focusFill(OutlinedBorder shape) =>
      (_, states, child) => FocusCue.shows(states)
      ? DecoratedBox(
          decoration: ShapeDecoration(color: AppColors.focus, shape: shape),
          child: child,
        )
      : child!;
  Widget focusText(BuildContext _, Set<WidgetState> states, Widget? child) {
    final color = FocusCue.shows(states) ? AppColors.background : null;
    return IconTheme.merge(
      data: IconThemeData(color: color),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: color),
        child: child!,
      ),
    );
  }

  ButtonStyle focusStyle(OutlinedBorder shape) => ButtonStyle(
    backgroundBuilder: focusFill(shape),
    foregroundBuilder: focusText,
  );
  Color? pick(
    Set<WidgetState> states, {
    required Color focused,
    required Color selected,
    required Color? other,
  }) => FocusCue.shows(states)
      ? focused
      : states.contains(WidgetState.selected)
      ? selected
      : other;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    textTheme: text,
    focusColor: const Color(0x59FFFFFF),
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.background,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(color: AppColors.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.background,
      indicatorColor: AppColors.accent,
      // Назва має вміститися в шосту частину екрана телефона.
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Manrope',
          fontSize: 11,
          letterSpacing: 0,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? AppColors.accent
              : AppColors.text,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? AppColors.background
              : AppColors.text,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: AppColors.background,
      indicatorColor: AppColors.accent,
      selectedIconTheme: const IconThemeData(color: AppColors.background),
      unselectedIconTheme: const IconThemeData(color: AppColors.text),
      selectedLabelTextStyle: text.labelMedium?.copyWith(
        color: AppColors.accent,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: text.labelMedium?.copyWith(
        color: AppColors.text,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        // На телевізорі бурштинове лише вибране, інакше головна кнопка
        // здавалася б тією, на якій стоїть пульт.
        backgroundColor: tv ? AppColors.surfaceHigh : null,
        foregroundColor: tv ? AppColors.accent : null,
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
        shape: shape,
      ).merge(focusStyle(shape)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ).merge(focusStyle(shape)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: focusStyle(const StadiumBorder()),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: focusStyle(const StadiumBorder()),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => pick(
            states,
            focused: AppColors.focus,
            selected: AppColors.accent,
            other: null,
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => pick(
            states,
            focused: AppColors.background,
            selected: AppColors.background,
            other: AppColors.text,
          ),
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      color: WidgetStateProperty.resolveWith(
        (states) => pick(
          states,
          focused: AppColors.focus,
          selected: AppColors.accent,
          other: AppColors.surfaceHigh,
        ),
      ),
      checkmarkColor: AppColors.background,
      labelStyle: text.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: WidgetStateColor.resolveWith(
          (states) => pick(
            states,
            focused: AppColors.background,
            selected: AppColors.background,
            other: AppColors.text,
          )!,
        ),
      ),
      // Під фокусом заливка біла, тож вибране видно за рамкою.
      side: WidgetStateBorderSide.resolveWith(
        (states) =>
            FocusCue.shows(states) && states.contains(WidgetState.selected)
            ? const BorderSide(color: AppColors.accent, width: 4)
            : BorderSide.none,
      ),
      shape: const StadiumBorder(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        borderSide: tv
            ? const BorderSide(color: AppColors.focus, width: 3)
            : const BorderSide(color: AppColors.accent, width: 2),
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
