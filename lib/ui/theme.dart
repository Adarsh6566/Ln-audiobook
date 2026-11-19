/// The app's look: Catppuccin flavours (plus the original warm paper), with
/// slender Gilda Display titles. Body and reading text stay in the platform
/// serif so Telugu and other scripts keep falling back to the phone's fonts.
library;

import 'package:flutter/material.dart';

/// Slender display face for titles. Bundled in assets/fonts (OFL licence);
/// anything it doesn't cover falls back below, then to the phone's fonts.
const displayFamily = 'Gilda Display';
const displayFallback = ['Georgia', 'Didot', 'Bodoni MT', 'Noto Serif', 'serif'];

/// Serif for the reading text.
const serifFamily = 'serif';
const serifFallback = ['Georgia', 'Cambria', 'Noto Serif', 'Times New Roman'];

TextStyle display(TextStyle? base,
        {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: displayFamily,
      fontFamilyFallback: displayFallback,
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

TextStyle serif(TextStyle? base,
        {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: serifFamily,
      fontFamilyFallback: serifFallback,
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

/// A theme the user can pick in Settings. `system` means the light/dark
/// variants follow the phone (only Paper does that); the Catppuccin
/// flavours are fixed to their own brightness.
class AppThemeOption {
  final String id;
  final String name;
  final bool system;

  const AppThemeOption(this.id, this.name, {this.system = false});
}

const appThemeOptions = [
  AppThemeOption('mocha', 'Mocha'),
  AppThemeOption('macchiato', 'Macchiato'),
  AppThemeOption('frappe', 'Frappé'),
  AppThemeOption('latte', 'Latte'),
  AppThemeOption('paper', 'Paper', system: true),
];

const defaultThemeId = 'mocha';

ThemeData themeFor(String id, Brightness brightness) {
  switch (id) {
    case 'latte':
      return _catTheme(_latte, false);
    case 'frappe':
      return _catTheme(_frappe, true);
    case 'macchiato':
      return _catTheme(_macchiato, true);
    case 'paper':
      return buildTheme(brightness);
    case 'mocha':
    default:
      return _catTheme(_mocha, true);
  }
}

ThemeMode themeModeFor(String id) {
  if (id == 'paper') return ThemeMode.system;
  if (id == 'latte') return ThemeMode.light;
  return ThemeMode.dark;
}

/// The original warm paper look: terracotta accent, follows the phone's
/// light/dark mode.
ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFFA14A2C), brightness: brightness)
      .copyWith(
    surface: dark ? const Color(0xFF17130F) : const Color(0xFFFBF6EE),
    surfaceContainerLowest:
        dark ? const Color(0xFF120F0C) : const Color(0xFFFFFFFF),
    surfaceContainerLow:
        dark ? const Color(0xFF1E1914) : const Color(0xFFF6EFE4),
    surfaceContainer:
        dark ? const Color(0xFF241E18) : const Color(0xFFF1E8DA),
    surfaceContainerHigh:
        dark ? const Color(0xFF2B241D) : const Color(0xFFEBE0CF),
  );
  return _finish(ThemeData(colorScheme: scheme, useMaterial3: true), scheme);
}

class _CatColors {
  final int base;
  final int mantle;
  final int crust;
  final int surface0;
  final int surface1;
  final int surface2;
  final int overlay0;
  final int text;
  final int subtext0;
  final int mauve;
  final int pink;
  final int teal;
  final int red;

  const _CatColors({
    required this.base,
    required this.mantle,
    required this.crust,
    required this.surface0,
    required this.surface1,
    required this.surface2,
    required this.overlay0,
    required this.text,
    required this.subtext0,
    required this.mauve,
    required this.pink,
    required this.teal,
    required this.red,
  });
}

// Official Catppuccin palette values (catppuccin.com/palette).
const _mocha = _CatColors(
  base: 0xFF1E1E2E,
  mantle: 0xFF181825,
  crust: 0xFF11111B,
  surface0: 0xFF313244,
  surface1: 0xFF45475A,
  surface2: 0xFF585B70,
  overlay0: 0xFF6C7086,
  text: 0xFFCDD6F4,
  subtext0: 0xFFA6ADC8,
  mauve: 0xFFCBA6F7,
  pink: 0xFFF5C2E7,
  teal: 0xFF94E2D5,
  red: 0xFFF38BA8,
);

const _macchiato = _CatColors(
  base: 0xFF24273A,
  mantle: 0xFF1E2030,
  crust: 0xFF181926,
  surface0: 0xFF363A4F,
  surface1: 0xFF494D64,
  surface2: 0xFF5B6078,
  overlay0: 0xFF6E738D,
  text: 0xFFCAD3F5,
  subtext0: 0xFFA5ADCB,
  mauve: 0xFFC6A0F6,
  pink: 0xFFF5BDE6,
  teal: 0xFF8BD5CA,
  red: 0xFFED8796,
);

const _frappe = _CatColors(
  base: 0xFF303446,
  mantle: 0xFF292C3C,
  crust: 0xFF232634,
  surface0: 0xFF414559,
  surface1: 0xFF51576D,
  surface2: 0xFF626880,
  overlay0: 0xFF737994,
  text: 0xFFC6D0F5,
  subtext0: 0xFFA5ADCB,
  mauve: 0xFFCA9EE6,
  pink: 0xFFF4B8E4,
  teal: 0xFF81C8BE,
  red: 0xFFE78284,
);

const _latte = _CatColors(
  base: 0xFFEFF1F5,
  mantle: 0xFFE6E9EF,
  crust: 0xFFDCE0E8,
  surface0: 0xFFCCD0DA,
  surface1: 0xFFBCC0CC,
  surface2: 0xFFACB0BE,
  overlay0: 0xFF9CA0B0,
  text: 0xFF4C4F69,
  subtext0: 0xFF6C6F85,
  mauve: 0xFF8839EF,
  pink: 0xFFEA76CB,
  teal: 0xFF179299,
  red: 0xFFD20F39,
);

ThemeData _catTheme(_CatColors c, bool dark) {
  final onAccent = dark ? Color(c.base) : const Color(0xFFFFFFFF);
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: Color(c.mauve),
    onPrimary: onAccent,
    primaryContainer: Color(c.surface0),
    onPrimaryContainer: Color(c.text),
    secondary: Color(c.pink),
    onSecondary: onAccent,
    secondaryContainer: Color(c.surface0),
    onSecondaryContainer: Color(c.text),
    tertiary: Color(c.teal),
    onTertiary: onAccent,
    tertiaryContainer: Color(c.surface0),
    onTertiaryContainer: Color(c.text),
    error: Color(c.red),
    onError: onAccent,
    errorContainer: Color(c.surface0),
    onErrorContainer: Color(c.red),
    surface: Color(c.base),
    onSurface: Color(c.text),
    onSurfaceVariant: Color(c.subtext0),
    surfaceContainerLowest: Color(c.crust),
    surfaceContainerLow: Color(c.mantle),
    surfaceContainer: Color(c.surface0),
    surfaceContainerHigh: Color(c.surface1),
    surfaceContainerHighest: Color(c.surface2),
    outline: Color(c.overlay0),
    outlineVariant: Color(c.surface1),
    inverseSurface: Color(c.text),
    onInverseSurface: Color(c.base),
    inversePrimary: Color(c.mauve),
    surfaceTint: Color(c.mauve),
    scrim: Color(c.crust),
    shadow: Color(c.crust),
  );
  return _finish(ThemeData(colorScheme: scheme, useMaterial3: true), scheme);
}

/// Shared component styling for every theme: stadium buttons, soft cards,
/// floating snack bars, fade transitions — and Gilda Display titles.
ThemeData _finish(ThemeData base, ColorScheme scheme) {
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text.copyWith(
      displaySmall: display(text.displaySmall),
      headlineLarge: display(text.headlineLarge),
      headlineMedium: display(text.headlineMedium),
      headlineSmall: display(text.headlineSmall),
      titleLarge: display(text.titleLarge),
      titleMedium: display(text.titleMedium),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: display(text.titleLarge, size: 23)
          .copyWith(color: scheme.onSurface, letterSpacing: 0.5),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 3,
      shape: const StadiumBorder(),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      linearMinHeight: 6,
      borderRadius: BorderRadius.all(Radius.circular(3)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
