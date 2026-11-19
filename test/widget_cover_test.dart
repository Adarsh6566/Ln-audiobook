import 'dart:math';

import 'package:audiobook/ui/theme.dart';
import 'package:audiobook/ui/widgets/book_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Pure cover/theme API. BookCover itself is never pumped here: it listens to
// AppServices.instance.settings and the singleton has no reset hook, so any
// widget needing AppServices stays out of unit tests.
void main() {
  group('cover determinism', () {
    test('same title gives the same seed and palette twice', () {
      for (final title in ['The Wandering Inn', 'తెలుగు కథలు', '', 'A']) {
        expect(coverSeedFor(title), coverSeedFor(title));
        final a = coverPaletteFor(title);
        final b = coverPaletteFor(title);
        expect(a.start, b.start);
        expect(a.end, b.end);
        expect(a.ink, b.ink);
        // coverColors is the backwards-compatible view of the same palette.
        expect(coverColors(title), [a.start, a.end]);
      }
    });

    test('seed is stable (the private motif follows seed % pool.length)', () {
      // _motifFor is library-private and picks pool[seed % pool.length] per
      // kind, so a stable seed per title is what keeps a book's motif fixed.
      expect(coverSeedFor('Some title'), isNonNegative);
      expect(coverSeedFor('Some title'), coverSeedFor('Some title'));
    });
  });

  group('palette ink contrast', () {
    test('every sampled palette keeps ink distinct from its gradient', () {
      final seen = <Color, String>{}; // gradient start -> example title
      for (var i = 0; i < 500; i++) {
        final title = 'Book $i';
        seen.putIfAbsent(coverPaletteFor(title).start, () => title);
      }
      expect(seen.length, greaterThan(3),
          reason: 'the sample should span several palettes');
      for (final entry in seen.entries) {
        final palette = coverPaletteFor(entry.value);
        expect(palette.ink, isNot(palette.start),
            reason: 'ink must differ from gradient start (${entry.value})');
        expect(palette.ink, isNot(palette.end),
            reason: 'ink must differ from gradient end (${entry.value})');
        // Sanity floor only: the design target is 4.5:1 against the title
        // zone (see CoverPalette docs); 2.0 here just catches copy-paste
        // slips where ink equals a gradient stop.
        expect(_contrast(palette.ink, palette.start), greaterThan(2.0),
            reason: 'ink vs start contrast sanity (${entry.value})');
      }
    });
  });

  group('coverInitial', () {
    test('first letter, whole Telugu syllable, or a note', () {
      expect(coverInitial('Harry Potter'), 'H');
      expect(coverInitial('  harry'), 'H');
      // A Telugu consonant + vowel sign is one syllable, not two halves.
      expect(coverInitial('తెలుగు కథలు'), 'తె');
      expect(coverInitial(''), '♪');
      expect(coverInitial('   !!!  '), '♪');
    });
  });

  group('kindColor', () {
    test('distinct per kind, default fallback for unknown', () {
      expect(kindColor('web'), const Color(0xFF2563EB));
      expect(kindColor('epub'), const Color(0xFF059669));
      expect(kindColor('pdf'), const Color(0xFFDC2626));
      expect(kindColor('photos'), const Color(0xFFF59E0B));
      expect(kindColor('audiobook'), const Color(0xFF6D3FE0));
      expect(kindColor(''), const Color(0xFF6D3FE0));
      final distinct =
          {'web', 'epub', 'pdf', 'photos'}.map(kindColor).toSet();
      expect(distinct.length, 4);
    });
  });
}

/// WCAG 2.x contrast ratio of two opaque colors.
double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05);
}
