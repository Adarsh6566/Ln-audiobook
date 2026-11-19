import 'package:audiobook/reader/utterances.dart';
import 'package:audiobook/text/telugu.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

// Pure reading-pipeline logic only: no AppServices, no widgets.
ExtractedChapter _chapter(String title, List<String> paragraphs) =>
    ExtractedChapter(
      url: Uri.parse('https://example.com/chapter-1'),
      title: title,
      paragraphs: paragraphs,
      next: null,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: 'Example',
    );

void main() {
  group('LoadedChapter.build', () {
    test('empty paragraphs build zero utterances (issue #4)', () {
      final chapter = LoadedChapter.build(0, _chapter('', []));
      expect(chapter.paragraphs, isEmpty);
      expect(chapter.utterances, isEmpty);
    });

    test('whitespace-only paragraphs build zero utterances', () {
      final chapter = LoadedChapter.build(0, _chapter('', ['   ', '']));
      expect(chapter.utterances, isEmpty);
    });

    test('utteranceAt maps sentences to their spoken units', () {
      final chapter = LoadedChapter.build(
          0,
          _chapter('Chapter 1', [
            'The quick brown fox jumps. Lazy dogs sleep all day long.',
            'Farewell.',
          ]));
      // The heading is prepended when the text does not open with it, and
      // is spoken on its own.
      expect(chapter.paragraphs.first.sentences, ['Chapter 1']);
      expect(chapter.utterances.length, 3);
      expect(chapter.utteranceAt(0, 0), 0);
      expect(chapter.utteranceAt(1, 0), 1);
      expect(chapter.utteranceAt(1, 1), 2);
      // The one-word last line joins the sentence before it.
      expect(chapter.utteranceAt(2, 0), 2);
      expect(chapter.utterances[2].text, contains('Farewell'));
    });

    test('without a title there is no heading paragraph', () {
      final chapter = LoadedChapter.build(
          0,
          _chapter('', [
            'The quick brown fox jumps. Lazy dogs sleep all day long.',
            'Farewell.',
          ]));
      expect(chapter.paragraphs.length, 2);
      expect(chapter.utterances.length, 2);
      expect(chapter.utteranceAt(0, 0), 0);
      expect(chapter.utteranceAt(0, 1), 1);
      expect(chapter.utteranceAt(1, 0), 1);
    });
  });

  group('teluguShare threshold', () {
    test('English is ~0, Telugu is >0.5', () {
      expect(teluguShare(const ['Hello world.', 'The fox jumps.']), 0);
      expect(
          teluguShare(const [
            'రాముడు అడవికి వెళ్ళాడు.',
            'సీత ఇంట్లో ఉంది.',
          ]),
          greaterThan(0.5));
      expect(teluguShare(const ['Hello.', 'సీత ఇంట్లో ఉంది.']), 0.5);
      expect(teluguShare(const []), 0);
    });
  });
}
