/// Supplies chapter text to the reader: from the on-disk cache when it has
/// been fetched before, otherwise by downloading and extracting the page.
/// New chapters are discovered by following the previous chapter's "next".
library;

import '../library/library.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';

abstract interface class ChapterSource {
  /// Chapter [index] of [book], or null when the story has no further
  /// chapter (yet).
  Future<ExtractedChapter?> load(Book book, int index);
}

/// Fetches pages a site would refuse to plain HTTP, using a real browser
/// engine (see `BrowserFetcher`).
typedef PageFetch = Future<FetchedPage> Function(Uri url);

class WebChapterSource implements ChapterSource {
  final Library library;
  final PageFetch fetch;

  /// Used when [fetch] reports the site blocks plain downloads.
  final PageFetch? browserFetch;
  final Future<ChapterExtractor> Function() extractor;

  WebChapterSource({
    required this.library,
    required this.fetch,
    required this.extractor,
    this.browserFetch,
  });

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
      throw StateError('This chapter\'s text is missing. Remove the book '
          'and import the file again.');
    }

    final Uri url;
    if (index < book.chapters.length) {
      url = book.chapters[index].url;
    } else {
      // Past the known end: follow the last chapter's "next" link. If it had
      // none, re-check that page in case a new chapter has been published.
      final prev = await load(book, index - 1);
      if (prev == null) return null;
      var next = prev.next;
      if (next == null) {
        final fresh = await _download(prev.url);
        next = fresh.next;
        if (next != null) await library.saveChapter(book, index - 1, fresh);
      }
      if (next == null) return null;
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
    final part = RegExp(r'^part-(\d+)$').firstMatch(url.fragment);
    final chapters = await (await extractor())
        .extractChapters(page.html, page.url, split: part != null);
    // `chapters.first` threw a raw StateError on pages with no story text
    // (issue #4); surface the user-readable error instead.
    if (chapters.isEmpty) throw NoStoryFoundError();
    if (part == null) return chapters.first;
    return chapters[(int.parse(part[1]!) - 1).clamp(0, chapters.length - 1)];
  }
}
