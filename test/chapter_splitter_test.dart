import 'dart:io';

import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/chapter_splitter.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A paragraph of story long enough to count as real content.
String _prose(String who, int n) =>
    '$who walked along the river for a long time that evening, thinking '
    'about everything that had happened since the spring and about what '
    'might still be waiting for them beyond the old stone bridge ($n).';

List<String> _body(String who, [int count = 3]) =>
    [for (var i = 0; i < count; i++) _prose(who, i)];

void main() {
  group('chapter headings', () {
    test('recognises Chapter N, Part II, Prologue and friends', () {
      for (final h in [
        'Chapter 1',
        'CHAPTER ONE',
        'Chapter 12: The Door',
        'Chapter 12 - The Door',
        'Chapter Twenty-One',
        'Chapter 3 The Bridge',
        'Ch. 7',
        'Part II',
        'Part Two: Winter',
        'Book 3',
        'Episode 14',
        'Prologue',
        'Epilogue: After',
        'అధ్యాయం 3',
        'అధ్యాయము 12 - అడవి',
        '5వ అధ్యాయం',
        'మొదటి అధ్యాయం',
        'ప్రకరణం ౨',
        'ముందుమాట',
      ]) {
        expect(isChapterHeading(h), isTrue, reason: h);
      }
    });

    test('does not mistake ordinary sentences for headings', () {
      for (final s in [
        'Chapter 3 was the hardest one to write.',
        'Part of the plan was to leave early.',
        'Part did it.',
        'Book mild stories before bed.',
        'He read chapter 5 twice and then closed the book.',
        'The introduction took far too long, and nobody read it.',
        '',
        'అధ్యాయం ముగిసింది అని అతను చెప్పాడు.',
      ]) {
        expect(isChapterHeading(s), isFalse, reason: s);
      }
    });
  });

  group('noise', () {
    test('drops page numbers, site name, share buttons and copyright', () {
      final out = cleanNoise([
        'NovelSite',
        'Share this',
        _prose('Arin', 1),
        'Page 34',
        '34',
        'Page 34 of 200',
        '- 35 -',
        'పేజీ 36',
        _prose('Arin', 2),
        'Next Chapter',
        '© 2024 NovelSite. All rights reserved.',
        'www.novelsite.com',
      ], siteNames: {'NovelSite'});
      expect(out, [_prose('Arin', 1), _prose('Arin', 2)]);
    });

    test('drops a running header that repeats, but not repeated dialogue', () {
      final out = cleanNoise([
        for (var i = 0; i < 5; i++) ...['GREAT NOVEL', _prose('Tess', i)],
        'Yes.',
        'Yes.',
        'Yes.',
        'Yes.',
        'Yes.',
      ]);
      expect(out.where((l) => l == 'GREAT NOVEL'), isEmpty);
      expect(out.where((l) => l == 'Yes.').length, 5);
    });

    test('keeps a number that is part of a sentence, and headings', () {
      final out = cleanNoise(['Chapter 5', 'He counted 34 steps.', '2024 was a year.']);
      expect(out, ['Chapter 5', 'He counted 34 steps.', '2024 was a year.']);
    });
  });

  group('splitting by headings', () {
    test('cuts at each Chapter heading and removes the heading line', () {
      final chapters = splitIntoChapters([
        'Chapter 1: The River',
        ..._body('Arin'),
        'Chapter 2: The Bridge',
        ..._body('Tess'),
        'Chapter 3: The Tower',
        ..._body('Bram'),
      ]);
      expect(chapters.map((c) => c.title),
          ['Chapter 1: The River', 'Chapter 2: The Bridge', 'Chapter 3: The Tower']);
      expect(chapters.map((c) => c.paragraphs.length), [3, 3, 3]);
      expect(chapters[1].paragraphs.first, contains('Tess'));
    });

    test('a contents list at the top is not turned into empty chapters', () {
      final chapters = splitIntoChapters([
        'Contents',
        for (var i = 1; i <= 5; i++) 'Chapter $i',
        for (var i = 1; i <= 5; i++) ...['Chapter $i', ..._body('Arin', 2)],
      ]);
      expect(chapters.length, 5);
      expect(chapters.first.title, 'Chapter 1');
      expect(chapters.every((c) => c.paragraphs.length == 2), isTrue);
    });

    test('a part title over a chapter title is joined to it', () {
      final chapters = splitIntoChapters([
        'Part One',
        'Chapter 1',
        ..._body('Arin'),
        'Chapter 2',
        ..._body('Tess'),
      ]);
      expect(chapters.map((c) => c.title), ['Part One: Chapter 1', 'Chapter 2']);
    });

    test('long text before the first heading is kept as an introduction', () {
      final chapters = splitIntoChapters([
        ..._body('Arin', 4),
        'Chapter 1',
        ..._body('Tess'),
        'Chapter 2',
        ..._body('Bram'),
      ], introTitle: 'Great Novel');
      expect(chapters.first.title, 'Great Novel');
      expect(chapters.length, 3);
    });

    test('a short title block before the first heading is dropped', () {
      final chapters = splitIntoChapters([
        'Great Novel',
        'by A. Writer',
        'Chapter 1',
        ..._body('Tess'),
        'Chapter 2',
        ..._body('Bram'),
      ]);
      expect(chapters.length, 2);
      expect(chapters.first.paragraphs.first, contains('Tess'));
    });

    test('a single chapter is not split', () {
      expect(splitIntoChapters(['Chapter 5', ..._body('Arin', 6)]), isEmpty);
      expect(splitIntoChapters(_body('Arin', 6)), isEmpty);
    });

    test('Telugu chapters', () {
      final chapters = splitIntoChapters([
        'అధ్యాయం 1',
        'రాముడు అడవికి వెళ్ళాడు. అక్కడ ఒక పెద్ద చెట్టు కనిపించింది.',
        'అధ్యాయం 2',
        'సీత ఇంట్లో ఉంది. ఆమె రాముడి కోసం ఎదురు చూస్తోంది.',
      ]);
      expect(chapters.map((c) => c.title), ['అధ్యాయం 1', 'అధ్యాయం 2']);
    });
  });

  group('splitting by a table of contents', () {
    test('the contents titles decide the cut points', () {
      final chapters = splitIntoChapters([
        'The River',
        ..._body('Arin'),
        'A Door in the Rain',
        ..._body('Tess'),
        'The Last Tower',
        ..._body('Bram'),
      ], toc: ['The River', 'A Door in the Rain', 'The Last Tower', '↑', '[1]']);
      expect(chapters.map((c) => c.title),
          ['The River', 'A Door in the Rain', 'The Last Tower']);
      expect(chapters.every((c) => c.paragraphs.length == 3), isTrue);
    });

    test('a contents list repeated as text is skipped, the real headings used', () {
      final titles = ['The River', 'A Door in the Rain', 'The Last Tower'];
      final chapters = splitIntoChapters([
        'Table of Contents',
        ...titles,
        for (final t in titles) ...[t, ..._body('Arin', 2)],
      ], toc: titles);
      expect(chapters.length, 3);
      expect(chapters.every((c) => c.paragraphs.length == 2), isTrue);
    });

    test('a menu of unrelated anchors is ignored', () {
      final chapters = splitIntoChapters(
          ['Chapter 1', ..._body('Arin'), 'Chapter 2', ..._body('Tess')],
          toc: ['About', 'Contact us', 'Pricing']);
      // Falls back to the headings.
      expect(chapters.map((c) => c.title), ['Chapter 1', 'Chapter 2']);
    });
  });

  group('whole pages', () {
    late Directory tmp;
    late ChapterExtractor extractor;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('split_test');
      extractor = ChapterExtractor(
          await RecipeStore.open(File(p.join(tmp.path, 'r.json'))), null);
    });
    tearDown(() => tmp.delete(recursive: true));

    String paras(List<String> ps) => ps.map((s) => '<p>$s</p>').join('\n');

    test('a book on one page with a contents list becomes several chapters',
        () async {
      final html = '''
<html><head><title>Great Novel | NovelSite</title></head><body>
<nav><a href="#c1">The River</a> <a href="#c2">A Door in the Rain</a>
<a href="#c3">The Last Tower</a></nav>
<div id="content">
<h2 id="c1">The River</h2>${paras(_body('Arin'))}
<p>Page 34</p>
<h2 id="c2">A Door in the Rain</h2>${paras(_body('Tess'))}
<p>NovelSite</p>
<h2 id="c3">The Last Tower</h2>${paras(_body('Bram'))}
</div></body></html>''';
      final parts = await extractor.extractChapters(
          html, Uri.parse('https://novelsite.com/great-novel'));
      expect(parts.map((c) => c.title),
          ['The River', 'A Door in the Rain', 'The Last Tower']);
      expect(parts.map((c) => c.url.fragment), ['part-1', 'part-2', 'part-3']);
      final text = parts.expand((c) => c.paragraphs).join(' ');
      expect(text, isNot(contains('Page 34')));
      expect(text, isNot(contains('NovelSite')));
      expect(parts[1].paragraphs.first, contains('Tess'));
    });

    test('a book on one page with Chapter headings is split, next link on the last',
        () async {
      final html = '''
<html><head><title>Great Novel - NovelSite</title></head><body>
<div id="content">
<h2>Chapter 1</h2>${paras(_body('Arin'))}
<h2>Chapter 2</h2>${paras(_body('Tess'))}
<h2>Chapter 3</h2>${paras(_body('Bram'))}
</div>
<a href="/great-novel-2">Next Chapter</a>
</body></html>''';
      final parts = await extractor.extractChapters(
          html, Uri.parse('https://novelsite.com/great-novel'));
      expect(parts.map((c) => c.title), ['Chapter 1', 'Chapter 2', 'Chapter 3']);
      expect(parts[0].next, parts[1].url);
      expect(parts[1].previous, parts[0].url);
      expect(parts.last.next.toString(), 'https://novelsite.com/great-novel-2');
    });

    test('an ordinary chapter page stays one chapter, minus the noise', () async {
      final html = '''
<html><head><title>Chapter 4 - Great Novel | NovelSite</title></head><body>
<div id="content"><h1>Chapter 4</h1>
${paras([_prose('Arin', 1), 'Page 12', _prose('Arin', 2), _prose('Arin', 3)])}
</div></body></html>''';
      final parts = await extractor.extractChapters(
          html, Uri.parse('https://novelsite.com/n/4'));
      expect(parts.length, 1);
      expect(parts.single.paragraphs, isNot(contains('Page 12')));
      expect(parts.single.paragraphs.where((l) => l.contains('Arin')).length, 3);
    });

    test('split: false only cleans', () async {
      final html = '''
<html><head><title>Great Novel</title></head><body><div id="content">
<h2>Chapter 1</h2>${paras(_body('Arin'))}
<h2>Chapter 2</h2>${paras(_body('Tess'))}
</div></body></html>''';
      final parts = await extractor.extractChapters(
          html, Uri.parse('https://novelsite.com/x'),
          split: false);
      expect(parts.length, 1);
    });
  });
}
