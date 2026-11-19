// Ink-vs-lower-stop contrast for EVERY generated-cover palette.
//
// The palette under test lives in lib/ui/widgets/book_cover.dart and is
// public as [coverPalettes]; the WCAG 2.x relative-luminance formula is
// implemented below in pure Dart (dart:math only) so this test depends
// on nothing but the table itself.
import 'dart:math' as math;

import 'package:audiobook/ui/widgets/book_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.x relative luminance of an opaque sRGB colour, computed by hand
/// (no Color.computeLuminance) so the formula is visible in the test.
double _luminance(Color c) {
  double channel(int v) {
    final s = v / 255.0;
    return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(c.red) +
      0.7152 * channel(c.green) +
      0.0722 * channel(c.blue);
}

/// WCAG 2.x contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('cover palette contrast', () {
    test('every palette keeps ink vs lower stop at 4.5:1+', () {
      expect(coverPalettes, isNotEmpty,
          reason: 'the public palette table must not be empty');
      for (final p in coverPalettes) {
        final ratio = _contrast(p.ink, p.end);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason:
                'ink vs lower stop contrast for ${p.family}/${p.name} is $ratio');
      }
    });

    test('every family has at least one palette', () {
      for (final family in coverFamilies) {
        expect(coverPalettesForFamily(family), isNotEmpty,
            reason: 'family $family must own at least one palette');
      }
    });

    test('ink differs from both gradient stops', () {
      for (final p in coverPalettes) {
        expect(p.ink, isNot(p.start),
            reason: '${p.family}/${p.name}: ink must differ from start');
        expect(p.ink, isNot(p.end),
            reason: '${p.family}/${p.name}: ink must differ from end');
      }
    });
  });
}
