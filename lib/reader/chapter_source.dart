/// Supplies chapter text to the reader: from the on-disk cache when it has
/// been fetched before, otherwise by downloading and extracting the page.
/// New chapters are discovered from the novel's stored index when the book
/// has one (see `TocDiscoverer`), else by following the previous chapter's
/// "next".
library;

import '../library/library.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';
import '../web/toc_discoverer.dart';

abstract interface class ChapterSource {
  /// Chapter [index] of [book], or null when the story has no further
  /// chapter (yet).
  Future<ExtractedChapter?> load(Book book, int index);
}

/// Downloaded pages shorter than this are not story chapters (ads, index
/// or login pages that happened to extract something).
const _minStoryWords = 30;

/// Lower-cased page-text fragments that mean "pay up or log in".
const _paywallMarkers = [
  'log in to continue',
  'login to continue',
  'sign in to continue',
  'sign in to read',
  'subscribe to continue',
  'subscription required',
  'this chapter is locked',
  'chapter is locked',
  'locked chapter',
  'become a patron',
  'patreon to read',
  'members only',
  'premium members',
  'create a free account',
  'register to continue',
  'register to read',
  'please login',
  'please log in',
  'paywall',
];

class WebChapterSource implements ChapterSource {
  final Library library;
  final PageFetch fetch;

  /// Used when [fetch] reports the site blocks plain downloads.
  final PageFetch? browserFetch;
  final Future<ChapterExtractor> Function() extractor;

  /// Reads a novel's chapter index; null turns index discovery off and the
  /// source behaves exactly as before ("next" links only).
  final TocDiscoverer? toc;

  /// Optional AI helper that may only return a link to the index page.
  final Future<Uri?> Function(Uri chapterUrl)? askAiForTocLink;

  /// Index re-reads are spaced out so every visit past the end doesn't
  /// download a whole paginated index.
  final Duration tocRecheck;

  FetchedPage? _lastPage;
  final _tocBusy = <String>{};

  WebChapterSource({
    required this.library,
    required this.fetch,
    required this.extractor,
    this.browserFetch,
    this.toc,
    this.askAiForTocLink,
    this.tocRecheck = const Duration(minutes: 10),
  });

  /// Reads (or re-reads) [book]'s index and appends chapters not yet on the
  /// shelf; progress and cached text stay put. Returns how many were added,
  /// or null when no index could be found (the book keeps using "next"
  /// links). Throws only when the book's known index page can't be read.
  Future<int?> refreshIndex(Book book, {bool force = true}) async {
    final discoverer = toc;
    if (discoverer == null || book.kind != BookKind.web) return null;
    if (!_tocBusy.add(book.id)) return null;
    try {
      final known = book.tocUrl;
      TocResult? result;
      if (known != null) {
        result = await discoverer.discover(known);
      } else {
        if (book.chapters.isEmpty) return null;
        final from = book
            .chapters[book.chapterIndex < book.chapters.length
                ? book.chapterIndex
                : 0]
            .url;
        final page = _lastPage;
        result = await discoverer.discoverFromChapter(
          from,
          chapterHtml: page != null && page.url == from ? page.html : null,
          askAiForLink: askAiForTocLink == null
              ? null
              : () => askAiForTocLink!(from),
        );
      }
      if (result == null || result.entries.isEmpty) {
        book.tocCheckedAt = DateTime.now();
        await library.save();
        return null;
      }
      return await library.applyToc(book, result.tocUrl, result.entries);
    } finally {
      _tocBusy.remove(book.id);
    }
  }

  /// Background, best-effort first discovery for a book that has never been
  /// checked. Never throws: a failure just leaves the book on "next" links
  /// (and stamps it so the attempt isn't repeated on every chapter).
  void _discoverInBackground(Book book) {
    if (toc == null || book.kind != BookKind.web || book.tocCheckedAt != null) {
      return;
    }
    refreshIndex(book).then(
      (_) {},
      onError: (Object _) {
        book.tocCheckedAt = DateTime.now();
        library.save();
      },
    );
  }

  @override
  Future<ExtractedChapter?> load(Book book, int index) async {
    // A web book with no chapters yet (or a request past the start)
    // recursed into chapters[-1] here and threw RangeError (issue #4).
    if (index < 0) return null;
    final cached = await library.loadChapter(book, index);
    if (cached != null) return cached;
    // PDF/EPUB text was all saved on import: past the end is the end.
    if (book.kind != BookKind.web) {
      if (index >= book.chapters.length) return null;
      throw StateError(
        'This chapter\'s text is missing. Remove the book '
        'and import the file again.',
      );
    }

    final Uri url;
    if (index < book.chapters.length) {
      url = book.chapters[index].url;
    } else {
      // Past the known end: follow the last chapter's "next" link. If it had
      // none, re-check that page in case a new chapter has been published.
      // This re-check is also how books learn about new chapters, so it
      // runs on every visit past the end (one download per open, no loop).
      // With a stored index, re-read it first: new chapters show up there
      // before the last chapter's page links to them.
      if (book.tocUrl != null &&
          toc != null &&
          DateTime.now().difference(book.tocCheckedAt ?? DateTime(2000)) >
              tocRecheck) {
        try {
          await refreshIndex(book);
        } on Object {
          // Fall back to the "next" link below.
        }
        if (index < book.chapters.length) return load(book, index);
      }
      final prev = await load(book, index - 1);
      if (prev == null) return null;
      var next = prev.next;
      if (next == null) {
        final fresh = await _download(prev.url);
        next = fresh.next;
        if (next != null) await library.saveChapter(book, index - 1, fresh);
      }
      if (next == null) return null;
      if (book.chapters.any((c) => c.url == next)) {
        // A "next" link to a chapter already on the shelf is a loop (or a
        // self-link): adding it would grow the book forever. Stop instead.
        return null;
      }
      url = next;
    }

    final chapter = await _download(url);
    if (index < book.chapters.length) {
      book.chapters[index].title = chapter.title;
    } else {
      book.chapters.add(ChapterRef(chapter.url, chapter.title));
    }
    await library.saveChapter(book, index, chapter);
    await library.save();
    _discoverInBackground(book);
    return chapter;
  }

  /// Downloads the chapter at [url]. A `#part-N` address is one chapter of a
  /// page that was cut into several (see `extractChapters`): the page is cut
  /// the same way again and that part returned. Any other page is a single
  /// chapter, cleaned of noise but never cut.
  Future<ExtractedChapter> _download(Uri url) async {
    FetchedPage page;
    try {
      page = await fetch(url);
    } on SiteBlockedError {
      if (browserFetch == null) rethrow;
      page = await browserFetch!(url);
    }
    _lastPage = page;
    final part = RegExp(r'^part-(\d+)$').firstMatch(url.fragment);
    final chapters = await (await extractor()).extractChapters(
      page.html,
      page.url,
      split: part != null,
    );
    // `chapters.first` threw a raw StateError on pages with no story text
    // (issue #4); surface the user-readable error instead.
    if (chapters.isEmpty) throw NoStoryFoundError();
    final ExtractedChapter chapter;
    if (part == null) {
      chapter = chapters.first;
    } else {
      // A part number past the end means the page changed shape since the
      // chapter was saved: say so instead of reading the wrong chapter
      // aloud under the right title.
      final n = int.parse(part[1]!);
      if (n < 1 || n > chapters.length) throw NoStoryFoundError();
      chapter = chapters[n - 1];
    }
    _checkPlausible(chapter);
    return chapter;
  }

  /// A downloaded chapter has to look like a chapter: long enough to be
  /// story text, and not a login wall or paywall notice. Anything else
  /// stops the book instead of being narrated as story.
  static void _checkPlausible(ExtractedChapter chapter) {
    if (chapter.wordCount < _minStoryWords) {
      throw SuspiciousChapterError(
        'This page has almost no story text on it '
        '(${chapter.wordCount} words), so it was not added as a chapter.',
      );
    }
    final text = chapter.paragraphs.join('\n').toLowerCase();
    for (final marker in _paywallMarkers) {
      if (text.contains(marker)) {
        throw const SuspiciousChapterError(
          'This chapter seems locked (the page asks you to log in or '
          'pay), so later chapters were not added.',
        );
      }
    }
  }
}
