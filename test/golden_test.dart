// Golden masters for the reader text and the cover palettes.
//
// The masters in test/goldens/ are NOT committed: generate them on the test
// machine with:
//   flutter test --update-goldens
// then run them with:
//   flutter test
// Goldens are machine-specific (fonts, rasterization, OS text rendering), so
// every machine keeps its own masters and binary PNGs stay out of git.
// Until masters exist these tests fail by design; generate them first.
//
// BookCover itself is not pumped here: it listens to
// AppServices.instance.settings and the singleton has no reset hook, so unit
// tests must not touch it. The cover goldens below pin what BookCover is
// built from instead: the deterministic gradient + title composition drawn
// from the same public palette API (coverPaletteFor), in three distinct
// palettes.
import 'package:audiobook/ui/theme.dart';
import 'package:audiobook/ui/widgets/book_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// English pangrams plus a Telugu sample, so one golden covers both scripts.
const _sample = 'The quick brown fox jumps over the lazy dog. '
    'Pack my box with five dozen liquor jugs. '
    'రాముడు అడవికి వెళ్ళాడు. అక్కడ ఒక పెద్ద చెట్టు కనిపించింది. '
    'సీత ఇంట్లో ఉంది. ఆమె రాముడి కోసం ఎదురు చూస్తోంది.';

Future<void> _pumpText(WidgetTester tester,
    {required bool dark, required double scale}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(dark: dark),
      // MediaQuery must sit below MaterialApp: the app installs its own
      // window-derived MediaQuery above home, so the scale goes inside.
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _sample,
              style: reading(const TextStyle(),
                  family: readingFamily, size: 19),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// AppServices-free stand-in for the generated cover: same gradient stops
/// and ink from [coverPaletteFor], same 2:3 ratio and title treatment.
Widget _coverStandIn(String title) {
  final palette = coverPaletteFor(title);
  return Container(
    width: 120,
    height: 180,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(AppRadius.cover),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [palette.start, palette.end],
      ),
    ),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          title,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.ink),
        ),
      ),
    ),
  );
}

/// First [count] titles that land on distinct palettes. Deterministic: the
/// candidate list is fixed, so the same titles (and palettes) come out on
/// every machine.
List<String> _distinctPaletteTitles(int count) {
  final seen = <Color>{};
  final titles = <String>[];
  for (var i = 0; titles.length < count; i++) {
    final title = 'Golden book $i';
    if (seen.add(coverPaletteFor(title).start)) titles.add(title);
  }
  return titles;
}

String _scaleName(double scale) => 'x${scale.toStringAsFixed(1)}';

void main() {
  group('reader text goldens', () {
    for (final dark in [false, true]) {
      for (final scale in [1.0, 2.0]) {
        final name = 'text_${dark ? 'dark' : 'light'}_${_scaleName(scale)}';
        testWidgets(name, (tester) async {
          await _pumpText(tester, dark: dark, scale: scale);
          await expectLater(
              find.byType(Scaffold), matchesGoldenFile('goldens/$name.png'));
        });
      }
    }
  });

  group('cover palette goldens', () {
    final titles = _distinctPaletteTitles(3);
    for (var i = 0; i < titles.length; i++) {
      final title = titles[i];
      final palette = i + 1;
      for (final scale in [1.0, 2.0]) {
        final name = 'cover_p$palette}_${_scaleName(scale)}';
        testWidgets(name, (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppTheme(dark: false),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(body: Center(child: _coverStandIn(title))),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await expectLater(
              find.byType(Scaffold), matchesGoldenFile('goldens/$name.png'));
        });
      }
    }
  });
}
