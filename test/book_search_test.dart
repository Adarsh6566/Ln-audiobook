import 'dart:typed_data';

import 'package:audiobook/search/ai_web_search.dart';
import 'package:audiobook/search/book_download.dart';
import 'package:audiobook/search/book_search.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

Future<FetchedPage> _noFetch(Uri u) => throw StateError('not expected');

const _gutenberg = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:opds="http://opds-spec.org/2010/catalog">
<title>Books: pride prejudice</title>
<entry><id>https://www.gutenberg.org/ebooks/search.opds/?sort_order=downloads</id>
<title>Sort by popularity</title><content type="text">Navigation</content></entry>
<entry><id>https://www.gutenberg.org/ebooks/1342.opds</id>
<title>Pride and Prejudice</title><content type="text">Jane Austen</content></entry>
<entry><id>https://www.gutenberg.org/ebooks/42671.opds</id>
<title>Pride and Prejudice</title><content type="text"></content></entry>
</feed>''';

const _standard = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/elements/1.1/">
<entry><title>Pride and Prejudice</title>
<author><name>Jane Austen</name></author><dc:language>en-GB</dc:language>
<link href="https://se.example/cover-thumbnail.jpg" rel="http://opds-spec.org/image/thumbnail" type="image/jpeg"/>
<link href="https://se.example/p.epub?source=feed" rel="http://opds-spec.org/acquisition/open-access" type="application/epub+zip"/>
<link href="https://se.example/p.kepub.epub" rel="http://opds-spec.org/acquisition/open-access" type="application/kepub+zip"/>
</entry>
<entry><title>No epub here</title></entry>
</feed>''';

final _client = http.Client();

SearchHit _online(String title, {String source = 'lightnovel.to'}) => SearchHit(
    title: title,
    source: source,
    firstChapter: () async => Uri.parse('https://x/'));

SearchHit _download(String title, {String? author, String source = 'SE'}) =>
    SearchHit(
        title: title,
        author: author,
        source: source,
        downloadUrl: Uri.parse('https://x/$title.epub'));

void main() {
  group('lightnovel.to', () {
    const search = '''<div><a class="ln-ncard group block" href="/novel/shadow-slave"><div>
      <img src="https://lightnovel.to/uploads/novel-covers/shadow-slave_thumb.webp" alt="Shadow Slave"></div>
      <h3 class="mt-2.5">Shadow Slave</h3><p class="mt-1">3,242<!-- --> chapters</p></a>
      <a class="ln-ncard group block" href="/novel/shadow-slave-error"><div></div>
      <h3>Shadow Slave: Error</h3><p>12 chapters</p></a>
      <a class="ln-ncard" href="/novel/shadow-slave"><h3>Shadow Slave</h3></a></div>''';

    test('search results', () {
      final hits = parseLightNovelSearch(
          search, Uri.parse('https://lightnovel.to/search?q=shadow'), _noFetch);
      expect(hits.map((h) => h.title), ['Shadow Slave', 'Shadow Slave: Error']);
      expect(hits.first.note, '3,242 chapters');
      expect(hits.first.coverUrl, isNotNull);
      expect(hits.first.isDownload, isFalse);
    });

    test('first chapter is the lowest numbered one linked', () {
      const page = '''<a href="/novel/shadow-slave/chapter-3235">newest</a>
        <a href="/novel/shadow-slave/chapter-1">1</a>
        <a href="/novel/shadow-slave/chapter-2">2</a>
        <a href="/novel/shadow-slave">about</a>''';
      expect(
          '${lightNovelFirstChapter(page, Uri.parse('https://lightnovel.to/novel/shadow-slave'))}',
          'https://lightnovel.to/novel/shadow-slave/chapter-1');
      expect(lightNovelFirstChapter('<p>none</p>', Uri.parse('https://x.com/')),
          isNull);
    });

    test('choosing a result looks up its first chapter', () async {
      final hits = parseLightNovelSearch(
          search, Uri.parse('https://lightnovel.to/search?q=x'), (u) async {
        expect('$u', 'https://lightnovel.to/novel/shadow-slave');
        return FetchedPage(u, '<a href="/novel/shadow-slave/chapter-1">1</a>');
      });
      expect('${await hits.first.firstChapter!()}',
          'https://lightnovel.to/novel/shadow-slave/chapter-1');
    });
  });

  group('free libraries', () {
    test('Gutenberg: keeps books, skips navigation entries', () {
      final hits = parseGutenbergFeed(_gutenberg);
      expect(hits, hasLength(2));
      expect(hits.first.author, 'Jane Austen');
      expect(hits.last.author, isNull);
      expect('${hits.first.downloadUrl}',
          'https://www.gutenberg.org/ebooks/1342.epub.noimages');
      expect(hits.first.isDownload, isTrue);
    });

    test('Gutenberg: a download count is not an author', () {
      final hits = parseGutenbergFeed('''<feed xmlns="http://www.w3.org/2005/Atom">
<entry><id>https://www.gutenberg.org/ebooks/5.opds</id><title>Collection</title>
<content type="text">1,174 downloads</content></entry></feed>''');
      expect(hits.single.author, isNull);
    });

    test('Standard Ebooks: first epub, cover, language', () {
      final hits = parseStandardEbooksFeed(_standard);
      expect(hits, hasLength(1));
      expect(hits.single.author, 'Jane Austen');
      expect(hits.single.language, 'en');
      expect('${hits.single.downloadUrl}', 'https://se.example/p.epub?source=feed');
      expect('${hits.single.coverUrl}', 'https://se.example/cover-thumbnail.jpg');
    });

    test('Wikisource: whole works only, EPUB export address', () {
      const json = '{"query":{"search":['
          '{"title":"Pride and Prejudice (1817)"},'
          '{"title":"Pride and Prejudice (1817)/Chapter 1"},'
          '{"title":"వేమన"}]}}';
      final hits = parseWikisourceSearch(json, 'te');
      expect(hits.map((h) => h.title), ['Pride and Prejudice (1817)', 'వేమన']);
      final u = hits.last.downloadUrl!;
      expect(u.host, 'ws-export.wmcloud.org');
      expect(u.queryParameters,
          {'lang': 'te', 'page': 'వేమన', 'format': 'epub-3'});
    });

    test('Telugu queries go to Telugu Wikisource only', () {
      expect(downloadSourcesFor('వేమన', _client), hasLength(1));
      expect(downloadSourcesFor('dune', _client), hasLength(3));
    });

    test('looksLikeEpub and file names', () {
      expect(looksLikeEpub(Uint8List.fromList([0x50, 0x4B, 3, 4, 0])), isTrue);
      expect(looksLikeEpub(Uint8List.fromList('<html>...'.codeUnits)), isFalse);
      expect(epubFileName('A/B: "C"?'), 'A B C.epub');
      expect(epubFileName('///'), 'Book.epub');
    });
  });

  group('matching', () {
    test('every word of the query must be in the title', () {
      expect(matchesQuery('Mother of Learning', 'mother of learning'), isTrue);
      expect(matchesQuery('Shadow Slave: Error', 'shadow slave'), isTrue);
      expect(matchesQuery('The Shadow Knight', 'shadow slave'), isFalse);
      expect(matchesQuery('Anything', '  '), isFalse);
    });

    test('best matches: exact title, then prefix, then the rest', () {
      final hits = [
        _online('A Fanfic of Shadow Slave'),
        _online('Shadow Slave: Error'),
        _online('Shadow Slave'),
        _online('Unrelated Novel'),
      ];
      expect(bestMatches(hits, 'shadow slave').map((h) => h.title),
          ['Shadow Slave', 'Shadow Slave: Error', 'A Fanfic of Shadow Slave']);
    });
  });

  group('findBook', () {
    test('novel on the site: only the site is searched', () async {
      final site = _Fake('lightnovel.to', [_online('Shadow Slave')]);
      final lib = _Fake('SE', [_download('Shadow Slave')]);
      final r = await findBook('shadow slave', site, [lib]);
      expect(r.online.single.title, 'Shadow Slave');
      expect(r.downloads, isEmpty);
      expect(r.rerouted, isFalse);
      expect(lib.asked, isFalse);
    });

    test('near misses only: reroutes to free downloads', () async {
      final site = _Fake('lightnovel.to', [_online('Totally Different')]);
      final lib = _Fake('SE', [_download('Pride and Prejudice')]);
      final r = await findBook('pride and prejudice', site, [lib]);
      expect(r.online, isEmpty);
      expect(r.downloads.single.title, 'Pride and Prejudice');
      expect(r.rerouted, isTrue);
    });

    test('downloads: real matches only, or everything if none match', () async {
      final site = _Fake('lightnovel.to', const []);
      final mixed = _Fake('SE', [
        _download('Unrelated Anthology'),
        _download('Dune'),
      ]);
      expect((await findBook('dune', site, [mixed])).downloads.map((h) => h.title),
          ['Dune']);
      final loose = _Fake('SE', [_download('Anthology One'), _download('Two')]);
      expect((await findBook('dune', site, [loose])).downloads, hasLength(2));
    });

    test('site down: reroutes and reports the failure', () async {
      final site = _Fake('lightnovel.to', const [], fail: true);
      final lib = _Fake('SE', [_download('Dune')]);
      final r = await findBook('dune', site, [lib]);
      expect(r.downloads, hasLength(1));
      expect(r.rerouted, isTrue);
      expect(r.failures.keys, ['lightnovel.to']);
    });

    test('nowhere: empty result', () async {
      final r = await findBook('zzz', _Fake('a', const []), [_Fake('b', const [])]);
      expect(r.isEmpty, isTrue);
      expect(r.rerouted, isTrue);
    });
  });

  group('AI results', () {
    test('reads the JSON at the end of the answer', () {
      final hits = parseAiResults('I looked around.\n'
          '{"results":[{"title":"Story","author":"A","site":"Scribble Hub",'
          '"url":"https://www.scribblehub.com/read/1-s/chapter/2/",'
          '"is_first_chapter":true,"note":"Official"},'
          '{"title":"Bad","url":"javascript:alert(1)"},'
          '{"title":"","url":"https://x.com/a"}]}');
      expect(hits, hasLength(1));
      expect(hits.single.source, 'Scribble Hub');
      expect(hits.single.note, 'Official');
      expect(hits.single.needsReview, isTrue);
    });

    test('empty or garbled answers give no results', () {
      expect(parseAiResults('Nothing found.'), isEmpty);
      expect(parseAiResults('{"results":[]}'), isEmpty);
      expect(parseAiResults('{"results": [oops}'), isEmpty);
    });

    test('site name falls back to the host', () {
      final hits = parseAiResults(
          '{"results":[{"title":"T","url":"https://www.example.org/ch1"}]}');
      expect(hits.single.source, 'example.org');
      expect(hits.single.firstChapter!(),
          completion(Uri.parse('https://www.example.org/ch1')));
    });
  });

  test('searchAll: one failing source does not hide the others', () async {
    final r = await searchAll(
        'x', [_Fake('Ok', [_online('Found')]), _Fake('Broken', const [], fail: true)]);
    expect(r.hits.single.title, 'Found');
    expect(r.failures.keys, ['Broken']);
  });

  test('dedupe keeps the first copy of a repeated book', () {
    final a = _download('Pride and Prejudice', author: 'Jane Austen', source: 'A');
    final b = _download('PRIDE and prejudice', author: 'jane austen', source: 'B');
    final c = _download('Pride and Prejudice', author: 'Other', source: 'C');
    expect(dedupe([a, b, c]).map((h) => h.source), ['A', 'C']);
  });
}

class _Fake implements BookSource {
  @override
  final String name;
  final List<SearchHit> hits;
  final bool fail;
  bool asked = false;

  _Fake(this.name, this.hits, {this.fail = false});

  @override
  Future<List<SearchHit>> search(String q) async {
    asked = true;
    if (fail) throw const SearchError('boom');
    return hits;
  }
}
