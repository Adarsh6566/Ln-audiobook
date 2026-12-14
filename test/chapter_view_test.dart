import 'package:audiobook/reader/utterances.dart';
import 'package:audiobook/ui/reader_typography.dart';
import 'package:audiobook/ui/theme.dart';
import 'package:audiobook/ui/widgets/chapter_view.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for ReaderController: only the spoken sentence and a listener.
class FakeSpeaker extends ChangeNotifier {
  int sentence = 0;
  void speak(int s) {
    sentence = s;
    notifyListeners();
  }
}

/// Digits are spoken as words, so paragraphs are told apart by letters.
String marker(int i) =>
    'Zed${String.fromCharCode(97 + i ~/ 26)}${String.fromCharCode(97 + i % 26)}';

LoadedChapter longChapter({int paragraphs = 60}) => LoadedChapter.build(
  0,
  ExtractedChapter(
    url: Uri.parse('https://example.com/1'),
    title: 'Chapter 1',
    paragraphs: [
      for (var i = 0; i < paragraphs; i++)
        '${marker(i)} begins with a calm opening sentence. '
            'A second sentence follows it closely. '
            'Then ${marker(i)} comes to an end.',
    ],
    next: null,
    previous: null,
    method: ExtractMethod.heuristic,
    tabTitle: 'Example',
  ),
);

/// First utterance spoken in paragraph [p].
int firstUtteranceOf(LoadedChapter ch, int p) =>
    ch.utterances.indexWhere((u) => u.paragraph == p);

ReaderTypography typo({double size = 18, int margin = 1}) => ReaderTypography(
  family: readingFamily,
  size: size,
  lineSpacing: 1.0,
  paragraphSpacing: 1.0,
  marginDp: readerMarginDp[margin],
  maxWidth: size * readerMeasure[margin],
  align: TextAlign.start,
);

void main() {
  late FakeSpeaker speaker;
  late LoadedChapter chapter;
  var clock = DateTime(2030);

  setUp(() {
    speaker = FakeSpeaker();
    chapter = longChapter();
    clock = DateTime(2030);
  });

  Future<void> pumpView(
    WidgetTester t, {
    Size size = const Size(400, 800),
    ReaderTypography? typography,
    Color textColor = const Color(0xFF111111),
    Color background = const Color(0xFFFFFFFF),
    Widget? footer,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final theme = appThemes(appearance: 'dark', accent: 'violet').dark;
    await t.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          backgroundColor: background,
          body: ChapterView(
            chapter: chapter,
            listenable: speaker,
            sentence: () => speaker.sentence,
            typography: typography ?? typo(),
            textColor: textColor,
            highlightStrength: 1.0,
            footer: footer,
            now: () => clock,
            onParagraphTap: (_) {},
          ),
        ),
      ),
    );
    await t.pump();
  }

  double offset(WidgetTester t) =>
      t.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

  /// Whether the paragraph's text is currently inside the window.
  bool onScreen(WidgetTester t, String needle) {
    final f = find.textContaining(needle, findRichText: true);
    if (f.evaluate().isEmpty) return false;
    final r = t.getRect(f.first);
    return r.top >= 0 && r.bottom <= t.view.physicalSize.height;
  }

  testWidgets('a long chapter renders lazily scrollable', (t) async {
    await pumpView(t);
    expect(chapter.paragraphs.length, greaterThan(50));
    expect(
      find.textContaining('${marker(0)} begins', findRichText: true),
      findsOneWidget,
    );
    expect(offset(t), 0);
  });

  testWidgets('narration far below scrolls the spoken paragraph into view', (
    t,
  ) async {
    await pumpView(t);
    speaker.speak(firstUtteranceOf(chapter, 40));
    await t.pump();
    await t.pumpAndSettle();
    expect(offset(t), greaterThan(1000));
    expect(onScreen(t, '${marker(39)} comes'), isTrue);
  });

  testWidgets(
    'a paragraph already comfortably in view does not move the page',
    (t) async {
      await pumpView(t);
      speaker.speak(firstUtteranceOf(chapter, 2));
      await t.pumpAndSettle();
      expect(offset(t), 0);
    },
  );

  testWidgets('the spoken sentence is highlighted, earlier ones dimmed', (
    t,
  ) async {
    await pumpView(t);
    final u = firstUtteranceOf(chapter, 2);
    speaker.speak(u);
    await t.pumpAndSettle();
    final wash = <String>[];
    for (final rt in t.widgetList<RichText>(find.byType(RichText))) {
      rt.text.visitChildren((span) {
        if (span is TextSpan && span.style?.backgroundColor != null) {
          wash.add(span.text ?? '');
        }
        return true;
      });
    }
    expect(wash, hasLength(1));
    expect(chapter.utterances[u].text, contains(wash.single.trim()));
  });

  testWidgets('manual scrolling is not fought, and Back to current returns', (
    t,
  ) async {
    await pumpView(t);
    // The reader drags the page down to look ahead.
    await t.drag(find.byType(Scrollable).first, const Offset(0, -1500));
    await t.pumpAndSettle();
    final lookedAt = offset(t);
    expect(lookedAt, greaterThan(1000));
    // Narration moves on within the quiet period: the page stays put.
    speaker.speak(firstUtteranceOf(chapter, 1));
    await t.pumpAndSettle();
    expect(offset(t), lookedAt);
    expect(find.text('Back to current'), findsOneWidget);

    await t.tap(find.text('Back to current'));
    await t.pumpAndSettle();
    expect(offset(t), lessThan(lookedAt));
    expect(find.text('Back to current'), findsNothing);
    expect(onScreen(t, '${marker(0)} begins'), isTrue);
  });

  testWidgets('after the quiet period narration follows again', (t) async {
    await pumpView(t);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle();
    clock = clock.add(const Duration(seconds: 7));
    speaker.speak(firstUtteranceOf(chapter, 45));
    await t.pumpAndSettle();
    expect(onScreen(t, '${marker(44)} comes'), isTrue);
  });

  testWidgets('opening mid-chapter starts at the spoken paragraph', (t) async {
    speaker.sentence = firstUtteranceOf(chapter, 30);
    await pumpView(t);
    await t.pumpAndSettle();
    expect(offset(t), greaterThan(500));
    expect(onScreen(t, '${marker(29)} comes'), isTrue);
  });

  testWidgets('theme switching changes the text colour, not the text', (
    t,
  ) async {
    await pumpView(t, textColor: const Color(0xFF3B2F22)); // sepia ink
    Color? colourOf() {
      final rt = t.widget<RichText>(
        find.textContaining('${marker(1)} begins', findRichText: true),
      );
      // The root span carries the inherited style; the paragraph's own
      // style (and the colour we set) is on its first child.
      final root = rt.text as TextSpan;
      return (root.children!.first as TextSpan).style?.color;
    }

    expect(colourOf(), const Color(0xFF3B2F22));
    await pumpView(t, textColor: const Color(0xFFE4E1EE)); // night ink
    expect(colourOf(), const Color(0xFFE4E1EE));
    expect(
      find.textContaining('${marker(1)} begins', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets(
    'narrow window uses the full width, wide window a capped column',
    (t) async {
      await pumpView(t, size: const Size(360, 800));
      expect(t.getSize(find.byType(SingleChildScrollView)).width, 360);

      final wide = typo();
      await pumpView(t, size: const Size(1600, 900), typography: wide);
      final w = t.getSize(find.byType(SingleChildScrollView)).width;
      expect(w, wide.maxWidth + 2 * wide.marginDp);
      expect(w, lessThan(1600));
    },
  );

  testWidgets('typography changes leave the spoken position alone', (t) async {
    speaker.sentence = firstUtteranceOf(chapter, 10);
    await pumpView(t);
    final before = speaker.sentence;
    await pumpView(t, typography: typo(size: 26, margin: 3));
    expect(speaker.sentence, before);
    expect(chapter.utterances.length, longChapter().utterances.length);
  });

  testWidgets('the chapter footer shows after the last paragraph', (t) async {
    await pumpView(t, footer: const Text('FOOTER'));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -100000));
    await t.pumpAndSettle();
    expect(find.text('FOOTER'), findsOneWidget);
  });
}
