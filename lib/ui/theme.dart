/// Quiet Library at Night: tokens, colour schemes, type and shared styling.
///
/// Dark "Midnight Ink" is the default; "Paper" follows the day, "AMOLED" is
/// true black. Accents only swap the primary family; the app font is a
/// user choice ([appFontOptions]).
/// Reader backgrounds are independent of the app theme (see [ReaderPalette]).
library;

import 'package:flutter/material.dart';

/// ---------------------------------------------------------------------------
/// Type: bundled SIL OFL faces (assets/fonts). Variable fonts are used at
/// their default instance; semibold+ weights fall back to the platform's
/// faux-bold, which is fine on Android. Telugu fallbacks on everything so
/// mixed text never shows tofu boxes.
/// ---------------------------------------------------------------------------
const displayFamily = 'Fraunces';
const uiFamily = 'Inter';
const readingFamily = 'Literata';
const altReadingFamily = 'Source Serif 4';
const dyslexiaFamily = 'Atkinson Hyperlegible';
const monoFamily = 'JetBrains Mono';
const teluguSansFamily = 'Noto Sans Telugu';
const teluguSerifFamily = 'Noto Serif Telugu';

/// Reader body choices (Settings > Reading and the reader text sheet).
const readerFontOptions = [
  ReaderFontOption('literata', 'Literata', readingFamily),
  ReaderFontOption('source-serif', 'Source Serif', altReadingFamily),
  ReaderFontOption('atkinson', 'Atkinson (dyslexia-friendly)', dyslexiaFamily),
  ReaderFontOption('inter', 'Inter', uiFamily),
];

class ReaderFontOption {
  final String id;
  final String name;
  final String family;
  const ReaderFontOption(this.id, this.name, this.family);
}

String readerFamilyFor(String id) => readerFontOptions
    .firstWhere((o) => o.id == id, orElse: () => readerFontOptions.first)
    .family;

/// App-wide font choices (Settings > Appearance). Reading text keeps its own
/// setting; this changes titles and interface text. Telugu fallbacks stay.
const appFontOptions = [
  AppFontOption('default', 'Classic (Fraunces + Inter)', displayFamily,
      uiFamily),
  AppFontOption('clean', 'Clean (Inter)', uiFamily, uiFamily),
  AppFontOption('book', 'Bookish (Literata)', readingFamily, readingFamily),
  AppFontOption('readable', 'Easy to read (Atkinson)', dyslexiaFamily,
      dyslexiaFamily),
];

class AppFontOption {
  final String id;
  final String name;
  final String display;
  final String ui;
  const AppFontOption(this.id, this.name, this.display, this.ui);
}

/// Families the [display] and [ui] helpers currently use. Set by
/// [appThemes] before any theme is built, so a font change re-themes the app.
String activeDisplayFamily = displayFamily;
String activeUiFamily = uiFamily;

/// Titles on shelf, book titles, big headings.
TextStyle display(TextStyle? base,
        {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: activeDisplayFamily,
      fontFamilyFallback: const [teluguSansFamily, 'Georgia', 'serif'],
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

/// UI text helper (lists, buttons, settings). Mostly the text theme below
/// already carries Inter; this is for one-off styles.
TextStyle ui(TextStyle? base,
        {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: activeUiFamily,
      fontFamilyFallback: const [teluguSansFamily, 'sans-serif'],
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

/// Used when the chosen face lacks a glyph (Telugu, symbols, punctuation):
/// an imported font must never turn text into boxes. Literata covers Latin
/// and common symbols; the platform serif and symbol fonts catch the rest.
const readingFallback = [
  teluguSerifFamily,
  teluguSansFamily,
  readingFamily,
  'Segoe UI Symbol',
  'Noto Sans Symbols',
  'Georgia',
  'serif',
];

/// Reading body. Telugu gets 1.8 line height and +1 sp via [telugu].
TextStyle reading(TextStyle? base,
        {required String family,
        double? size,
        double? height,
        bool telugu = false}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: family,
      fontFamilyFallback: readingFallback,
      fontSize: (size ?? 19) + (telugu ? 1 : 0),
      height: height ?? (telugu ? 1.8 : 1.55),
    );

/// Monospace for the playback log and Voice Lab numbers.
TextStyle mono(TextStyle? base, {double? size}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: monoFamily,
      fontFamilyFallback: const ['monospace'],
      fontSize: size,
    );

/// Legacy serif helper kept for call sites not yet moved to [reading].
const serifFamily = 'serif';
const serifFallback = ['Georgia', 'Cambria', 'Noto Serif', 'Times New Roman'];

TextStyle serif(TextStyle? base,
        {FontWeight? weight, double? size, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: serifFamily,
      fontFamilyFallback: serifFallback,
      fontWeight: weight,
      fontSize: size,
      height: height,
    );

/// ---------------------------------------------------------------------------
/// Spacing / shape / motion tokens. 4 dp grid; screens pad 16 (24 on wide).
/// ---------------------------------------------------------------------------
abstract final class AppGap {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class AppRadius {
  static const double card = 16;
  static const double cover = 10;
  static const double chip = 8;
  static const double field = 14;
  static const double sheet = 28;
}

abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 350);
  static const Curve ease = Curves.easeInOutCubicEmphasized;
}

/// Minimum touch target; the hero play button is 72 dp.
abstract final class AppTouch {
  static const double min = 48;
  static const double heroPlay = 72;
}

/// Playback speeds offered everywhere (chips, sheet, keyboard).
const readerSpeeds = [0.8, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0];

/// Bottom padding for scrollable content above the app chrome.
///
/// The Scaffold lifts the body above the docked mini-player, so the shelf
/// only needs clearance for the floating Add button plus a little air.
abstract final class ShelfInsets {
  static const double fabClearance = 72;
  static const double breathingRoom = AppGap.lg;

  /// Extra scroll room so the last row clears the floating Add button. The
  /// Scaffold already lifts the body above the mini-player, so only the
  /// button and a little air are added here.
  static double bottom({
    required bool miniPlayer,
    required bool fab,
    required double systemBottom,
  }) =>
      (fab ? fabClearance : 0) + breathingRoom;
}

/// ---------------------------------------------------------------------------
/// AppColors: extras outside ColorScheme (sentence highlight, muted text).
/// ---------------------------------------------------------------------------
class AppColors extends ThemeExtension<AppColors> {
  /// Muted secondary text. Verified AA on surface for every theme.
  final Color textMuted;

  /// Current-sentence highlight: background wash + 3 dp left bar.
  final Color highlight;
  final Color highlightBar;

  /// Already-read sentences.
  final Color readDim;

  const AppColors({
    required this.textMuted,
    required this.highlight,
    required this.highlightBar,
    required this.readDim,
  });

  @override
  AppColors copyWith({
    Color? textMuted,
    Color? highlight,
    Color? highlightBar,
    Color? readDim,
  }) =>
      AppColors(
        textMuted: textMuted ?? this.textMuted,
        highlight: highlight ?? this.highlight,
        highlightBar: highlightBar ?? this.highlightBar,
        readDim: readDim ?? this.readDim,
      );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      highlightBar: Color.lerp(highlightBar, other.highlightBar, t)!,
      readDim: Color.lerp(readDim, other.readDim, t)!,
    );
  }
}

/// ---------------------------------------------------------------------------
/// Appearance model: theme mode, accent, dynamic colour, reader choices.
/// ---------------------------------------------------------------------------

const accentOptions = [
  AccentOption('violet', 'Violet'),
  AccentOption('ember', 'Ember'),
  AccentOption('moss', 'Moss'),
  AccentOption('ocean', 'Ocean'),
  AccentOption('teal', 'Teal'),
  AccentOption('rose', 'Rose'),
  AccentOption('gold', 'Gold'),
];

class AccentOption {
  final String id;
  final String name;
  const AccentOption(this.id, this.name);
}

const defaultAccent = 'violet';

/// The bright accent colour, for swatches in the Settings picker.
Color accentSwatch(String id) => Color(_accentFor(id).primary);

/// Reader backgrounds, independent of the app theme.
const readerBackgroundOptions = [
  ReaderPalette('night', 'Night', Color(0xFF0E0D14), Color(0xFFE4E1EE)),
  ReaderPalette('paper', 'Paper', Color(0xFFFBF8F3), Color(0xFF1D1A26)),
  ReaderPalette('sepia', 'Sepia', Color(0xFFF4ECD8), Color(0xFF3B2F22)),
  ReaderPalette('sage', 'Sage', Color(0xFFE3EADF), Color(0xFF26332A)),
  ReaderPalette('black', 'True Black', Color(0xFF000000), Color(0xFFD8D5E0)),
];

class ReaderPalette {
  final String id;
  final String name;
  final Color background;
  final Color text;
  const ReaderPalette(this.id, this.name, this.background, this.text);
}

ReaderPalette readerPaletteFor(String id) => readerBackgroundOptions
    .firstWhere((p) => p.id == id, orElse: () => readerBackgroundOptions.first);

/// Small chips/badges only, never large fills.
Color kindColor(String kindName) {
  switch (kindName) {
    case 'web':
      return const Color(0xFF2563EB);
    case 'epub':
      return const Color(0xFF059669);
    case 'pdf':
      return const Color(0xFFDC2626);
    case 'photos':
      return const Color(0xFFF59E0B);
    default:
      return const Color(0xFF6D3FE0);
  }
}

/// ---------------------------------------------------------------------------
/// Schemes. Accents only swap the primary family; everything else holds.
/// ---------------------------------------------------------------------------
class _Accent {
  final int primary;
  final int container;
  final int onContainer;
  final int lightPrimary;
  final int lightContainer;
  final int lightOnContainer;
  const _Accent(
    this.primary,
    this.container,
    this.onContainer, {
    required this.lightPrimary,
    required this.lightContainer,
    required this.lightOnContainer,
  });
}

const _accents = {
  'violet': _Accent(0xFFA78BFA, 0xFF3B2A78, 0xFFE9DFFF,
      lightPrimary: 0xFF6D3FE0,
      lightContainer: 0xFFE7DDFF,
      lightOnContainer: 0xFF23145C),
  // Light Ember/Moss primaries are darker, AA-readable shades of the same
  // hue on white; light containers reuse the dark onContainer wash.
  'ember': _Accent(0xFFFB923C, 0xFF5A2D0C, 0xFFFFE7D1,
      lightPrimary: 0xFFB45309,
      lightContainer: 0xFFFFE7D1,
      lightOnContainer: 0xFF4A2408),
  'moss': _Accent(0xFF86EFAC, 0xFF14442B, 0xFFD3F8DF,
      lightPrimary: 0xFF15803D,
      lightContainer: 0xFFD3F8DF,
      lightOnContainer: 0xFF0C2E1D),
  'ocean': _Accent(0xFF7DB8FF, 0xFF12335E, 0xFFD8E9FF,
      lightPrimary: 0xFF1D5FB8,
      lightContainer: 0xFFD8E9FF,
      lightOnContainer: 0xFF0A2447),
  'teal': _Accent(0xFF5EEAD4, 0xFF0F4A44, 0xFFC9F7EF,
      lightPrimary: 0xFF0F766E,
      lightContainer: 0xFFC9F7EF,
      lightOnContainer: 0xFF06302C),
  'rose': _Accent(0xFFF9A8D4, 0xFF5E1E3F, 0xFFFFD9EC,
      lightPrimary: 0xFFBE185D,
      lightContainer: 0xFFFFD9EC,
      lightOnContainer: 0xFF4A0F2D),
  'gold': _Accent(0xFFF5C84B, 0xFF4F3B07, 0xFFFFEFC2,
      lightPrimary: 0xFF8A6100,
      lightContainer: 0xFFFFEFC2,
      lightOnContainer: 0xFF3D2C00),
};

_Accent _accentFor(String id) => _accents[id] ?? _accents['violet']!;

ThemeData buildAppTheme({
  required bool dark,
  bool amoled = false,
  String accent = defaultAccent,
  ColorScheme? base,
}) {
  final a = _accentFor(accent);
  final bg = amoled
      ? const Color(0xFF000000)
      : dark
          ? const Color(0xFF0E0D14)
          : const Color(0xFFFBF8F3);
  final surface = amoled
      ? const Color(0xFF0A0A0F)
      : dark
          ? const Color(0xFF16151F)
          : const Color(0xFFFFFFFF);
  final cont = dark ? const Color(0xFF1C1B27) : const Color(0xFFF4EFE7);
  final contHigh = dark ? const Color(0xFF242335) : const Color(0xFFECE5DA);
  final text = dark ? const Color(0xFFECEAF4) : const Color(0xFF1D1A26);
  // Muted text verified AA: #A09DB5 on #0E0D14 ~= 7:1; #6B6578 on
  // #FBF8F3 ~= 5.6:1. AMOLED pure black only raises the dark ratio.
  final muted = dark ? const Color(0xFFA09DB5) : const Color(0xFF6B6578);
  final outline = dark ? const Color(0xFF353446) : const Color(0xFFD9D1C4);
  final onAccent = dark ? const Color(0xFF1B1033) : const Color(0xFFFFFFFF);

  final scheme = base ??
      ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    // Dark mode uses the bright accent on near-black; light mode uses the
    // darker same-hue primary so white/dark text on it stays AA.
    primary: dark ? Color(a.primary) : Color(a.lightPrimary),
    onPrimary:
        dark ? onAccent : const Color(0xFFFFFFFF),
    primaryContainer:
        dark ? Color(a.container) : Color(a.lightContainer),
    onPrimaryContainer:
        dark ? Color(a.onContainer) : Color(a.lightOnContainer),
    secondary: dark ? const Color(0xFFF5B84B) : const Color(0xFFC98200),
    onSecondary: const Color(0xFF2A1A00),
    secondaryContainer:
        dark ? const Color(0xFF4A3410) : const Color(0xFFFFE9B8),
    onSecondaryContainer: dark ? const Color(0xFFFFE9B8) : const Color(0xFF2A1A00),
    tertiary: dark ? const Color(0xFF5EEAD4) : const Color(0xFF0F9D8A),
    onTertiary: const Color(0xFF06302A),
    tertiaryContainer:
        dark ? const Color(0xFF0B3B34) : const Color(0xFFC9F5EC),
    onTertiaryContainer:
        dark ? const Color(0xFFC9F5EC) : const Color(0xFF06302A),
    error: dark ? const Color(0xFFF87171) : const Color(0xFFBA1A1A),
    onError: dark ? const Color(0xFF2A0D0D) : const Color(0xFFFFFFFF),
    errorContainer: dark ? const Color(0xFF4A1D1D) : const Color(0xFFFFDAD6),
    onErrorContainer:
        dark ? const Color(0xFFFFDAD6) : const Color(0xFF410002),
    surface: surface,
    onSurface: text,
    onSurfaceVariant: muted,
    surfaceContainerLowest: bg,
    surfaceContainerLow: dark ? surface : cont,
    surfaceContainer: cont,
    surfaceContainerHigh: contHigh,
    surfaceContainerHighest:
        dark ? const Color(0xFF2E2D40) : const Color(0xFFE3DACA),
    outline: outline,
    outlineVariant: outline.withValues(alpha: 0.6),
    inverseSurface: text,
    onInverseSurface: bg,
    inversePrimary: Color(a.primary),
    surfaceTint: Colors.transparent,
    scrim: const Color(0xFF000000),
    shadow: const Color(0xFF000000),
  );

  return _finish(ThemeData(colorScheme: scheme, useMaterial3: true), scheme);
}

/// Shared component styling: stadium buttons, soft cards, floating snack
/// bars, fade transitions — and Fraunces titles. Everything derives from
/// [scheme], so a Material You dynamic scheme applies fully.
ThemeData _finish(ThemeData base, ColorScheme scheme) {
  final text = base.textTheme;
  final bg = scheme.surfaceContainerLowest;
  final ink = scheme.onSurface;
  final muted = scheme.onSurfaceVariant;

  // Display/headline Fraunces; UI text Inter; mono available via mono().
  final textTheme = text.copyWith(
    displayLarge: display(text.displayLarge,
        weight: FontWeight.w600, size: 34, height: 1.15),
    displayMedium: display(text.displayMedium,
        weight: FontWeight.w600, size: 30, height: 1.15),
    displaySmall: display(text.displaySmall,
        weight: FontWeight.w600, size: 26, height: 1.2),
    headlineLarge: display(text.headlineLarge,
        weight: FontWeight.w600, size: 26, height: 1.2),
    headlineMedium: display(text.headlineMedium,
        weight: FontWeight.w600, size: 26, height: 1.2),
    headlineSmall: display(text.headlineSmall,
        weight: FontWeight.w600, size: 20, height: 1.25),
    titleLarge: ui(text.titleLarge, weight: FontWeight.w600, size: 20),
    titleMedium: ui(text.titleMedium, weight: FontWeight.w600, size: 16),
    titleSmall: ui(text.titleSmall, weight: FontWeight.w600, size: 14),
    bodyLarge: ui(text.bodyLarge, size: 16, height: 1.5),
    bodyMedium: ui(text.bodyMedium, size: 14, height: 1.45),
    bodySmall: ui(text.bodySmall, size: 12),
    labelLarge: ui(text.labelLarge, weight: FontWeight.w600, size: 14),
    labelMedium: ui(text.labelMedium, weight: FontWeight.w500, size: 12),
    labelSmall:
        ui(text.labelSmall, weight: FontWeight.w500, size: 11, height: 1.2)
            .copyWith(letterSpacing: 0.4),
  );

  return base.copyWith(
    scaffoldBackgroundColor: bg,
    textTheme: textTheme,
    extensions: [
      AppColors(
        textMuted: muted,
        highlight: const Color(0xFFF5B84B).withValues(alpha: 0.18),
        highlightBar: const Color(0xFFF5B84B),
        readDim: muted.withValues(alpha: 0.7),
      ),
    ],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle:
          display(text.titleLarge, size: 22).copyWith(color: ink),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: AppGap.sm),
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        minimumSize: const Size(AppTouch.min, AppTouch.min),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        minimumSize: const Size(AppTouch.min, AppTouch.min),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(AppTouch.min, AppTouch.min),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(AppTouch.min, AppTouch.min),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 3,
      shape: const StadiumBorder(),
      extendedPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip)),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border:
          OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.field)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(AppRadius.sheet))),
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

/// App-shell resolution: one ThemeData per slot, honouring the appearance
/// id, the accent and (Android 12+) an optional Material You scheme.
/// AMOLED always uses true blacks and ignores dynamic colour.
({ThemeData light, ThemeData dark}) appThemes({
  required String appearance,
  required String accent,
  String appFont = 'default',
  ColorScheme? lightDynamic,
  ColorScheme? darkDynamic,
}) {
  final font = appFontOptions.firstWhere((o) => o.id == appFont,
      orElse: () => appFontOptions.first);
  activeDisplayFamily = font.display;
  activeUiFamily = font.ui;
  ThemeData light() =>
      buildAppTheme(dark: false, accent: accent, base: lightDynamic);
  ThemeData dark() =>
      buildAppTheme(dark: true, accent: accent, base: darkDynamic);
  ThemeData amoled() => buildAppTheme(dark: true, amoled: true, accent: accent);
  switch (appearance) {
    case 'light':
      final t = light();
      return (light: t, dark: t);
    case 'amoled':
      final t = amoled();
      return (light: t, dark: t);
    case 'system':
      return (light: light(), dark: dark());
    case 'dark':
    default:
      final t = dark();
      return (light: t, dark: t);
  }
}

ThemeMode themeModeFor(String appearance) {
  switch (appearance) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
    case 'amoled':
      return ThemeMode.dark;
    case 'system':
    default:
      return ThemeMode.system;
  }
}
