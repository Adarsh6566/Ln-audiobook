import 'package:audiobook/books/ocr_text.dart';
import 'package:audiobook/books/photo_book.dart';
import 'package:flutter_test/flutter_test.dart';

/// A line at row [row] (30 px apart, 20 px tall), from [left] to [right].
OcrLine line(String text, int row,
        {double left = 100, double right = 900, double extraGap = 0}) =>
    OcrLine(text, left, row * 30.0 + extraGap, right, row * 30.0 + 20 + extraGap);

void main() {
  group('paragraphsFromLines', () {
    test('joins wrapped lines and undoes hyphenation', () {
      final paras = paragraphsFromLines([
        line('It was a bright cold day in April, and the', 0),
        line('clocks were striking thir-', 1),
        line('teen. Winston hurried home.', 2, right: 500),
      ]);
      expect(paras, [
        'It was a bright cold day in April, and the clocks were striking '
            'thirteen. Winston hurried home.',
      ]);
    });

    test('an indented line starts a new paragraph', () {
      final paras = paragraphsFromLines([
        line('The first paragraph runs across', 0),
        line('two lines of the page and ends', 1),
        line('Then a second one begins here', 2, left: 160),
        line('and carries on to the margin.', 3),
      ]);
      expect(paras, hasLength(2));
      expect(paras[1], startsWith('Then a second'));
    });

    test('a short line ending a sentence closes the paragraph', () {
      final paras = paragraphsFromLines([
        line('He said nothing more about it.', 0, right: 450),
        line('The rain came down all night long', 1),
        line('and into the morning.', 2, right: 400),
      ]);
      expect(paras, hasLength(2));
    });

    test('a wide vertical gap starts a new paragraph', () {
      final paras = paragraphsFromLines([
        line('Chapter 1', 0, right: 300),
        line('The story begins on a quiet street', 1, extraGap: 40),
        line('where nobody ever came by', 2, extraGap: 40),
      ]);
      expect(paras.first, 'Chapter 1');
      expect(paras, hasLength(2));
    });

    test('lines arrive out of order', () {
      final paras = paragraphsFromLines([
        line('second half of the sentence.', 1),
        line('The first half and the', 0),
      ]);
      expect(paras, ['The first half and the second half of the sentence.']);
    });
  });

  group('joinPages', () {
    test('drops page numbers and stitches a sentence across pages', () {
      final text = joinPages([
        ['She opened the door and saw', '12'],
        ['13', 'nothing at all. The room was empty.', 'A new paragraph.'],
      ]);
      expect(text, [
        'She opened the door and saw nothing at all. The room was empty.',
        'A new paragraph.',
      ]);
    });

    test('a finished sentence at the page end is not joined', () {
      final text = joinPages([
        ['The end of a paragraph.'],
        ['A new one on the next page.'],
      ]);
      expect(text, hasLength(2));
    });

    test('a heading on the next page is never joined', () {
      final text = joinPages([
        ['and so it went on'],
        ['Chapter 4', 'Morning came.'],
      ]);
      expect(text, ['and so it went on', 'Chapter 4', 'Morning came.']);
    });
  });

  test('paragraphsFromText splits at blank lines', () {
    expect(paragraphsFromText('One line\nwrapped.\n\n  \nTwo.'),
        ['One line wrapped.', 'Two.']);
  });

  group('chaptersFromPhotos', () {
    test('no headings: one chapter with the fallback title', () {
      final ch = chaptersFromPhotos(['Some text.', 'More text.'], 'Part 1');
      expect(ch.single.title, 'Part 1');
      expect(ch.single.paragraphs, hasLength(2));
    });

    test('a leading heading names the single chapter', () {
      final ch = chaptersFromPhotos(['Chapter 7', 'Text.'], 'Part 1');
      expect(ch.single.title, 'Chapter 7');
      expect(ch.single.paragraphs, ['Text.']);
    });

    test('several headings: one chapter each', () {
      final ch = chaptersFromPhotos(
          ['Chapter 1', 'First.', 'Chapter 2', 'Second.'], 'Part 1');
      expect([for (final c in ch) c.title], ['Chapter 1', 'Chapter 2']);
    });
  });
}
