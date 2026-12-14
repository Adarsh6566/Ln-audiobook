/// Next-link safety (issue #8): loops and self-links stop instead of
/// growing the shelf forever, short/ad pages and paywalls surface a
/// readable error instead of being narrated, out-of-range parts throw
/// instead of reading the wrong chapter, and finished books are not
/// re-downloaded on every open.
library;

import 'dart:io';

import 'package:audiobook/library/library.dart';
import 'package:audiobook/reader/chapter_source.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:audiobook/web/toc_discoverer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String _story(String what, int lines) => [
      for (var i = 0; i < lines; i++)
        '<p>Line $i of $what, long enough to count as real story text for the heuristic.</p>'
    ].join();

String _page(String title, String body, {String? next}) => '''
<html><head><title>$title - Test Novel | Site</title></head><body>
<div id="content">$body</div>
${next == null ? '' : '<a href="$next">Next Chapter</a>'}
</body></html>''';

ExtractedChapter _seed(Uri url, {Uri? next}) => ExtractedChapter(
      url: url,
      title: 'Seed',
      paragraphs: const ['Seed paragraph, long enough to be plausible.'],
      next: next,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: '',
    );

void main() {
  late Directory tmp;
  late Library library;
  late RecipeStore recipes;
  final fetched = <String>[];

  WebChapterSource source(Map<String, String> pages) => WebChapterSource(
        library: library,
        extractor: () async => ChapterExtractor(recipes, null),
        fetch: (url) async {
          fetched.add(url.path);
          return FetchedPage(url, pages[url.path]!);
        },
      );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('chapter_source_test');
    library = await Library.open(tmp);
    recipes = await RecipeStore.open(File(p.join(tmp.path, 'r.json')));
    fetched.clear();
  });

  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tmp.delete(recursive: true);
  });

  test('a next-link loop (A->B->A) stops instead of growing the shelf',
      () async {
    final book = await library.addFromChapter(
        _seed(Uri.parse('https://novel.test/ch0'),
            next: Uri.parse('https://novel.test/ch1')));
    final src = source({
      '/ch0': _page('Chapter 0', _story('chapter 0', 6), next: '/ch1'),
      '/ch1': _page('Chapter 1', _story('chapter 1', 6), next: '/ch0'),
    });
    final ch1 = await src.load(book, 1);
    expect(ch1, isNotNull);
    expect(book.chapters.map((c) => c.url.path), ['/ch0', '/ch1']);

    // Following B's "next" would loop back to A: stop instead.
    // (Chapter 0 came from the shelf cache, so only /ch1 was fetched.)
    final beyond = await src.load(book, 2);
    expect(beyond, isNull);
    expect(book.chapters.map((c) => c.url.path), ['/ch0', '/ch1']);
    expect(fetched, ['/ch1']);
  });

  test('a self-linking next chapter ends the book', () async {
    final book = await library.addFromChapter(
        _seed(Uri.parse('https://novel.test/s0'),
            next: Uri.parse('https://novel.test/s0')));
    final src = source({
      '/s0': _page('Chapter 0', _story('chapter 0', 6), next: '/s0'),
    });
    expect(await src.load(book, 1), isNull);
    expect(book.chapters, hasLength(1));
  });

  test('a too-short page is refused, not narrated', () async {
    final book = await library.addFromChapter(
        _seed(Uri.parse('https://novel.test/t0'),
            next: Uri.parse('https://novel.test/t1')));
    // Extracts fine (three 37-char paragraphs) but totals ~24 words.
    const ad = '<p>Buy things now on sale today only.</p>'
        '<p>Great deals here every single day.</p>'
        '<p>Everything must go this weekend.</p>';
    final src = source({
      '/t0': _page('Chapter 0', _story('chapter 0', 6), next: '/t1'),
      '/t1': _page('Ad', ad),
    });
    await expectLater(
        src.load(book, 1), throwsA(isA<SuspiciousChapterError>()));
    // Nothing was shelved for the bogus page.
    expect(book.chapters.map((c) => c.url.path), ['/t0']);
  });

  test('a paywalled chapter says so instead of narrating the wall', () async {
    final book = await library.addFromChapter(
        _seed(Uri.parse('https://novel.test/p0'),
            next: Uri.parse('https://novel.test/p1')));
    final wall = [
      for (var i = 0; i < 6; i++)
        '<p>Line $i of chapter 1, long enough to count as real story text, but this chapter is locked behind a paywall.</p>'
    ].join();
    final src = source({
      '/p0': _page('Chapter 0', _story('chapter 0', 6), next: '/p1'),
      '/p1': _page('Chapter 1', wall),
    });
    final error = await src.load(book, 1).then<Object?>((_) => null,
        onError: (Object e) => e);
    expect(error, isA<SuspiciousChapterError>());
    expect('$error', contains('locked'));
    expect(book.chapters.map((c) => c.url.path), ['/p0']);
  });

  test('a finished book re-checks for new chapters on every open', () async {
    final book = await library.addFromChapter(
        _seed(Uri.parse('https://novel.test/e0')));
    final src = source({
      '/e0': _page('Chapter 0', _story('chapter 0', 6)),
    });
    // One download per open (the end-of-book re-check): how the shelf
    // learns about newly published chapters. Never a loop, never growth.
    expect(await src.load(book, 1), isNull);
    expect(fetched, ['/e0']);
    expect(await src.load(book, 1), isNull);
    expect(fetched, ['/e0', '/e0']);
    expect(book.chapters, hasLength(1));
  });

  test('an out-of-range part throws instead of reading the wrong chapter',
      () async {
    final page = _page('Many chapters', [
      for (var n = 1; n <= 5; n++)
        '<h2>Chapter $n</h2>${_story('chapter $n', 3)}',
    ].join());
    final book = await library.addFromChapter(ExtractedChapter(
      url: Uri.parse('https://novel.test/multi#part-99'),
      title: 'Part 99',
      paragraphs: const ['x'],
      next: null,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: '',
    ));
    // Force a re-download of the known chapter (no cache hit).
    await File(p.join(tmp.path, 'books', book.id, 'chapter_0.json')).delete();
    final src = source({'/multi': page});
    await expectLater(src.load(book, 0), throwsA(isA<NoStoryFoundError>()));
    expect(book.chapters, hasLength(1));
  });

  group('with a stored chapter index', () {
    String indexPage(int n) => '<html><body><ul>'
        '${[for (var i = 0; i < n; i++) '<li><a href="/c$i">Chapter ${i + 1}</a></li>'].join()}'
        '</ul></body></html>';

    WebChapterSource withToc(Map<String, String> pages) => WebChapterSource(
          library: library,
          extractor: () async => ChapterExtractor(recipes, null),
          fetch: (url) async {
            fetched.add(url.path);
            final html = pages[url.path];
            if (html == null) throw const FetchError('HTTP 404');
            return FetchedPage(url, html);
          },
          toc: TocDiscoverer(fetch: (url) async {
            fetched.add(url.path);
            final html = pages[url.path];
            if (html == null) throw const FetchError('HTTP 404');
            return FetchedPage(url, html);
          }),
          tocRecheck: Duration.zero,
        );

    test('first chapter load discovers the index; later chapters come from it '
        'without following next links', () async {
      final book = await library.addFromChapter(
          _seed(Uri.parse('https://novel.test/novel/c0')));
      final pages = {
        '/novel/c0': _page('Chapter 1', _story('chapter 1', 6)),
        '/novel': indexPage(5).replaceAll('"/c', '"/novel/c'),
        '/novel/c1': _page('Chapter 2', _story('chapter 2', 6)),
      };
      final src = withToc(pages);
      // Chapter 0 is cached from the seed, so open index 1 to trigger
      // a download and the background discovery after it.
      expect(await src.refreshIndex(book), 4);
      expect(book.chapters, hasLength(5));
      expect(book.tocUrl, Uri.parse('https://novel.test/novel'));
      fetched.clear();
      final ch = await src.load(book, 1);
      expect(ch, isNotNull);
      // Straight to /novel/c1: no re-fetch of chapter 0 to find its "next".
      expect(fetched, ['/novel/c1']);
    });

    test('a missing index leaves next-link discovery working', () async {
      final book = await library.addFromChapter(_seed(
          Uri.parse('https://novel.test/z0'),
          next: Uri.parse('https://novel.test/z1')));
      final src = withToc({
        '/z0': _page('Chapter 0', _story('chapter 0', 6), next: '/z1'),
        '/z1': _page('Chapter 1', _story('chapter 1', 6)),
      });
      expect(await src.refreshIndex(book), isNull);
      expect(book.tocUrl, isNull);
      final ch = await src.load(book, 1);
      expect(ch, isNotNull);
      expect(book.chapters.map((c) => c.url.path), ['/z0', '/z1']);
    });

    test('a dead chapter surfaces its error without losing the index',
        () async {
      final book = await library.addFromChapter(
          _seed(Uri.parse('https://novel.test/novel/c0')));
      final src = withToc({
        '/novel': indexPage(3).replaceAll('"/c', '"/novel/c'),
      });
      await src.refreshIndex(book);
      await expectLater(src.load(book, 2), throwsA(isA<FetchError>()));
      expect(book.chapters, hasLength(3));
    });
  });
}
