/// Finds a novel by name. The first place asked is lightnovel.to, an index
/// of web and light novels whose pages carry one chapter each with a "next"
/// link: a match there is read online, chapter by chapter. When the novel
/// is not there, the search goes on to free libraries that give books away
/// (Standard Ebooks, Project Gutenberg, Wikisource) whose EPUB files can be
/// downloaded and imported.
library;

import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../web/page_fetcher.dart';

/// Wikimedia asks automated clients to name themselves.
const searchUserAgent = 'AudiobookApp/0.5 (personal e-book reader)';

class SearchHit {
  final String title;
  final String? author;

  /// e.g. "en", "te", when the source says.
  final String? language;

  /// Shown on the result: the site it was found on.
  final String source;
  final Uri? coverUrl;

  /// A whole-book file (EPUB) to download. Null for a novel read online.
  final Uri? downloadUrl;

  /// Where the story's first chapter is, for a novel read online. Finding
  /// it may need a page load, so it is looked up only when the hit is
  /// chosen.
  final Future<Uri> Function()? firstChapter;

  /// The novel's own page, where its chapter list is read, when the source
  /// knows it.
  final Uri? indexUrl;

  /// A line about the hit, e.g. how many chapters it has.
  final String? note;

  /// True for a site the AI suggested: it is opened in the "add link"
  /// screen, which shows what will be read before anything is saved.
  final bool needsReview;

  const SearchHit({
    required this.title,
    required this.source,
    this.author,
    this.language,
    this.coverUrl,
    this.downloadUrl,
    this.firstChapter,
    this.indexUrl,
    this.note,
    this.needsReview = false,
  });

  bool get isDownload => downloadUrl != null;
}

class SearchError implements Exception {
  final String message;

  const SearchError(this.message);

  @override
  String toString() => message;
}

abstract interface class BookSource {
  String get name;

  Future<List<SearchHit>> search(String query);
}

Future<String> _get(http.Client client, Uri url) async {
  final http.Response r;
  try {
    r = await client.get(url, headers: {
      'User-Agent': searchUserAgent,
    }).timeout(const Duration(seconds: 25));
  } on Exception catch (e) {
    throw SearchError('Could not reach ${url.host} ($e).');
  }
  if (r.statusCode != 200) {
    throw SearchError('${url.host} answered HTTP ${r.statusCode}.');
  }
  return utf8.decode(r.bodyBytes, allowMalformed: true);
}

/// The text of the first child of [e] called [name] (namespace ignored).
String? _child(XmlElement e, String name) {
  for (final c in e.childElements) {
    if (c.localName == name) return c.innerText.trim();
  }
  return null;
}

// ── lightnovel.to (read online) ──────────────────────────────────────────

/// A big index of web and light novels (translations included), read a
/// chapter per page with a "next" link. Search is a plain GET and the pages
/// are ordinary HTML, so they come through [fetch] without a browser.
class LightNovelSource implements BookSource {
  static final _site = Uri.parse('https://lightnovel.to/');

  final Future<FetchedPage> Function(Uri) fetch;

  LightNovelSource(this.fetch);

  @override
  String get name => 'lightnovel.to';

  @override
  Future<List<SearchHit>> search(String query) async {
    final page = await fetch(_site.replace(path: '/search', queryParameters: {
      'q': query,
    }));
    return parseLightNovelSearch(page.html, page.url, fetch);
  }
}

final _chaptersCount = RegExp(r'^[\d,]+\s+chapters?$');

List<SearchHit> parseLightNovelSearch(
    String source, Uri base, Future<FetchedPage> Function(Uri) fetch) {
  final doc = html.parse(source);
  final hits = <SearchHit>[];
  final seen = <String>{};
  for (final card in doc.querySelectorAll('a.ln-ncard')) {
    final href = card.attributes['href'];
    final title = card.querySelector('h3')?.text.trim() ?? '';
    if (href == null || title.isEmpty || !seen.add(href)) continue;
    final novel = base.resolve(href);
    final img = card.querySelector('img')?.attributes['src'];
    final chapters = card
        .querySelectorAll('p')
        .map((p) => p.text.trim())
        .where(_chaptersCount.hasMatch)
        .firstOrNull;
    hits.add(SearchHit(
      title: title,
      source: 'lightnovel.to',
      note: chapters,
      coverUrl: img == null ? null : base.resolve(img),
      indexUrl: novel,
      firstChapter: () async {
        final page = await fetch(novel);
        final first = lightNovelFirstChapter(page.html, page.url);
        if (first == null) {
          throw const SearchError('This novel has no chapters yet.');
        }
        return first;
      },
    ));
  }
  return hits;
}

final _chapterNumber = RegExp(r'/chapter-(\d+)');

/// The lowest-numbered chapter linked from a novel's page (which also links
/// the newest ones). Null when the page links no chapters.
Uri? lightNovelFirstChapter(String source, Uri base) {
  final doc = html.parse(source);
  Uri? best;
  var bestNumber = -1;
  for (final a in doc.querySelectorAll('a[href*="/chapter-"]')) {
    final href = a.attributes['href']!;
    final n = int.tryParse(_chapterNumber.firstMatch(href)?[1] ?? '');
    if (n != null && (best == null || n < bestNumber)) {
      best = base.resolve(href);
      bestNumber = n;
    }
  }
  return best;
}

// ── Project Gutenberg (download) ─────────────────────────────────────────

class GutenbergSource implements BookSource {
  final http.Client client;

  GutenbergSource(this.client);

  @override
  String get name => 'Project Gutenberg';

  @override
  Future<List<SearchHit>> search(String query) async {
    final url = Uri.https('www.gutenberg.org', '/ebooks/search.opds/',
        {'query': query});
    return parseGutenbergFeed(await _get(client, url));
  }
}

final _gutenbergId = RegExp(r'/ebooks/(\d+)\.opds$');

/// Results from Gutenberg's OPDS search. Its feed mixes books with
/// navigation entries ("sort by…"); only entries naming a book id are kept.
List<SearchHit> parseGutenbergFeed(String xml) {
  final doc = XmlDocument.parse(xml);
  final hits = <SearchHit>[];
  for (final entry in doc.findAllElements('entry')) {
    final id = _gutenbergId.firstMatch(_child(entry, 'id') ?? '')?[1];
    final title = _child(entry, 'title');
    if (id == null || title == null || title.isEmpty) continue;
    var author = _child(entry, 'content');
    // Collections show a download count where the author would be.
    if (author != null && RegExp(r'^\d[\d,]* downloads$').hasMatch(author)) {
      author = null;
    }
    hits.add(SearchHit(
      title: title,
      author: author == null || author.isEmpty ? null : author,
      source: 'Project Gutenberg',
      coverUrl: Uri.parse(
          'https://www.gutenberg.org/cache/epub/$id/pg$id.cover.small.jpg'),
      // Pictures don't matter when listening, and make the file 40× bigger.
      downloadUrl: Uri.parse('https://www.gutenberg.org/ebooks/$id.epub.noimages'),
    ));
  }
  return hits;
}

// ── Standard Ebooks (download) ───────────────────────────────────────────

class StandardEbooksSource implements BookSource {
  final http.Client client;

  StandardEbooksSource(this.client);

  @override
  String get name => 'Standard Ebooks';

  @override
  Future<List<SearchHit>> search(String query) async {
    final url = Uri.https(
        'standardebooks.org', '/feeds/opds/all', {'query': query});
    return parseStandardEbooksFeed(await _get(client, url));
  }
}

List<SearchHit> parseStandardEbooksFeed(String xml) {
  final doc = XmlDocument.parse(xml);
  final hits = <SearchHit>[];
  for (final entry in doc.findAllElements('entry')) {
    final title = _child(entry, 'title');
    if (title == null) continue;
    String? author;
    for (final a in entry.childElements.where((c) => c.localName == 'author')) {
      author = _child(a, 'name');
      break;
    }
    Uri? epub, cover;
    for (final link in entry.childElements.where((c) => c.localName == 'link')) {
      final href = link.getAttribute('href');
      if (href == null) continue;
      final rel = link.getAttribute('rel') ?? '';
      final type = link.getAttribute('type') ?? '';
      // The first EPUB listed is the "recommended compatible" one.
      if (epub == null && type == 'application/epub+zip' &&
          rel.contains('acquisition')) {
        epub = Uri.parse(href);
      } else if (rel.endsWith('image/thumbnail')) {
        cover = Uri.parse(href);
      }
    }
    if (epub == null) continue;
    hits.add(SearchHit(
      title: title,
      author: author,
      language: _child(entry, 'language')?.split('-').first,
      source: 'Standard Ebooks',
      coverUrl: cover,
      downloadUrl: epub,
    ));
  }
  return hits;
}

// ── Wikisource (download) ────────────────────────────────────────────────

/// Wikisource in one language. Its books are exported as EPUB by the
/// Wikimedia "WS Export" tool, which assembles them on request (slow:
/// often half a minute).
class WikisourceSource implements BookSource {
  final http.Client client;
  final String lang;

  WikisourceSource(this.client, this.lang);

  @override
  String get name => 'Wikisource';

  @override
  Future<List<SearchHit>> search(String query) async {
    final url = Uri.https('$lang.wikisource.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'srnamespace': '0',
      'srlimit': '20',
      'format': 'json',
      'formatversion': '2',
    });
    return parseWikisourceSearch(await _get(client, url), lang);
  }
}

/// Keeps whole works: a title with "/" is one chapter of a work
/// ("Pride and Prejudice (1817)/Chapter 1").
List<SearchHit> parseWikisourceSearch(String json, String lang) {
  final results =
      ((jsonDecode(json) as Map)['query'] as Map?)?['search'] as List? ?? [];
  return [
    for (final r in results.cast<Map>())
      if (!(r['title'] as String).contains('/'))
        SearchHit(
          title: r['title'] as String,
          language: lang,
          source: 'Wikisource',
          downloadUrl: Uri.https('ws-export.wmcloud.org', '/', {
            'lang': lang,
            'page': r['title'] as String,
            'format': 'epub-3',
          }),
        ),
  ].take(8).toList();
}

final _telugu = RegExp(r'[ఀ-౿]');

/// The free libraries worth asking for [query]: Telugu text is looked up on
/// Telugu Wikisource only (the other libraries have no Telugu books).
List<BookSource> downloadSourcesFor(String query, http.Client client) {
  if (_telugu.hasMatch(query)) return [WikisourceSource(client, 'te')];
  return [
    StandardEbooksSource(client),
    GutenbergSource(client),
    WikisourceSource(client, 'en'),
  ];
}

// ── Searching ────────────────────────────────────────────────────────────

class SearchResults {
  final List<SearchHit> hits;

  /// Sources that failed, with why: shown, but they don't hide the rest.
  final Map<String, String> failures;

  const SearchResults(this.hits, this.failures);
}

/// Asks every source at once; one slow or broken site doesn't stop the rest.
Future<SearchResults> searchAll(String query, List<BookSource> sources,
    {Duration timeout = const Duration(seconds: 45)}) async {
  final failures = <String, String>{};
  final lists = await Future.wait([
    for (final s in sources)
      s.search(query).timeout(timeout).catchError((Object e) {
        failures[s.name] =
            e is TimeoutException ? 'took too long to answer' : '$e';
        return <SearchHit>[];
      }),
  ]);
  return SearchResults(dedupe([for (final l in lists) ...l]), failures);
}

String _key(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Drops repeats of the same book, keeping the first (so the order sources
/// were asked in decides which copy stays).
List<SearchHit> dedupe(List<SearchHit> hits) {
  final seen = <String>{};
  return [
    for (final h in hits)
      if (seen.add('${_key(h.title)}|${_key(h.author ?? '')}|${h.isDownload}'))
        h,
  ];
}

/// Whether [title] is the book asked for: every word of [query] is in it.
/// lightnovel.to's own search is loose and also returns near misses, so
/// this decides whether the novel is really there.
bool matchesQuery(String title, String query) {
  final words = _key(query).split(' ').where((w) => w.isNotEmpty);
  if (words.isEmpty) return false;
  final t = ' ${_key(title)} ';
  return words.every((w) => t.contains(w));
}

/// Hits that are the book asked for, best first: the exact title, then
/// titles that start with it, then the rest of the matches.
List<SearchHit> bestMatches(List<SearchHit> hits, String query) {
  final q = _key(query);
  int rank(SearchHit h) {
    final t = _key(h.title);
    if (t == q) return 0;
    if (t.startsWith(q)) return 1;
    return 2;
  }

  final found = [
    for (final h in hits)
      if (matchesQuery(h.title, query)) h,
  ];
  // List.sort is not stable; sort on (rank, original position).
  final order = {for (final (i, h) in found.indexed) h: i};
  found.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : order[a]!.compareTo(order[b]!);
  });
  return found;
}

/// What a search for a novel found.
class FindResult {
  /// The novel on the read-online site, best match first.
  final List<SearchHit> online;

  /// Free downloadable versions. Searched only when the novel is not on the
  /// read-online site (or when asked for).
  final List<SearchHit> downloads;

  /// True when the novel was not on the read-online site and the search went
  /// on to the free libraries by itself.
  final bool rerouted;

  /// Sources that failed, with why.
  final Map<String, String> failures;

  const FindResult(this.online, this.downloads, this.rerouted, this.failures);

  bool get isEmpty => online.isEmpty && downloads.isEmpty;
}

/// Searches [online] first. If it has the novel, that's the answer; if not
/// (or the site is down), searches the free [downloads] libraries instead.
Future<FindResult> findBook(
    String query, BookSource online, List<BookSource> downloads) async {
  final site = await searchAll(query, [online]);
  final matches = bestMatches(site.hits, query);
  if (matches.isNotEmpty) {
    return FindResult(matches, const [], false, site.failures);
  }
  final libraries = await searchAll(query, downloads);
  // Keep the real matches; if none match word for word, the loose results
  // are better than nothing.
  final close = bestMatches(libraries.hits, query);
  return FindResult(const [], close.isNotEmpty ? close : libraries.hits, true,
      {...site.failures, ...libraries.failures});
}
