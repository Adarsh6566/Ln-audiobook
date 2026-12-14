/// Chapter-index discovery on HTML fixtures (no network): a small index, a
/// paginated one, a JS-less 1000+ entry one, a newest-first one, malformed
/// pages, dead pages mid-pagination, and merging into a book without
/// disturbing progress.
library;

import 'dart:io';

import 'package:audiobook/library/library.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:audiobook/web/toc_discoverer.dart';
import 'package:flutter_test/flutter_test.dart';

final _base = Uri.parse('https://novels.example/novel/big-story/');

String _chapterLinks(int from, int to, {bool reverse = false}) {
  final items = [
    for (var i = from; i <= to; i++)
      '<li><a href="/novel/big-story/chapter-$i">Chapter $i: Title $i</a></li>'
  ];
  return (reverse ? items.reversed : items).join('\n');
}

String _index(String list, {String extra = ''}) => '''
<html><head><title>Big Story</title></head><body>
<nav><a href="/">Home</a><a href="/genres">Genres</a><a href="/login">Login</a></nav>
<h1>Big Story</h1>
<ul class="chapters">$list</ul>
$extra
<footer><a href="/about">About</a></footer>
</body></html>''';

void main() {
  test('reads a small index in order, with numbers, ignoring site chrome', () {
    final e = parseTocEntries(_index(_chapterLinks(1, 12)), _base);
    expect(e, hasLength(12));
    expect(e.first.title, 'Chapter 1: Title 1');
    expect(e.first.number, 1);
    expect(e.last.url.path, '/novel/big-story/chapter-12');
    expect(e.map((x) => x.url.path).toSet(), hasLength(12));
  });

  test('a newest-first list is put back in reading order', () {
    final e = orderEntries(
        parseTocEntries(_index(_chapterLinks(1, 20, reverse: true)), _base));
    expect(e.map((x) => x.number), [for (var i = 1; i <= 20; i++) i]);
  });

  test('duplicates collapse and missing numbers are tolerated', () {
    final html = _index('''
<li><a href="/novel/big-story/prologue">Prologue</a></li>
<li><a href="/novel/big-story/chapter-1">Chapter 1</a></li>
<li><a href="/novel/big-story/chapter-1/">Chapter 1 again</a></li>
<li><a href="/novel/big-story/chapter-2#comments">Chapter 2</a></li>
<li><a href="/novel/big-story/interlude-a">Interlude</a></li>''');
    final e = orderEntries(parseTocEntries(html, _base));
    expect(e.map((x) => x.title),
        ['Prologue', 'Chapter 1', 'Chapter 2', 'Interlude']);
    expect(e.first.number, isNull);
    expect(e[2].number, 2);
  });

  test('titles that start with Next/First are chapters, not navigation', () {
    final html = _index(
        '<li><a href="/n/c1">Next Door Neighbour</a></li>'
        '<li><a href="/n/c2">First Blood</a></li>'
        '<li><a href="/n/c3">Last Stand</a></li>');
    expect(parseTocEntries(html, _base), hasLength(3));
  });

  test('reads a JSON-LD item list', () {
    const html = '''<html><head><script type="application/ld+json">
{"@type":"ItemList","itemListElement":[
 {"@type":"ListItem","position":1,"url":"/n/a","name":"Chapter 1"},
 {"@type":"ListItem","position":2,"url":"/n/b","name":"Chapter 2"},
 {"@type":"ListItem","position":3,"url":"/n/c","name":"Chapter 3"}]}
</script></head><body>nothing visible</body></html>''';
    final e = parseTocEntries(html, _base);
    expect(e.map((x) => x.number), [1, 2, 3]);
  });

  test('malformed or empty pages give no entries instead of throwing', () {
    expect(parseTocEntries('', _base), isEmpty);
    expect(parseTocEntries('<ul><li><a href=', _base), isEmpty);
    expect(parseTocEntries('<a href="::bad::">x</a><a>y</a>', _base), isEmpty);
    expect(
        parseTocEntries(
            '<script type="application/ld+json">{oops</script>', _base),
        isEmpty);
    expect(parseTocPages('<<<', _base), isEmpty);
  });

  test('finds pagination: rel=next and pager links, not the page itself', () {
    final html = _index(_chapterLinks(1, 5), extra: '''
<link rel="next" href="?page=2">
<div class="pagination"><a href="?page=1">1</a><a href="?page=2">2</a>
<a href="?page=3">3</a><a href="/other/thing">Other</a></div>''');
    final pages = parseTocPages(html, Uri.parse('${_base}?page=1'));
    expect(pages.map((u) => u.query), containsAll(['page=2', 'page=3']));
    expect(pages.any((u) => u.path == '/other/thing'), isFalse);
  });

  test('walks a paginated index and survives a dead page in the middle',
      () async {
    final pages = <String, String>{
      for (var p = 1; p <= 5; p++)
        '?page=$p': _index(_chapterLinks((p - 1) * 20 + 1, p * 20),
            extra: '<div class="pagination">'
                '${[for (var q = 1; q <= 5; q++) '<a href="?page=$q">$q</a>'].join()}'
                '</div>'),
    };
    final seen = <String>[];
    final d = TocDiscoverer(fetch: (u) async {
      seen.add(u.query);
      if (u.query == 'page=3') throw const FetchError('HTTP 500');
      return FetchedPage(u, pages['?${u.query}']!);
    });
    final r = await d.discover(Uri.parse('${_base}?page=1'));
    expect(r.entries, hasLength(80));
    expect(r.hasProblems, isTrue);
    expect(r.problems.single, contains('page=3'));
    expect(seen.toSet(), hasLength(5), reason: 'each page once, no loop');
  });

  test('a pager that loops back or never ends stops at the page cap', () async {
    var n = 0;
    final d = TocDiscoverer(maxPages: 6, fetch: (u) async {
      n++;
      final p = int.parse(u.queryParameters['page'] ?? '1');
      return FetchedPage(
          u,
          _index(_chapterLinks(p * 10, p * 10 + 9),
              extra: '<link rel="next" href="?page=${p + 1}">'));
    });
    final r = await d.discover(Uri.parse('${_base}?page=1'));
    expect(n, 6);
    expect(r.entries.length, 60);
  });

  test('a JS-less index with 1200 chapters parses fast and complete', () {
    final sw = Stopwatch()..start();
    final e = orderEntries(parseTocEntries(_index(_chapterLinks(1, 1200)), _base));
    expect(e, hasLength(1200));
    expect(e.last.number, 1200);
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });

  test('uses the browser when the plain page has no list (JS-rendered)',
      () async {
    final d = TocDiscoverer(
      fetch: (u) async => FetchedPage(u, '<html><body><div id="app"></div></body></html>'),
      browserFetch: (u) async => FetchedPage(u, _index(_chapterLinks(1, 9))),
    );
    final r = await d.discover(_base);
    expect(r.entries, hasLength(9));
  });

  test('falls back to the browser when the site blocks plain downloads',
      () async {
    final d = TocDiscoverer(
      fetch: (u) async => throw SiteBlockedError(u, 403),
      browserFetch: (u) async => FetchedPage(u, _index(_chapterLinks(1, 9))),
    );
    expect((await d.discover(_base)).entries, hasLength(9));
  });

  test('finds the index from a chapter: link first, then parent folders',
      () async {
    final chapter = Uri.parse('https://novels.example/novel/big-story/chapter-3');
    final html = _index(_chapterLinks(1, 30));
    final asked = <String>[];
    final d = TocDiscoverer(fetch: (u) async {
      asked.add(u.path);
      if (u.path == '/novel/big-story') return FetchedPage(u, html);
      throw const FetchError('HTTP 404');
    });
    final r = await d.discoverFromChapter(chapter,
        chapterHtml: '<a href="/missing">Table of Contents</a>');
    expect(r, isNotNull);
    expect(r!.entries, hasLength(30));
    expect(asked.first, '/missing');
  });

  test('gives up (null) when no candidate looks like an index', () async {
    final d = TocDiscoverer(
        fetch: (u) async => FetchedPage(u, '<html><body><p>hello</p></body></html>'));
    expect(
        await d.discoverFromChapter(Uri.parse('https://x.example/a/b/chapter-1')),
        isNull);
  });

  test('the AI helper may only supply a link', () async {
    final html = _index(_chapterLinks(1, 25));
    final d = TocDiscoverer(fetch: (u) async {
      if (u.path == '/ai/toc') return FetchedPage(u, html);
      return FetchedPage(u, '<html></html>');
    });
    final r = await d.discoverFromChapter(
        Uri.parse('https://novels.example/zzz/chapter-1'),
        askAiForLink: () async => Uri.parse('https://novels.example/ai/toc'));
    expect(r?.entries, hasLength(25));
  });

  group('applyToc', () {
    late Library lib;
    setUp(() async {
      lib = await Library.open(Directory.systemTemp.createTempSync('toc_lib'));
    });

    Book bookWith(int n) => Book(
          id: 'b',
          title: 'Big Story',
          chapters: [
            for (var i = 1; i <= n; i++)
              ChapterRef(Uri.parse('https://novels.example/novel/big-story/chapter-$i'),
                  'Chapter $i'),
          ],
        );

    List<TocEntry> entries(int n) => [
          for (var i = 1; i <= n; i++)
            TocEntry(Uri.parse('https://novels.example/novel/big-story/chapter-$i'),
                'Chapter $i: Title $i', i),
        ];

    test('appends new chapters and keeps progress, marks and indexes',
        () async {
      final book = bookWith(3)
        ..chapterIndex = 1
        ..sentenceIndex = 9
        ..marks[0] = (sentence: 4, total: 10);
      final added = await lib.applyToc(book, _base, entries(50));
      expect(added, 47);
      expect(book.chapters, hasLength(50));
      expect(book.chapterIndex, 1);
      expect(book.sentenceIndex, 9);
      expect(book.marks[0], (sentence: 4, total: 10));
      expect(book.chapters[2].url.path, endsWith('chapter-3'));
      expect(book.chapters[49].number, 50);
      expect(book.tocUrl, _base);
      // Refresh with two more: only those are added.
      expect(await lib.applyToc(book, _base, entries(52)), 2);
      expect(await lib.applyToc(book, _base, entries(52)), 0);
    });

    test('an index that shares no chapter with the book is ignored', () async {
      final book = bookWith(2);
      final other = [
        TocEntry(Uri.parse('https://elsewhere.example/a'), 'A', 1),
        TocEntry(Uri.parse('https://elsewhere.example/b'), 'B', 2),
      ];
      expect(await lib.applyToc(book, _base, other), 0);
      expect(book.chapters, hasLength(2));
      expect(book.tocUrl, isNull);
    });

    test('the index survives a save and reload', () async {
      final book = bookWith(2);
      await lib.applyToc(book, _base, entries(10));
      final json = Book.fromJson(book.toJson());
      expect(json.chapters, hasLength(10));
      expect(json.tocUrl, _base);
      expect(json.chapters.last.number, 10);
      expect(json.tocCheckedAt, isNotNull);
    });
  });
}
