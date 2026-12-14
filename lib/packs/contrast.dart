/// WCAG contrast maths and the clamp used for theme packs. Pure Dart.
library;

import 'dart:math' as math;

import 'pack_error.dart';

/// An opaque sRGB colour parsed from `#RRGGBB` (no alpha, no shorthand, so
/// a pack cannot hide text with a transparent colour).
class Rgb {
  const Rgb(this.r, this.g, this.b);

  final int r, g, b;

  static final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

  static Rgb parse(Object? v, String where) {
    if (v is! String || !_hex.hasMatch(v)) {
      throw PackException(
          PackFailure.badValue, '$where must be a colour like #1A2B3C.');
    }
    return Rgb(int.parse(v.substring(1, 3), radix: 16),
        int.parse(v.substring(3, 5), radix: 16), int.parse(v.substring(5), radix: 16));
  }

  String toHex() =>
      '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}'
          .toUpperCase();

  double get luminance {
    double lin(int c) {
      final s = c / 255.0;
      return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  }

  Rgb mix(Rgb to, double t) => Rgb(
        (r + (to.r - r) * t).round(),
        (g + (to.g - g) * t).round(),
        (b + (to.b - b) * t).round(),
      );
}

const double wcagAaText = 4.5;

double contrastRatio(Rgb a, Rgb b) {
  final la = a.luminance, lb = b.luminance;
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Returns [fg] unchanged when it already meets AA against [bg]; otherwise
/// the nearest colour on the line towards black or white that does. One of
/// black/white always reaches at least 4.58:1 against any background.
Rgb clampForContrast(Rgb fg, Rgb bg, {double target = wcagAaText}) {
  if (contrastRatio(fg, bg) >= target) return fg;
  const black = Rgb(0, 0, 0), white = Rgb(255, 255, 255);
  final end = contrastRatio(white, bg) >= contrastRatio(black, bg) ? white : black;
  var lo = 0.0, hi = 1.0;
  for (var i = 0; i < 24; i++) {
    final mid = (lo + hi) / 2;
    if (contrastRatio(fg.mix(end, mid), bg) >= target) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  var out = fg.mix(end, hi);
  // Rounding to 8 bits can land a hair under the target; nudge until it holds.
  var t = hi;
  while (contrastRatio(out, bg) < target && t < 1.0) {
    t = math.min(1.0, t + 0.01);
    out = fg.mix(end, t);
  }
  return out;
}
