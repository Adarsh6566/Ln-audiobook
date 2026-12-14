/// Finds a web novel's full chapter list (its table of contents) so the book
/// can show every chapter up front instead of discovering them one "next"
/// link at a time.
///
/// Heuristic first and fully offline: the longest run of same-shaped links on
/// the novel's index page, JSON-LD item lists, and the page's own pagination
/// (`rel=next`, `?page=N`, pager links). The AI (if any) may only be asked
/// for a link to the index page, never for story text (AGENTS rule 6); with no
/// key everything here still works (rule 7).
///
/// Everything that parses is a pure function so it is tested on HTML
/// fixtures; only [TocDiscoverer] touches the network, through the same
/// [PageFetch] the chapter source uses.
library;

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'page_fetcher.dart';

/// One chapter of a table of contents.
class TocEntry {
  final Uri url;
  final String title;

  /// The chapter number when the title or address states one; sites that
  /// don't (or use "Prologue") leave it null.
  final int? number;

  const TocEntry(this.url, this.title, [this.number]);

  @override
  String toString() => 'TocEntry($number, $title, $url)';
}

class TocResult {
  /// In reading order, one per distinct chapter address.
  final List<TocEntry> entries;

  /// The page the list was found on (first page when paginated).
  final Uri tocUrl;

  /// Index pages that could not be read; the list may be short when set.
  final List<String> problems;

  const TocResult(this.entries, this.tocUrl, [this.problems = const []]);

  bool get hasProblems => problems.isNotEmpty;
}

/// Fragments and trailing slashes don't make a different chapter, but a
/// `#part-N` fragment does (one page cut into chapters), so it is kept.
String tocKey(Uri u) {
  var s = u.replace(fragment: u.fragment.startsWith('part-') ? u.fragment : '')
      .toString();
  if (s.endsWith('#')) s = s.substring(0, s.length - 1);
  if (s.endsWith('/')) s = s.substring(0, s.length - 1);
  return s;
}

final _chromeTitle = RegExp(
  r'^[«»‹›<>←→\s]*(previous|prev|next|home|index|table of contents|toc|'
  r'chapter list|all chapters|first chapter|latest chapter|last chapter|'
  r'read now|read first|read latest|start reading|login|log in|sign in|'
  r'register|bookmark|first|last|newest|oldest|sort|top|back)'
  r'(\s+(chapter|page|ch\.?))?[«»‹›<>←→\s]*$',
  caseSensitive: false,
);

final _numberInTitle = RegExp(
    r'(?:chapter|chap\.?|ch\.?|episode|ep\.?|part|c)\s*[-#:.]?\s*(\d{1,5})(?!\d)',
    caseSensitive: false);
final _leadingNumber = RegExp(r'^\s*#?(\d{1,5})(?!\d)\s*[-–:.)]?');
final _numberInPath = RegExp(
    r'(?:chapter|chap|ch|episode|ep)[-_/ ]*(\d{1,5})(?!\d)',
    caseSensitive: false);

/// The chapter number a [title] or [url] states, or null.
int? chapterNumber(String title, Uri url) {
  final t = _numberInTitle.firstMatch(title) ?? _leadingNumber.firstMatch(title);
  if (t != null) return int.parse(t[1]!);
  final p = _numberInPath.firstMatch(Uri.decodeComponent(url.path));
  return p == null ? null : int.parse(p[1]!);
}

/// Shape of an address: path length plus which folders contain digits (the
/// last segment is ignored so "prologue" and "chapter-7" group together).
/// Chapter links on one page share it; menu, author and tag links don't.
String _shape(Uri u) {
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  return '${segs.length}|${[for (final s in segs.take(segs.isEmpty ? 0 : segs.length - 1)) RegExp(r'\d').hasMatch(s) ? 1 : 0].join()}'
      '|${u.queryParameters.keys.toList()..sort()}';
}

String _anchorTitle(Element a) {
  final text = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isNotEmpty) return text;
  return (a.attributes['title'] ?? '').trim();
}

Uri? _resolve(Uri base, String? href) {
  if (href == null) return null;
  final h = href.trim();
  if (h.isEmpty || h.startsWith('#') || h.startsWith('javascript:') ||
      h.startsWith('mailto:')) {
    return null;
  }
  try {
    final u = base.resolve(h);
    return u.scheme == 'http' || u.scheme == 'https' ? u : null;
  } on FormatException {
    return null;
  }
}

/// The best-looking chapter list on [htmlText], in page order (not yet
/// re-ordered; see [orderEntries]). Empty when the page has no list.
List<TocEntry> parseTocEntries(String htmlText, Uri base) {
  final doc = html_parser.parse(htmlText);
  final fromLd = _fromJsonLd(doc, base);
  final fromLinks = _fromLinkList(doc, base);
  return fromLd.length > fromLinks.length ? fromLd : fromLinks;
}

List<TocEntry> _fromLinkList(Document doc, Uri base) {
  // Group anchors under each ancestor container, find the container that
  // holds the most same-shaped links, preferring the innermost on a tie.
  final anchors = <(Element, Uri)>[];
  for (final a in doc.querySelectorAll('a[href]')) {
    final u = _resolve(base, a.attributes['href']);
    if (u == null || u.host != base.host) continue;
    final title = _anchorTitle(a);
    if (title.isEmpty || _chromeTitle.hasMatch(title)) continue;
    // Page chrome is not the story's list.
    if (a.parent != null && _inChrome(a)) continue;
    anchors.add((a, u));
  }
  if (anchors.length < 2) return const [];

  // container -> shape -> anchors, for every ancestor of every anchor.
  final byContainer = <Element, Map<String, List<(Element, Uri)>>>{};
  for (final entry in anchors) {
    final shape = _shape(entry.$2);
    Element? el = entry.$1.parent;
    var depth = 0;
    while (el != null && depth < 8) {
      byContainer
          .putIfAbsent(el, () => {})
          .putIfAbsent(shape, () => [])
          .add(entry);
      el = el.parent;
      depth++;
    }
  }
  Element? best;
  List<(Element, Uri)> bestGroup = const [];
  var bestDepth = -1;
  for (final MapEntry(key: el, value: shapes) in byContainer.entries) {
    for (final group in shapes.values) {
      final depth = _depth(el);
      if (group.length > bestGroup.length ||
          (group.length == bestGroup.length && depth > bestDepth)) {
        best = el;
        bestGroup = group;
        bestDepth = depth;
      }
    }
  }
  if (best == null || bestGroup.length < 2) return const [];

  final seen = <String>{};
  final out = <TocEntry>[];
  for (final (a, u) in bestGroup) {
    if (!seen.add(tocKey(u))) continue;
    final title = _anchorTitle(a);
    out.add(TocEntry(u, title, chapterNumber(title, u)));
  }
  return out;
}

int _depth(Element el) {
  var d = 0;
  for (Element? e = el.parent; e != null; e = e.parent) {
    d++;
  }
  return d;
}

bool _inChrome(Element a) {
  for (Element? e = a.parent; e != null; e = e.parent) {
    final tag = e.localName;
    if (tag == 'nav' || tag == 'header' || tag == 'footer') return true;
    final hint = '${e.id} ${e.className}'.toLowerCase();
    if (RegExp(r'\b(pagination|pager|breadcrumb|navbar|sidebar|related|comments?)\b')
        .hasMatch(hint)) {
      return true;
    }
  }
  return false;
}

List<TocEntry> _fromJsonLd(Document doc, Uri base) {
  final out = <TocEntry>[];
  final seen = <String>{};
  for (final s in doc.querySelectorAll('script[type="application/ld+json"]')) {
    Object? data;
    try {
      data = jsonDecode(s.text);
    } on FormatException {
      continue;
    }
    void walk(Object? node) {
      if (node is List) {
        node.forEach(walk);
      } else if (node is Map) {
        final items = node['itemListElement'] ?? node['hasPart'];
        if (items is List) {
          for (final item in items) {
            if (item is! Map) continue;
            final inner = item['item'] is Map ? item['item'] as Map : item;
            final url = _resolve(base, (inner['url'] ?? inner['@id']) as String?);
            final name = (inner['name'] ?? item['name'] ?? '') as String;
            if (url != null && name.isNotEmpty && seen.add(tocKey(url))) {
              out.add(TocEntry(url, name, chapterNumber(name, url)));
            }
          }
        }
        node.values.forEach(walk);
      }
    }

    walk(data);
  }
  return out;
}

/// Other pages of the same chapter list: `rel=next`, pager links and links
/// that differ from [base] only in a page number. Excludes [base] itself.
List<Uri> parseTocPages(String htmlText, Uri base) {
  final doc = html_parser.parse(htmlText);
  final found = <String, Uri>{};
  void add(Uri? u) {
    if (u == null || u.host != base.host) return;
    if (tocKey(u) == tocKey(base)) return;
    found[tocKey(u)] = u;
  }

  for (final e in doc.querySelectorAll('link[rel~="next"], a[rel~="next"]')) {
    add(_resolve(base, e.attributes['href']));
  }
  for (final a in doc.querySelectorAll('a[href]')) {
    final u = _resolve(base, a.attributes['href']);
    if (u == null) continue;
    final inPager = _inPager(a);
    if (inPager && _samePageFamily(base, u)) add(u);
  }
  return found.values.toList();
}

bool _inPager(Element a) {
  for (Element? e = a; e != null; e = e.parent) {
    final hint = '${e.id} ${e.className}'.toLowerCase();
    if (RegExp(r'pagina|pager|page-nav|page-numbers|paging').hasMatch(hint)) {
      return true;
    }
  }
  return false;
}

/// [u] is another page of [base]: same path, or the same path with a page
/// number added, or the same query apart from a page parameter.
bool _samePageFamily(Uri base, Uri u) {
  if (u.host != base.host) return false;
  const pageKeys = {'page', 'p', 'paged', 'pg', 'pn'};
  final bq = {...base.queryParameters}..removeWhere((k, _) => pageKeys.contains(k));
  final uq = {...u.queryParameters}..removeWhere((k, _) => pageKeys.contains(k));
  if (bq.toString() != uq.toString()) return false;
  String strip(Uri x) => x.path
      .replaceAll(RegExp(r'/(page|p)/\d+/?$'), '')
      .replaceAll(RegExp(r'/+$'), '');
  return strip(base) == strip(u);
}

/// A link to the novel's index page found on a chapter page ("Table of
/// contents", "Chapter list", ...), or null.
Uri? findTocLink(String chapterHtml, Uri base) {
  final doc = html_parser.parse(chapterHtml);
  final re = RegExp(
      r'^(table of contents|contents|toc|index|chapter list|chapters|all chapters|novel index)$',
      caseSensitive: false);
  for (final a in doc.querySelectorAll('a[href]')) {
    final label = _anchorTitle(a);
    final u = _resolve(base, a.attributes['href']);
    if (u == null || u.host != base.host) continue;
    if (re.hasMatch(label) || (a.attributes['rel'] ?? '') == 'index') {
      if (tocKey(u) != tocKey(base)) return u;
    }
  }
  return null;
}

/// Puts entries in reading order. Lists published newest-first are
/// reversed; with no numbers the page order is trusted. Duplicate addresses
/// were already dropped by the parser and are dropped across pages here.
List<TocEntry> orderEntries(List<TocEntry> entries) {
  final seen = <String>{};
  final list = [
    for (final e in entries)
      if (seen.add(tocKey(e.url))) e,
  ];
  var up = 0, down = 0;
  int? prev;
  for (final e in list) {
    final n = e.number;
    if (n == null) continue;
    if (prev != null) {
      if (n > prev) up++;
      if (n < prev) down++;
    }
    prev = n;
  }
  return down > up ? list.reversed.toList() : list;
}

/// Walks an index page and its pagination into one ordered list.
class TocDiscoverer {
  final PageFetch fetch;

  /// Fetches with a real browser engine for index pages that need script to
  /// show their list; tried when the plain page has no list.
  final PageFetch? browserFetch;

  /// Hard stop on pager walking, so a pager that never ends can't loop.
  final int maxPages;

  TocDiscoverer({required this.fetch, this.browserFetch, this.maxPages = 400});

  Future<FetchedPage> _get(Uri url) async {
    try {
      return await fetch(url);
    } on SiteBlockedError {
      if (browserFetch == null) rethrow;
      return browserFetch!(url);
    }
  }

  /// Reads the list at [tocUrl] plus all its pages. A page that fails is
  /// skipped and reported in [TocResult.problems]; only a failing first page
  /// throws.
  Future<TocResult> discover(Uri tocUrl) async {
    var first = await _get(tocUrl);
    var firstEntries = parseTocEntries(first.html, first.url);
    if (firstEntries.length < 2 && browserFetch != null) {
      try {
        final rendered = await browserFetch!(tocUrl);
        final more = parseTocEntries(rendered.html, rendered.url);
        if (more.length > firstEntries.length) {
          first = rendered;
          firstEntries = more;
        }
      } on Object {
        // Keep what the plain page gave.
      }
    }
    final all = [...firstEntries];
    final problems = <String>[];
    final visited = {tocKey(first.url), tocKey(tocUrl)};
    final queue = [...parseTocPages(first.html, first.url)];
    var pages = 1;
    while (queue.isNotEmpty && pages < maxPages) {
      final next = queue.removeAt(0);
      if (!visited.add(tocKey(next))) continue;
      pages++;
      try {
        final page = await _get(next);
        all.addAll(parseTocEntries(page.html, page.url));
        for (final more in parseTocPages(page.html, page.url)) {
          if (!visited.contains(tocKey(more))) queue.add(more);
        }
      } on Object catch (e) {
        problems.add('${next.path}${next.hasQuery ? '?${next.query}' : ''}: $e');
      }
    }
    return TocResult(orderEntries(all), tocUrl, problems);
  }

  /// Finds the index page for a book starting from one of its chapter pages
  /// and reads it. Tries a "table of contents" link, then the chapter's
  /// parent folders; accepts a list that includes the chapter itself (or is
  /// long). Null when nothing qualifies, leaving the book on "next" links.
  Future<TocResult?> discoverFromChapter(Uri chapterUrl,
      {String? chapterHtml, Future<Uri?> Function()? askAiForLink}) async {
    final candidates = <Uri>[];
    if (chapterHtml != null) {
      final link = findTocLink(chapterHtml, chapterUrl);
      if (link != null) candidates.add(link);
    }
    final segs = chapterUrl.pathSegments.where((s) => s.isNotEmpty).toList();
    for (var cut = 1; cut <= 2 && segs.length - cut >= 1; cut++) {
      candidates.add(Uri(
          scheme: chapterUrl.scheme,
          host: chapterUrl.host,
          port: chapterUrl.hasPort ? chapterUrl.port : null,
          pathSegments: segs.sublist(0, segs.length - cut)));
    }
    if (askAiForLink != null) {
      try {
        final u = await askAiForLink();
        if (u != null) candidates.add(u);
      } on Object {
        // The AI is optional.
      }
    }
    final want = tocKey(chapterUrl);
    for (final c in candidates) {
      try {
        final r = await discover(c);
        final has = r.entries.any((e) => tocKey(e.url) == want);
        if (r.entries.length >= 3 && (has || r.entries.length >= 20)) return r;
      } on Object {
        continue;
      }
    }
    return null;
  }
}
