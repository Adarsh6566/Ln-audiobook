/// Reads a PDF into chapters. PDFs have no paragraphs or chapters, only
/// positioned lines of text, so this rebuilds them:
///  1. lines are put in reading order and fragments on one row joined
///     (drop caps, a hyphen drawn separately);
///  2. running headers/footers and page numbers are dropped;
///  3. chapters come from bookmarks, else the printed table of contents
///     (with the printed→real page offset worked out), else "Chapter …"
///     headings, else fixed page ranges;
///  4. each chapter's lines are joined into paragraphs, undoing end-of-line
///     hyphenation.
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'imported_book.dart';

class PdfLine {
  final int page;
  final double top;
  final double left;
  final double right;
  final double height;
  final String text;

  /// Read without positions (see [_unpositionedPage]): the whole page's
  /// text as one line, words at line ends possibly glued together.
  final bool unpositioned;

  const PdfLine(this.page, this.top, this.left, this.right, this.height, this.text,
      {this.unpositioned = false});

  double get width => right - left;
}

/// A chapter start found in the PDF: page index and line index within it.
class PdfMark {
  final String title;
  final int page;
  final int line;

  const PdfMark(this.title, this.page, [this.line = 0]);
}

class PdfFormatError implements Exception {
  final String message;

  const PdfFormatError(this.message);

  @override
  String toString() => message;
}

typedef PageProgress = void Function(int done, int total);

/// Parses PDF [bytes] into a book with every chapter's text. Text extraction
/// is the slow part (a 1,900-page novel takes a minute on one core), so
/// pages are split across [workers] isolates.
Future<ImportedBook> readPdf(Uint8List bytes,
    {String fallbackTitle = 'Untitled PDF',
    int workers = 1,
    PageProgress? onProgress}) async {
  final PdfDocument doc;
  try {
    doc = PdfDocument(inputBytes: bytes);
  } catch (e) {
    throw const PdfFormatError('This file could not be opened as a PDF.');
  }
  final int pageCount;
  final List<PdfMark> bookmarks;
  final String title, author;
  try {
    pageCount = doc.pages.count;
    bookmarks = _bookmarks(doc);
    title = doc.documentInformation.title.trim();
    author = doc.documentInformation.author.trim();
  } finally {
    doc.dispose();
  }
  final pages = repairUnpositioned(await extractLinesParallel(bytes, pageCount,
      workers: workers, onProgress: onProgress));
  return buildPdfBook(pages, bookmarks,
      title: title.isEmpty ? fallbackTitle : cleanText(title),
      author: author.isEmpty ? null : author);
}

/// Lines of every page, extracted by up to [workers] isolates at once.
Future<List<List<PdfLine>>> extractLinesParallel(Uint8List bytes, int pageCount,
    {int workers = 1, PageProgress? onProgress}) async {
  final n = math.max(1, math.min(workers, (pageCount / 40).ceil()));
  if (n == 1) {
    final doc = PdfDocument(inputBytes: bytes);
    try {
      return extractLines(doc, onProgress: onProgress);
    } finally {
      doc.dispose();
    }
  }
  final progress = ReceivePort();
  var done = 0;
  progress.listen((_) => onProgress?.call(++done, pageCount));
  try {
    final size = (pageCount / n).ceil();
    final parts = await Future.wait([
      for (var start = 0; start < pageCount; start += size)
        Isolate.run(_rangeJob(bytes, start, math.min(start + size, pageCount),
            progress.sendPort)),
    ]);
    return [for (final part in parts) ...part];
  } finally {
    progress.close();
  }
}

/// Built by a top-level function so the isolate closure captures only its
/// arguments (see the voice-install crash fixed in version 0.2).
List<List<PdfLine>> Function() _rangeJob(
        Uint8List bytes, int start, int end, SendPort progress) =>
    () {
      final doc = PdfDocument(inputBytes: bytes);
      try {
        return extractLines(doc,
            start: start, end: end, onProgress: (_, _) => progress.send(1));
      } finally {
        doc.dispose();
      }
    };

/// Lines of pages [start]..[end), top to bottom, with same-row fragments
/// joined. Page numbers in the result are absolute.
List<List<PdfLine>> extractLines(PdfDocument doc,
    {int start = 0, int? end, PageProgress? onProgress}) {
  final extractor = PdfTextExtractor(doc);
  final last = end ?? doc.pages.count;
  final pages = <List<PdfLine>>[];
  for (var i = start; i < last; i++) {
    final List<TextLine> raw;
    try {
      raw = extractor.extractTextLines(startPageIndex: i, endPageIndex: i);
    } catch (_) {
      // One unreadable page must not lose the whole book.
      pages.add(_unpositionedPage(extractor, i));
      onProgress?.call(i - start + 1, last - start);
      continue;
    }
    final lines = [
      for (final l in raw)
        ..._splitLine(i, l),
    ]..sort((a, b) => a.top != b.top ? a.top.compareTo(b.top) : a.left.compareTo(b.left));
    pages.add(_joinRows(_decolumn(lines)));
    onProgress?.call(i - start + 1, last - start);
  }
  return pages;
}

/// The library's line reader trips over some fonts' character tables (seen
/// on 4 of 2,340 pages of a real novel); its plain-text reader still copes,
/// but without positions and with lines glued together ("areﬁlled",
/// "voicesthat"). [repairUnpositioned] fixes the glue once the whole book's
/// vocabulary is known. Empty if even the plain reader fails.
List<PdfLine> _unpositionedPage(PdfTextExtractor extractor, int page) {
  try {
    final text = cleanText(extractor
        .extractText(startPageIndex: page, endPageIndex: page)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim());
    // Full width at the left edge: it never looks like an indented,
    // short or heading line to the paragraph builder.
    return text.isEmpty
        ? const []
        : [PdfLine(page, 0, 0, 1e6, 0, text, unpositioned: true)];
  } catch (_) {
    return const [];
  }
}

/// Unglues the words of pages read without positions, using the rest of
/// the book as the dictionary: "musthave" is not a word in it, while
/// "must" and "have" both are.
List<List<PdfLine>> repairUnpositioned(List<List<PdfLine>> pages) {
  if (!pages.any((p) => p.any((l) => l.unpositioned))) return pages;
  final vocabulary = <String, int>{};
  for (final page in pages) {
    for (final l in page) {
      if (l.unpositioned) continue;
      for (final w in _word.allMatches(l.text)) {
        final key = w[0]!.toLowerCase();
        vocabulary[key] = (vocabulary[key] ?? 0) + 1;
      }
    }
  }
  return [
    for (final page in pages)
      [
        for (final l in page)
          l.unpositioned
              ? PdfLine(l.page, l.top, l.left, l.right, l.height,
                  unglue(l.text, vocabulary), unpositioned: true)
              : l,
      ],
  ];
}

final _word = RegExp(r'\p{L}+', unicode: true);

/// Puts back the spaces lost where lines were glued: after punctuation
/// ("chef,“Prepare", "it.”For") and inside words that are not in
/// [vocabulary] but split into two that are ("GiantKing", "canthe").
String unglue(String text, Map<String, int> vocabulary) {
  final spaced = text
      .replaceAllMapped(
          RegExp(r'([.!?…]["”’]?)(?=[\p{Lu}“"])', unicode: true), (m) => '${m[1]} ')
      .replaceAllMapped(RegExp(r'([,;:])(?=[\p{L}“"])', unicode: true), (m) => '${m[1]} ')
      .replaceAllMapped(RegExp(r'(”)(?=[\p{L}“])', unicode: true), (m) => '${m[1]} ');
  int count(String w) => vocabulary[w.toLowerCase()] ?? 0;
  bool usable(String w) => w.length > 1 || w == 'a' || w == 'A' || w == 'I';
  return spaced.replaceAllMapped(_word, (m) {
    final w = m[0]!;
    if (w.length < 4 || count(w) > 0) return w;
    var best = 0, at = -1;
    for (var i = 1; i < w.length; i++) {
      final left = w.substring(0, i), right = w.substring(i);
      if (!usable(left) || !usable(right)) continue;
      final score = math.min(count(left), count(right));
      if (score > best) {
        best = score;
        at = i;
      }
    }
    // Both halves must be words the book uses more than once.
    return best >= 2 ? '${w.substring(0, at)} ${w.substring(at)}' : w;
  });
}

/// Repairs text-extraction artifacts that a voice would read out wrongly:
/// typographic ligatures ("ﬁ", "ﬂ": one character the voice can't
/// pronounce), a capital split from its word by kerning ("R ing", "W orld"
/// -> "Ring", "World"; not "A"/"I", which are words) and soft hyphens
/// (U+00AD) left inside words ("Same-old").
String cleanText(String s) => s
    .replaceAllMapped(_ligature, (m) => _ligatures[m[0]]!)
    .replaceAllMapped(RegExp(r'\b([B-HJ-Z]) (?=[a-z]{2,})'), (m) => m[1]!)
    .replaceAll(RegExp(r'(?<=\w)' + _softHyphen + r'(?=\w)'), '-');

final _softHyphen = String.fromCharCode(0x00AD);

// U+FB00..U+FB06: ff, fi, fl, ffi, ffl, long-s t, st.
final _ligatures = {
  for (final (i, letters) in ['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st'].indexed)
    String.fromCharCode(0xFB00 + i): letters,
};
final _ligature = RegExp('[${_ligatures.keys.join()}]');

/// Bookmarks flattened depth-first, keeping those that point at a page.
List<PdfMark> _bookmarks(PdfDocument doc) {
  final marks = <PdfMark>[];
  void walk(PdfBookmarkBase parent) {
    for (var i = 0; i < parent.count; i++) {
      final b = parent[i];
      // Many books point bookmarks at named destinations instead.
      final page = b.destination?.page ?? b.namedDestination?.destination?.page;
      if (page != null) {
        final index = doc.pages.indexOf(page);
        if (index >= 0) marks.add(PdfMark(b.title.trim(), index));
      }
      walk(b);
    }
  }

  walk(doc.bookmarks);
  return marks;
}

/// Splits a library-merged line back into its column fragments. The text
/// library joins same-row fragments across the whole page width, so a
/// two-column row arrives as one line ("Left… Right…"): find the gutter by
/// looking for an inter-word gap that dwarfs normal spacing, and cut there.
/// Single-column lines never have such a gap, so they pass through whole —
/// and even a false cut is harmless, since [_joinRows] rejoins same-row
/// fragments that [_decolumn] does not separate into columns.
List<PdfLine> _splitLine(int page, TextLine l) {
  PdfLine whole() => PdfLine(page, l.bounds.top, l.bounds.left,
      l.bounds.right, l.bounds.height, cleanText(l.text.trim()));
  if (l.text.trim().isEmpty) return const [];
  final words = [
    for (final w in l.wordCollection)
      if (w.text.trim().isNotEmpty) w,
  ];
  if (words.length < 2) return [whole()];
  final gaps = [
    for (var i = 1; i < words.length; i++)
      words[i].bounds.left - words[i - 1].bounds.right,
  ]..sort();
  final median = gaps[gaps.length ~/ 2];
  final size =
      l.fontSize > 0 ? l.fontSize : (l.bounds.height > 0 ? l.bounds.height : 12);
  // A gutter dwarfs word spaces: several normal spaces wide and wider than
  // a line of type. Justified text spreads space evenly, so no single gap
  // there qualifies.
  final cutoff = math.max(median * 4, size * 1.5);
  if (gaps.last <= cutoff) return [whole()];
  final out = <PdfLine>[];
  var start = 0;
  void flush(int end) {
    final run = words.sublist(start, end);
    out.add(PdfLine(page, l.bounds.top, run.first.bounds.left,
        run.last.bounds.right, l.bounds.height,
        cleanText(run.map((w) => w.text.trim()).join(' '))));
    start = end;
  }

  for (var i = 1; i < words.length; i++) {
    if (words[i].bounds.left - words[i - 1].bounds.right > cutoff) {
      flush(i);
    }
  }
  flush(words.length);
  return out;
}

/// Splits a two-column page into left-column lines then right-column
/// lines, so the narrator reads down one column before the other instead
/// of interleaving both into gibberish. Single-column pages (and pages
/// whose columns can't be told apart) pass through untouched, so this can
/// never make a normal page worse: when in doubt it does nothing.
List<PdfLine> _decolumn(List<PdfLine> lines) {
  final split = _columnSplit(lines);
  if (split == null) return lines;
  final left = <PdfLine>[];
  final right = <PdfLine>[];
  for (final l in lines) {
    (l.left < split ? left : right).add(l);
  }
  return [...left, ...right];
}

/// The x coordinate dividing two text columns, or null for one column.
/// Looks for a wide gap between clusters of line starts, with at least a
/// quarter of the body lines on each side so stray indents, block quotes
/// and centered headings can't trigger it.
double? _columnSplit(List<PdfLine> lines) {
  final body = [
    for (final l in lines)
      if (l.text.trim().length >= 10) l
  ];
  if (body.length < 6) return null;
  final lefts = [for (final l in body) l.left]..sort();
  var maxRight = body.first.right;
  for (final l in body) {
    if (l.right > maxRight) maxRight = l.right;
  }
  final width = maxRight - lefts.first;
  if (width <= 0) return null;
  var best = -1;
  var bestGap = 0.0;
  final lo = (lefts.length / 4).ceil();
  final hi = (lefts.length * 3 / 4).floor();
  for (var i = 1; i < lefts.length; i++) {
    if (i < lo || i > hi) continue;
    final gap = lefts[i] - lefts[i - 1];
    if (gap > bestGap) {
      bestGap = gap;
      best = i;
    }
  }
  if (best < 0 || bestGap < width * 0.15) return null;
  return (lefts[best - 1] + lefts[best]) / 2;
}

/// Joins fragments sharing a row: "A" + "lice was…" (drop cap), "fortu" + "-".
List<PdfLine> _joinRows(List<PdfLine> lines) {
  final out = <PdfLine>[];
  for (final l in lines) {
    final prev = out.isEmpty ? null : out.last;
    // Reported boxes overlap a little (a trailing "-" starts inside the
    // word's box), so anything further right on the same row counts.
    final sameRow = prev != null &&
        (l.top - prev.top).abs() < math.max(3, prev.height * 0.4) &&
        l.left > prev.left + 1;
    if (!sameRow) {
      out.add(l);
      continue;
    }
    final dropCap = RegExp(r'''^["'‘“]?[A-Z]$''').hasMatch(prev.text);
    final hyphen = _hyphens.contains(l.text);
    final joined = dropCap || hyphen ? '${prev.text}${l.text}' : '${prev.text} ${l.text}';
    out[out.length - 1] = PdfLine(prev.page, math.min(prev.top, l.top), prev.left,
        l.right, math.max(prev.height, l.height), joined);
  }
  return out;
}

const _hyphens = {'-', '\u2010', '\u2011', '\u00AD'};

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\d+'), '#')
    .replaceAll(RegExp(r'\b[ivxlcdm]+\b'), '#')
    .replaceAll(RegExp(r'[^a-z#]+'), ' ')
    .trim();

/// Drops lines that repeat at the top or bottom of many pages (running
/// headers/footers) and bare page numbers.
List<List<PdfLine>> stripPageFurniture(List<List<PdfLine>> pages) {
  final counts = <String, int>{};
  for (final page in pages) {
    final edges = {...page.take(2), ...page.reversed.take(2)};
    for (final l in edges) {
      final key = _normalize(l.text);
      if (key.isNotEmpty) counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  // Running headers sit on a large share of pages (often every other one);
  // chapter headings repeat too ("Chapter #") but are never furniture.
  final threshold = math.max(3, (pages.length * 0.35).round());
  final pageNumber = RegExp(r'^(page\s*)?(\d{1,4}|[ivxlcdm]{1,7})$', caseSensitive: false);
  bool furniture(String text) {
    if (isChapterHeading(text.trim())) return false;
    return (counts[_normalize(text)] ?? 0) >= threshold ||
        pageNumber.hasMatch(text.trim()) ||
        _normalize(text) == '#';
  }

  return [
    for (final page in pages)
      [
        for (final (i, l) in page.indexed)
          if (!((i < 2 || i >= page.length - 2) && furniture(l.text))) l,
      ],
  ];
}

/// "Chapter 12", "CHAPTER IV.", "Part Two", "Prologue" — but not a page
/// that merely starts with "part of the…" or "book had…": the keyword must
/// be capitalised and (except Prologue/Epilogue/…) followed by a number.
final _chapterLine = RegExp(
    r'^(?:(?:Chapter|CHAPTER|Part|PART|Book|BOOK|Volume|VOLUME)\s*[.:]?\s+'
    r'(?:\d+|[IVXLCDM]+|[ivxlcdm]+|(?:[Oo]ne|[Tt]wo|[Tt]hree|[Ff]our|[Ff]ive|[Ss]ix|'
    r'[Ss]even|[Ee]ight|[Nn]ine|[Tt]en|[Ee]leven|[Tt]welve|[A-Za-z]+teen|[Tt]wenty|'
    r'[Tt]hirty|[Ff]orty|[Ff]ifty|[Ss]ixty|[Ss]eventy|[Ee]ighty|[Nn]inety|'
    r'ONE|TWO|THREE|FOUR|FIVE|SIX|SEVEN|EIGHT|NINE|TEN))(?![A-Za-z])'
    r'|(?:Prologue|PROLOGUE|Epilogue|EPILOGUE|Interlude|INTERLUDE|Afterword|AFTERWORD)\b)');

/// A chapter heading line. After "Chapter 12" there is nothing, a separator
/// (": The Bridge", ". Down the…") or a capitalised title — never lowercase
/// prose, as in "Chapter seven of the law said…".
bool isChapterHeading(String text) {
  final m = _chapterLine.firstMatch(text);
  if (m == null) return false;
  final rest = text.substring(m.end).trimLeft();
  return rest.isEmpty || !RegExp(r'^[a-z]').hasMatch(rest);
}

/// Dot leaders between a contents entry and its page number.
final _leader = RegExp(r'[.·…_]{3,}');

/// One contents entry inside the joined text of the contents pages: a title
/// (never containing a leader), a leader, and a page number. Working on the
/// joined text copes with entries that wrap onto a second line and with
/// extraction gluing two entries into one line.
final _tocEntry =
    RegExp(r'((?:(?![.·…_]{3,}).){2,160}?)\s*[.·…_]{3,}[\s.·…_]*(\d{1,4})(?=\s|$)');

/// Entries of the printed table of contents, as (title, printed page). The
/// contents may run over many pages; all consecutive contents pages are read.
List<(String, int)> findPrintedToc(List<List<PdfLine>> pages) {
  final limit = math.min(60, pages.length);
  var first = 0;
  while (first < limit && !_isTocPage(pages[first])) {
    first++;
  }
  if (first == limit) return const [];
  var last = first;
  while (last + 1 < pages.length && _isTocPage(pages[last + 1])) {
    last++;
  }
  final text = [
    for (var p = first; p <= last; p++)
      for (final l in pages[p]) l.text,
  ].join(' ');

  final entries = <(String, int)>[];
  for (final m in _tocEntry.allMatches(text)) {
    final title = m
        .group(1)!
        // Leftover leader dots from an entry whose page number is missing.
        .replaceFirst(RegExp(r'^[\s.·…_]+'), '')
        .replaceFirst(RegExp(r'^(table of )?contents\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final number = int.parse(m.group(2)!);
    if (title.length < 2 || RegExp(r'^[\d\s.]+$').hasMatch(title)) continue;
    // Page numbers only go up; a smaller one was cut off in extraction.
    if (entries.isNotEmpty && number < entries.last.$2) continue;
    entries.add((title, number));
  }
  return entries.length >= 3 ? entries : const [];
}

bool _isTocPage(List<PdfLine> page) {
  if (page.length < 3) return false;
  final leaders = page.where((l) => _leader.hasMatch(l.text)).length;
  return leaders >= 3 && leaders >= page.length * 0.4;
}

/// Turns printed page numbers into real page indexes. Front matter usually
/// makes printed page 1 some later PDF page; the offset is found by looking
/// for each title near the top of pages and taking the most common gap.
List<PdfMark> resolvePrintedToc(
    List<(String, int)> toc, List<List<PdfLine>> pages) {
  final offsets = <int, int>{};
  // Each page's opening text, normalised once (books have thousands of
  // pages and contents lists hundreds of entries).
  final heads = [
    for (final page in pages) page.take(5).map((l) => _normalize(l.text)).join(' '),
  ];
  for (final (title, printed) in toc) {
    final key = _normalize(title);
    if (key.length < 4) continue;
    for (var p = 0; p < pages.length; p++) {
      if (heads[p].contains(key)) {
        final offset = p - printed;
        offsets[offset] = (offsets[offset] ?? 0) + 1;
      }
    }
  }
  if (offsets.isEmpty) return const [];
  final offset = offsets.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  return [
    for (final (title, printed) in toc)
      if (printed + offset >= 0 && printed + offset < pages.length)
        PdfMark(title, printed + offset, _lineOf(pages[printed + offset], title)),
  ];
}

int _lineOf(List<PdfLine> page, String title) {
  final key = _normalize(title);
  for (final (i, l) in page.indexed) {
    if (i > 6) break;
    final t = _normalize(l.text);
    if (t.isNotEmpty && (key.contains(t) || t.contains(key))) return i;
  }
  return 0;
}

/// "Chapter …" lines near the top of pages (or anywhere, standing alone).
List<PdfMark> findHeadings(List<List<PdfLine>> pages) {
  final marks = <PdfMark>[];
  for (var p = 0; p < pages.length; p++) {
    final page = pages[p];
    for (var i = 0; i < page.length && i < 4; i++) {
      final text = page[i].text.trim();
      // Contents-page lines ("Chapter 3: … ........ 45") aren't headings.
      if (text.length > 80 || _leader.hasMatch(text) || !isChapterHeading(text)) {
        continue;
      }
      // A bare "Chapter I." with its title on the next line: use both.
      final bare = RegExp(r'^\S+\s+\S+[.:]?$').hasMatch(text);
      final next = i + 1 < page.length ? page[i + 1].text.trim() : '';
      final title = bare &&
              next.isNotEmpty &&
              next.length < 60 &&
              !RegExp(r'[.!?,;]$').hasMatch(next) &&
              next[0].toUpperCase() == next[0]
          ? '$text ${next.replaceAll(RegExp(r'\s+'), ' ')}'
          : text;
      marks.add(PdfMark(title.replaceAll(RegExp(r'\s+'), ' '), p, i));
      break;
    }
  }
  return marks;
}

/// "12-15, 18, 20-22" for 0-based [pages]; used in the mixed-scan error.
String _pageRanges(List<int> pages) {
  final parts = <String>[];
  var start = pages.first;
  var prev = start;
  for (var i = 1; i <= pages.length; i++) {
    if (i < pages.length && pages[i] == prev + 1) {
      prev = pages[i];
      continue;
    }
    parts.add(start == prev ? '${start + 1}' : '${start + 1}–${prev + 1}');
    if (i < pages.length) {
      start = pages[i];
      prev = start;
    }
  }
  return parts.join(', ');
}

ImportedBook buildPdfBook(List<List<PdfLine>> rawPages, List<PdfMark> bookmarks,
    {required String title, String? author}) {
  if (rawPages.every((p) => p.isEmpty)) {
    throw const PdfFormatError('This PDF has no text in it (it is probably '
        'scanned pages); reading scans is not supported yet.');
  }
  final empty = [
    for (var i = 0; i < rawPages.length; i++)
      if (rawPages[i].isEmpty) i
  ];
  // A few blank pages are normal (title pages, illustrations). Many empty
  // pages mean the file is only half text: importing it would shelve a book
  // that is mostly missing, so refuse with the page numbers instead.
  if (empty.length >= 3 && empty.length / rawPages.length >= 0.10) {
    throw PdfFormatError(
        'Pages ${_pageRanges(empty)} of ${rawPages.length} have no readable '
        'text (about ${(100 * empty.length / rawPages.length).round()}% of the file). '
        'If these are photographed pages, import them with Photos of pages instead.');
  }
  final pages = stripPageFurniture(rawPages);

  var marks = chooseChapters(
    bookmarks: _usable(bookmarks, pages),
    contents: _usable(resolvePrintedToc(findPrintedToc(pages), pages), pages),
    headings: _usable(findHeadings(pages), pages),
  );
  var pageRanges = false;
  if (marks.length < 2) {
    pageRanges = true;
    marks = [
      for (var p = 0; p < pages.length; p += 10)
        PdfMark('Pages ${p + 1}–${math.min(p + 10, pages.length)}', p),
    ];
  }
  // Anything before the first chapter (title page, preface…) is its own,
  // usually skippable, section.
  if (marks.first.page > 0 || marks.first.line > 0) {
    marks = [const PdfMark('Front matter', 0), ...marks];
  }

  final chapters = <ImportedChapter>[];
  for (var i = 0; i < marks.length; i++) {
    final start = marks[i];
    final end = i + 1 < marks.length ? marks[i + 1] : null;
    final lines = <PdfLine>[];
    final lastPage = end?.page ?? pages.length - 1;
    for (var p = start.page; p <= lastPage; p++) {
      final from = p == start.page ? start.line : 0;
      final to = end != null && p == end.page ? end.line : pages[p].length;
      if (from < to) lines.addAll(pages[p].sublist(from, to));
    }
    final paragraphs = toParagraphs(lines);
    final words = paragraphs.fold(0, (n, t) => n + t.split(' ').length);
    chapters.add(ImportedChapter(start.title,
        paragraphs: paragraphs,
        skippable: start.title == 'Front matter' || looksSkippable(start.title, words),
        // Page-range titles already say their page.
        page: pageRanges ? null : start.page + 1));
  }
  return ImportedBook(title, author, chapters);
}

/// Picks the chapter list. Bookmarks are the author's own and win, unless
/// another source finds clearly more chapters (bookmarks for parts only).
/// Between the printed contents and "Chapter …" headings the one covering
/// more of the book wins — a contents list can be cut short or have
/// unreadable page numbers — with headings preferred on a tie because they
/// give exact positions.
List<PdfMark> chooseChapters({
  required List<PdfMark> bookmarks,
  required List<PdfMark> contents,
  required List<PdfMark> headings,
}) {
  final alternative = contents.length > headings.length ? contents : headings;
  if (bookmarks.length >= 2 && alternative.length <= bookmarks.length * 1.5) {
    return bookmarks;
  }
  return alternative.length >= 2 ? alternative : bookmarks;
}

/// Keeps marks that point inside the document, in page order, one per spot.
List<PdfMark> _usable(List<PdfMark> marks, List<List<PdfLine>> pages) {
  final sorted = [
    for (final m in marks)
      if (m.page >= 0 && m.page < pages.length && m.title.isNotEmpty) m,
  ]..sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.line.compareTo(b.line));
  final out = <PdfMark>[];
  for (final m in sorted) {
    if (out.isNotEmpty && out.last.page == m.page && out.last.line == m.line) {
      // A parent bookmark and its first child on the same spot: keep the child.
      out[out.length - 1] = m;
      continue;
    }
    out.add(m);
  }
  return out;
}

/// Joins wrapped lines into paragraphs. A new paragraph starts at an
/// indented line, after extra space between lines, or after a short line
/// that ends a sentence; words split with a hyphen at a line end are
/// rejoined.
List<String> toParagraphs(List<PdfLine> lines) {
  if (lines.isEmpty) return const [];
  final lefts = [for (final l in lines) l.left]..sort();
  final margin = lefts[lefts.length ~/ 5]; // typical left edge
  final widths = [for (final l in lines) l.width]..sort();
  final fullWidth = widths[(widths.length * 0.8).floor().clamp(0, widths.length - 1)];
  // Typical distance between consecutive lines; noticeably more means a
  // paragraph break in books that space paragraphs instead of indenting.
  final steps = [
    for (var i = 1; i < lines.length; i++)
      if (lines[i].page == lines[i - 1].page && lines[i].top > lines[i - 1].top)
        lines[i].top - lines[i - 1].top,
  ]..sort();
  final lineStep = steps.isEmpty ? double.infinity : steps[steps.length ~/ 2];

  final paragraphs = <String>[];
  var current = StringBuffer();
  PdfLine? prev;
  void flush() {
    final text = current.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty) paragraphs.add(text);
    current = StringBuffer();
  }

  for (final l in lines) {
    final text = l.text.trim();
    if (prev != null) {
      final prevShort = prev.width < fullWidth * 0.8;
      final prevEnds = RegExp(r'''[.!?:"'’”)\]]$''').hasMatch(prev.text.trim());
      // An indent starts a paragraph only after a finished line: the line
      // after a drop cap is indented too, mid-sentence.
      final indented = l.left > margin + 6 && (prevEnds || prevShort);
      final gap = l.page == prev.page && l.top - prev.top > lineStep * 1.3;
      final sceneBreak = RegExp(r'^[\s*#~•·◇-]{3,}$').hasMatch(text);
      if (indented || gap || sceneBreak || (prevShort && prevEnds)) {
        flush();
      }
    }
    final buffered = current.toString().trimRight();
    final split = RegExp(r'([A-Za-z]+)\s?[-\u2010\u2011\u00AD]$').firstMatch(buffered);
    final continues = split != null &&
        (RegExp(r'^[a-z]').hasMatch(text) ||
            // "MAR-" + "MALADE" in all-caps text.
            (RegExp(r'^[A-Z]+$').hasMatch(split.group(1)!) &&
                RegExp(r'^[A-Z]{2}').hasMatch(text)));
    if (continues) {
      // "fortu-" + "nately" → "fortunately".
      current = StringBuffer(buffered.substring(0, split.start + split.group(1)!.length))
        ..write(text);
    } else {
      if (current.isNotEmpty) current.write(' ');
      current.write(text);
    }
    if (RegExp(r'^[\s*#~•·◇-]{3,}$').hasMatch(text)) flush();
    prev = l;
  }
  flush();
  return paragraphs;
}
