/// The app's look: warm paper tones, a terracotta accent and serif titles,
/// like a well-made printed book. Both light and dark.
library;

import 'package:flutter/material.dart';

/// Serif for titles and the reading text. Telugu and other scripts fall back
/// to the phone's own fonts, which have them.
const serifFamily = 'serif';
const serifFallback = ['Georgia', 'Cambria', 'Noto Serif', 'Times New Roman'];

TextStyle serif(TextStyle? base, {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: serifFamily,
      fontFamilyFallback: serifFallback,
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

const _seed = Color(0xFFA14A2C);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness)
      .copyWith(
    surface: dark ? const Color(0xFF17130F) : const Color(0xFFFBF6EE),
    surfaceContainerLowest: dark ? const Color(0xFF120F0C) : const Color(0xFFFFFFFF),
    surfaceContainerLow: dark ? const Color(0xFF1E1914) : const Color(0xFFF6EFE4),
    surfaceContainer: dark ? const Color(0xFF241E18) : const Color(0xFFF1E8DA),
    surfaceContainerHigh: dark ? const Color(0xFF2B241D) : const Color(0xFFEBE0CF),
  );

  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text.copyWith(
      displaySmall: serif(text.displaySmall, weight: FontWeight.w600),
      headlineLarge: serif(text.headlineLarge, weight: FontWeight.w600),
      headlineMedium: serif(text.headlineMedium, weight: FontWeight.w600),
      headlineSmall: serif(text.headlineSmall, weight: FontWeight.w600),
      titleLarge: serif(text.titleLarge, weight: FontWeight.w600),
      titleMedium: serif(text.titleMedium, weight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: serif(text.titleLarge,
          weight: FontWeight.w600, size: 22)
          .copyWith(color: scheme.onSurface),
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
