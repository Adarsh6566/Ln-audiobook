/// The bookshelf: every web novel you've started, its chapters so far and
/// where you stopped. Stored as JSON in the app's private folder.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../books/imported_book.dart';
import '../services/disk_usage.dart';
import '../text/telugu.dart';
import '../web/chapter_extractor.dart';
import '../web/toc_discoverer.dart';

class ChapterRef {
  final Uri url;
  String title;

  /// Front/back matter in a PDF/EPUB: dimmed in lists and skipped when
  /// reading on from the previous chapter.
  final bool skippable;

  /// The chapter number the site's index gave it, when it did. Old shelves
  /// have no key and read as null.
  int? number;

  /// First page of the chapter in a PDF (1-based), when the file's outline
  /// or contents gave one. Old shelves have no key and read as null.
  int? page;

  ChapterRef(this.url, this.title,
      {this.skippable = false, this.number, this.page});

  Map<String, Object> toJson() => {
        'url': '$url',
        'title': title,
        if (skippable) 'skippable': true,
        if (number != null) 'number': number!,
        if (page != null) 'page': page!,
      };

  factory ChapterRef.fromJson(Map json) => ChapterRef(
      Uri.parse(json['url'] as String), json['title'] as String,
      skippable: json['skippable'] as bool? ?? false,
      number: json['number'] as int?,
      page: json['page'] as int?);
}

/// Where a book's text comes from: chapters fetched from the web as you
/// go, a PDF/EPUB whose chapters were all extracted on import, or photos of
/// printed pages read with OCR.
enum BookKind { web, epub, pdf, photos }

/// Where you stopped in a chapter: sentence [sentence] of [total] (0 when
/// the length wasn't known, from books saved before bookmarks existed).
typedef ChapterMark = ({int sentence, int total});

class Book {
  final String id;
  final BookKind kind;
  String title;
  final List<ChapterRef> chapters;
  int chapterIndex;
  int sentenceIndex;

  /// A bookmark in every chapter you left part-way, so going back to one
  /// carries on from there instead of its first sentence.
  final Map<int, ChapterMark> marks;

  /// Keep going into the next chapter automatically.
  bool continuous;
  DateTime updatedAt;

  /// The book's text is substantially Telugu (set on import from the
  /// chapter paragraphs). Old shelves have no key and read as false.
  bool telugu;

  /// Custom cover: file name under <library>/covers/ (EPUB art, PDF first
  /// page). Null means the generated cover. Old shelves have no key.
  String? cover;

  /// Generated-cover family (paper, bookbinder, regional, lens, inkmist),
  /// picked from the book kind when the book is added. Old shelves have no
  /// key and read as null until the book is touched by an add path.
  String? coverFamily;

  /// Stable pick within the family, from the book id. Old shelves have no
  /// key. A shelf-aware least-used de-dup is a documented follow-up:
  /// creation has no shelf context, and this hash is stable and kind-varied.
  int? coverSeed;

  /// Pinned by the user. Old shelves have no key and read as false.
  bool favourite;

  /// Narrator picked for this book alone; null means the app-wide voice.
  /// Old shelves have no key and read as null.
  String? voiceId;

  /// Playback speed picked for this book alone; null means the app-wide
  /// speed. Old shelves have no key and read as null.
  double? speed;

  /// When the book joined the shelf (sorting by "date added"). Old shelves
  /// have no key and read as [updatedAt].
  final DateTime addedAt;

  /// In the trash since this time; null means on the shelf. Old shelves
  /// have no key and read as null.
  DateTime? deletedAt;

  /// The web novel's index page, once its full chapter list was read (the
  /// list then sits in [chapters]; unread ones download when opened). Old
  /// shelves have no key and keep following "next" links.
  Uri? tocUrl;

  /// When the index was last read; null if never.
  DateTime? tocCheckedAt;

  Book({
    required this.id,
    this.kind = BookKind.web,
    required this.title,
    required this.chapters,
    this.chapterIndex = 0,
    this.sentenceIndex = 0,
    Map<int, ChapterMark>? marks,
    this.continuous = true,
    this.telugu = false,
    DateTime? updatedAt,
    this.cover,
    this.coverFamily,
    this.coverSeed,
    this.favourite = false,
    this.voiceId,
    this.speed,
    DateTime? addedAt,
    this.deletedAt,
    this.tocUrl,
    this.tocCheckedAt,
  })  : marks = marks ?? {},
        updatedAt = updatedAt ?? DateTime.now(),
        addedAt = addedAt ?? updatedAt ?? DateTime.now();

  /// The sentence to carry on from in [chapter]: its bookmark, or 0. A
  /// chapter heard to its last sentence starts over.
  int resumeAt(int chapter) {
    if (chapter == chapterIndex) return sentenceIndex;
    final m = marks[chapter];
    if (m == null || m.total > 0 && m.sentence >= m.total - 1) return 0;
    return m.sentence;
  }

  /// Moves your place to [chapter]'s bookmark, leaving one where you were.
  void moveTo(int chapter) {
    if (chapter == chapterIndex) return;
    if (sentenceIndex > 0) {
      marks[chapterIndex] =
          (sentence: sentenceIndex, total: marks[chapterIndex]?.total ?? 0);
    }
    sentenceIndex = resumeAt(chapter);
    chapterIndex = chapter;
  }

  /// Empty web books (no chapters yet) have no host (issue #4).
  String get host => chapters.isEmpty ? '' : chapters.first.url.host;

  /// Shown under the title: the website, or "EPUB"/"PDF".
  String get origin => switch (kind) {
        BookKind.web => host.replaceFirst('www.', ''),
        BookKind.epub => 'EPUB',
        BookKind.pdf => 'PDF',
        BookKind.photos => 'Photos',
      };

  ChapterRef? get currentChapter =>
      chapterIndex < chapters.length ? chapters[chapterIndex] : null;

  Map<String, Object> toJson() {
    final coverName = cover;
    final family = coverFamily;
    final seed = coverSeed;
    final trashedAt = deletedAt;
    return {
      'id': id,
      'kind': kind.name,
      'title': title,
      'chapters': [for (final c in chapters) c.toJson()],
      'chapterIndex': chapterIndex,
      'sentenceIndex': sentenceIndex,
      'marks': {
        for (final MapEntry(:key, :value) in marks.entries)
          '$key': [value.sentence, value.total],
      },
      'continuous': continuous,
      'telugu': telugu,
      'updatedAt': updatedAt.toIso8601String(),
      if (coverName != null) 'cover': coverName,
      if (family != null) 'coverFamily': family,
      if (seed != null) 'coverSeed': seed,
      'favourite': favourite,
      if (voiceId != null) 'voiceId': voiceId!,
      if (speed != null) 'speed': speed!,
      'addedAt': addedAt.toIso8601String(),
      if (trashedAt != null) 'deletedAt': trashedAt.toIso8601String(),
      if (tocUrl != null) 'tocUrl': '$tocUrl',
      if (tocCheckedAt != null) 'tocCheckedAt': tocCheckedAt!.toIso8601String(),
    };
  }

  factory Book.fromJson(Map json) => Book(
        id: json['id'] as String,
        kind: BookKind.values.asNameMap()[json['kind']] ?? BookKind.web,
        title: json['title'] as String,
        chapters: [
          for (final c in json['chapters'] as List) ChapterRef.fromJson(c as Map),
        ],
        chapterIndex: json['chapterIndex'] as int,
        sentenceIndex: json['sentenceIndex'] as int,
        marks: {
          for (final MapEntry(:key, :value) in (json['marks'] as Map? ?? {}).entries)
            int.parse(key as String): (
              sentence: (value as List)[0] as int,
              total: value[1] as int,
            ),
        },
        continuous: json['continuous'] as bool? ?? true,
        telugu: json['telugu'] as bool? ?? false,
        cover: json['cover'] as String?,
        coverFamily: json['coverFamily'] as String?,
        coverSeed: json['coverSeed'] as int?,
        favourite: json['favourite'] as bool? ?? false,
        voiceId: json['voiceId'] as String?,
        speed: (json['speed'] as num?)?.toDouble(),
        addedAt: DateTime.tryParse(json['addedAt'] as String? ?? ''),
        deletedAt: DateTime.tryParse(json['deletedAt'] as String? ?? ''),
        tocUrl: json['tocUrl'] is String ? Uri.tryParse(json['tocUrl'] as String) : null,
        tocCheckedAt: DateTime.tryParse(json['tocCheckedAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      );
}

class Library extends ChangeNotifier {
  final Directory root;

  /// Every book, including the trash. [books] is the visible shelf.
  final List<Book> _books;

  /// The shelf: books not in the trash, most recently used first. A fresh
  /// list each time, so callers iterating it can't disturb trash state.
  List<Book> get books =>
      _books.where((b) => b.deletedAt == null).toList();

  /// Trashed books, most recently trashed first.
  List<Book> get trashed => _books.where((b) => b.deletedAt != null).toList()
    ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));

  Library._(this.root, this._books);

  File get _file => File(p.join(root.path, 'library.json'));

  static Future<Library> open(Directory root) async {
    await root.create(recursive: true);
    final lib = Library._(root, []);
    if (await lib._file.exists()) {
      try {
        final list = jsonDecode(await lib._file.readAsString()) as List;
        lib._books.addAll(list.map((b) => Book.fromJson(b as Map)));
      } on FormatException {
        // Keep the broken file for inspection instead of overwriting it.
        await lib._file.rename('${lib._file.path}.broken');
      } on TypeError {
        // Right JSON shape, wrong types (corrupt or newer file): same
        // treatment as corrupt text — quarantine, never crash startup.
        await lib._file.rename('${lib._file.path}.broken');
      }
    }
    lib._sort();
    await lib._checkAudioFormat();
    return lib;
  }

  /// Bumped whenever chapters are cut into utterances differently: audio
  /// made the old way no longer lines up with the sentences, so it goes.
  // 3: abbreviations spelled out ("Mister Fool"), so their audio changed.
  // 4: numbers spelled out, and every sentence brought to a louder level.
  static const audioFormat = 4;

  File get _audioFormatFile => File(p.join(root.path, 'audio', 'format'));

  Future<void> _checkAudioFormat() async {
    final marker = _audioFormatFile;
    if (await marker.exists() &&
        (await marker.readAsString()).trim() == '$audioFormat') {
      return;
    }
    await deleteAudio();
  }

  Book? byId(String id) {
    for (final b in _books) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Generated-cover identity: the family comes from the kind first (PDFs
  /// look like paper, EPUBs like cloth binding), then the Telugu set for
  /// regional-language books, then lens for photos and ink-mist for web
  /// novels; the seed is stable from the id. Only fills gaps, never
  /// overwrites, so old books keep whatever they already saved.
  static void _assignCover(Book book) {
    if (book.coverFamily == null) {
      if (book.kind == BookKind.pdf) {
        book.coverFamily = 'paper';
      } else if (book.kind == BookKind.epub) {
        book.coverFamily = 'bookbinder';
      } else if (book.telugu) {
        book.coverFamily = 'regional';
      } else if (book.kind == BookKind.photos) {
        book.coverFamily = 'lens';
      } else {
        book.coverFamily = 'inkmist';
      }
    }
    book.coverSeed ??= book.id.hashCode & 0x7fffffff;
  }

  /// Starts a book from its first fetched chapter, or returns the existing
  /// book if this chapter's URL is already on the shelf (jumping to it).
  Future<Book> addFromChapter(ExtractedChapter chapter,
      {bool continuous = true}) async {
    for (final book in _books) {
      final i = book.chapters.indexWhere((c) => c.url == chapter.url);
      if (i >= 0) {
        book.moveTo(i);
        _assignCover(book);
        await saveChapter(book, i, chapter);
        await touch(book);
        return book;
      }
    }
    final book = Book(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      title: guessBookTitle(chapter),
      chapters: [ChapterRef(chapter.url, chapter.title)],
      continuous: continuous,
    );
    _assignCover(book);
    _books.add(book);
    await saveChapter(book, 0, chapter);
    await touch(book);
    return book;
  }

  /// Puts a web novel on the shelf from one chapter's address without
  /// downloading anything: its text is fetched when the chapter is opened,
  /// and the index screen finds the rest of the chapter list. [indexUrl],
  /// when the source knows the novel's own page, is where that list is read.
  /// Returns the existing book if the chapter is already on the shelf.
  Future<Book> addWebBook(Uri chapterUrl,
      {required String title, Uri? indexUrl, bool continuous = true}) async {
    for (final book in _books) {
      final i = book.chapters.indexWhere((c) => c.url == chapterUrl);
      if (i >= 0) return book;
    }
    final book = Book(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      title: title,
      chapters: [ChapterRef(chapterUrl, title)],
      continuous: continuous,
      tocUrl: indexUrl,
    );
    _assignCover(book);
    _books.add(book);
    await touch(book);
    return book;
  }

  /// Starts a book from one web page that holds several chapters (see
  /// [ChapterExtractor.extractChapters]); every part is saved now. If the
  /// page is already on the shelf, returns that book instead.
  Future<Book> addFromParts(List<ExtractedChapter> parts,
      {bool continuous = true}) async {
    if (parts.length == 1) {
      return addFromChapter(parts.first, continuous: continuous);
    }
    for (final book in _books) {
      if (book.chapters.any((c) => c.url == parts.first.url)) {
        _assignCover(book);
        await touch(book);
        return book;
      }
    }
    final book = Book(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      title: guessBookTitle(parts.first),
      chapters: [for (final part in parts) ChapterRef(part.url, part.title)],
      continuous: continuous,
    );
    _assignCover(book);
    _books.add(book);
    for (final (i, part) in parts.indexed) {
      await saveChapter(book, i, part);
    }
    await touch(book);
    return book;
  }

  /// A web book cut from one page: its chapters are all known up front, so
  /// it is browsed from a chapter list like a PDF/EPUB.
  static bool isSplitPage(Book book) =>
      book.kind == BookKind.web &&
      book.chapters.any((c) => c.url.fragment.startsWith('part-'));

  /// Shelves a PDF/EPUB: every chapter's text is saved now, so reading
  /// never has to open the file again. Starts at the first real chapter.
  Future<Book> addImported(ImportedBook imported, BookKind kind) async {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final refs = [
      for (final (i, c) in imported.chapters.indexed)
        ChapterRef(Uri(scheme: 'book', host: id, path: '/$i'), c.title,
            skippable: c.skippable, page: c.page),
    ];
    final firstStory = refs.indexWhere((r) => !r.skippable);
    final book = Book(
      id: id,
      kind: kind,
      title: imported.title,
      chapters: refs,
      chapterIndex: firstStory < 0 ? 0 : firstStory,
      telugu: _isTeluguBook(imported),
    );
    _assignCover(book);
    for (final (i, c) in imported.chapters.indexed) {
      await saveChapter(
          book,
          i,
          ExtractedChapter(
            url: refs[i].url,
            title: c.title,
            paragraphs: c.paragraphs ?? const [],
            next: null,
            previous: null,
            method: ExtractMethod.heuristic,
            tabTitle: imported.title,
          ));
    }
    _books.add(book);
    await touch(book);
    return book;
  }

  /// Adds [chapters] to the end of a photo book (pages scanned in a later
  /// sitting). Your place in the book is left where it was.
  Future<void> appendImported(Book book, List<ImportedChapter> chapters) async {
    for (final c in chapters) {
      final i = book.chapters.length;
      final ref = ChapterRef(Uri(scheme: 'book', host: book.id, path: '/$i'),
          c.title, skippable: c.skippable);
      book.chapters.add(ref);
      await saveChapter(
          book,
          i,
          ExtractedChapter(
            url: ref.url,
            title: c.title,
            paragraphs: c.paragraphs ?? const [],
            next: null,
            previous: null,
            method: ExtractMethod.heuristic,
            tabTitle: book.title,
          ));
    }
    await touch(book);
  }

  Future<void> remove(Book book) async {
    _books.remove(book);
    final dir = Directory(p.join(root.path, 'books', book.id));
    if (await dir.exists()) await dir.delete(recursive: true);
    final cover = coverFile(book);
    if (cover != null) await cover.delete();
    await deleteAudio(book);
    await save();
  }

  /// Hides [book] from the shelf without deleting its chapters, audio or
  /// cover, so it can come back with [restore] or go for good in
  /// [purgeExpiredTrash].
  Future<void> moveToTrash(Book book) async {
    book.deletedAt = DateTime.now();
    await save();
  }

  /// Returns a trashed book to the shelf as most recently used.
  Future<void> restore(Book book) async {
    book.deletedAt = null;
    await touch(book);
  }

  /// Deletes books trashed more than 30 days ago, with their chapters,
  /// audio and covers.
  Future<void> purgeExpiredTrash() async {
    final now = DateTime.now();
    final expired = _books
        .where((b) =>
            b.deletedAt != null &&
            now.difference(b.deletedAt!) > const Duration(days: 30))
        .toList();
    for (final book in expired) {
      await remove(book);
    }
  }

  /// Custom covers (EPUB art, PDF first pages) live here, one file per
  /// book, referenced by [Book.cover]. Generated covers need no storage.
  Directory get _coversDir => Directory(p.join(root.path, 'covers'));

  /// The book's saved cover image, or null (use the generated cover).
  /// A missing file falls back the same way, so a deleted file never
  /// breaks the shelf.
  File? coverFile(Book book) {
    final name = book.cover;
    if (name == null) return null;
    final file = File(p.join(_coversDir.path, name));
    return file.existsSync() ? file : null;
  }

  /// Saves [png] as this book's cover (overwrites any previous one).
  Future<void> saveCoverBytes(Book book, Uint8List png) async {
    await _coversDir.create(recursive: true);
    final name = '${book.id}.png';
    final tmp = File(p.join(_coversDir.path, '$name.tmp'));
    await tmp.writeAsBytes(png);
    await tmp.rename(p.join(_coversDir.path, name));
    book.cover = name;
    await touch(book);
  }

  /// Forgets a custom cover; the generated one takes over.
  Future<void> clearCover(Book book) async {
    final file = coverFile(book);
    book.cover = null;
    if (file != null && await file.exists()) await file.delete();
    await touch(book);
  }

  /// Marks [book] as most recently used and saves.
  /// Merges a web novel's index into [book] without disturbing progress:
  /// chapters already on the shelf keep their positions (progress, bookmarks
  /// and cached text are tied to them), and indexed chapters not yet on the
  /// shelf are added after the last one that matches. Returns how many were
  /// added. A book that was started mid-novel therefore lists only that
  /// chapter onward. An index that contains none of the book's chapters is
  /// ignored (wrong page).
  Future<int> applyToc(Book book, Uri tocUrl, List<TocEntry> entries) async {
    if (book.kind != BookKind.web || entries.isEmpty) return 0;
    final pos = {for (final (i, e) in entries.indexed) tocKey(e.url): i};
    final have = [for (final c in book.chapters) tocKey(c.url)];
    final matched = [for (final k in have) if (pos.containsKey(k)) pos[k]!];
    if (book.chapters.isNotEmpty && matched.isEmpty) return 0;

    var added = 0;
    final known = {...have};
    final last = matched.isEmpty ? -1 : matched.reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < book.chapters.length; i++) {
      final k = pos[have[i]];
      if (k != null) book.chapters[i].number ??= entries[k].number;
    }
    // Only after the last known chapter: inserting earlier would renumber
    // the cached text, audio and bookmarks that are keyed by position, and
    // would move the chapter the reader may be playing right now.
    for (var i = last + 1; i < entries.length; i++) {
      final e = entries[i];
      if (!known.add(tocKey(e.url))) continue;
      book.chapters.add(ChapterRef(e.url, e.title, number: e.number));
      added++;
    }
    book.tocUrl = tocUrl;
    book.tocCheckedAt = DateTime.now();
    await save();
    return added;
  }

  Future<void> touch(Book book) async {
    book.updatedAt = DateTime.now();
    await save();
  }

  /// Saves run one after another: two at once would write the same
  /// temporary file and could leave a half-written library behind.
  Future<void> _saving = Future.value();

  Future<void> save() {
    _sort();
    final json = jsonEncode([for (final b in _books) b.toJson()]);
    final done = _saving.catchError((Object _) {}).then((_) async {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(json);
      await tmp.rename(_file.path); // atomic: never a half-written library
      notifyListeners();
    });
    _saving = done;
    return done;
  }

  void _sort() => _books.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  // ── Chapter text cache ─────────────────────────────────────────────────

  File _chapterFile(Book book, int index) =>
      File(p.join(root.path, 'books', book.id, 'chapter_$index.json'));

  Future<ExtractedChapter?> loadChapter(Book book, int index) async {
    final file = _chapterFile(book, index);
    if (!await file.exists()) return null;
    try {
      return ExtractedChapter.fromJson(
          jsonDecode(await file.readAsString()) as Map);
    } on FormatException {
      return null;
    } on TypeError {
      // Right JSON shape, wrong types (corrupt or newer file): treat as
      // missing, never crash the reader.
      return null;
    }
  }

  Future<void> saveChapter(Book book, int index, ExtractedChapter chapter) async {
    final file = _chapterFile(book, index);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(chapter.toJson()));
    await tmp.rename(file.path); // atomic: never a half-written chapter
  }

  // ── Generated audio ────────────────────────────────────────────────────

  Directory audioDir(Book book, [int? chapter]) => Directory(p.joinAll([
        root.path,
        'audio',
        book.id,
        if (chapter != null) 'ch_$chapter',
      ]));

  File audioFile(Book book, int chapter, int sentence) => File(p.join(
      audioDir(book, chapter).path,
      's_${sentence.toString().padLeft(5, '0')}.wav'));

  /// Frees space: audio for other books, and for this book's chapters
  /// outside [keepFrom]..[keepTo].
  Future<void> pruneAudio(Book book, {required int keepFrom, required int keepTo}) async {
    final all = Directory(p.join(root.path, 'audio'));
    if (!await all.exists()) return;
    await for (final bookDir in all.list()) {
      if (bookDir is! Directory) continue;
      if (p.basename(bookDir.path) != book.id) {
        await bookDir.delete(recursive: true);
        continue;
      }
      await for (final chDir in bookDir.list()) {
        final n = int.tryParse(p.basename(chDir.path).replaceFirst('ch_', ''));
        if (n != null && (n < keepFrom || n > keepTo)) {
          await chDir.delete(recursive: true);
        }
      }
    }
  }

  /// Size of the generated-audio cache (all books).
  Future<int> audioBytes() => directoryBytes(Directory(p.join(root.path, 'audio')));

  Future<void> deleteAudio([Book? book]) async {
    final dir = book == null
        ? Directory(p.join(root.path, 'audio'))
        : audioDir(book);
    if (await dir.exists()) await dir.delete(recursive: true);
    if (book == null) {
      await _audioFormatFile.parent.create(recursive: true);
      await _audioFormatFile.writeAsString('$audioFormat');
    }
  }
}

/// Whether an imported book reads as Telugu: more than a trace of its
/// paragraphs contain Telugu script. Kind-agnostic: EPUB, PDF and photo
/// books all arrive here with their full text. Web books are left false;
/// their text arrives chapter by chapter (follow-up).
bool _isTeluguBook(ImportedBook imported) {
  final texts = <String>[
    for (final c in imported.chapters) ...?c.paragraphs,
  ];
  return teluguShare(texts) > 0.05;
}

final _separators = RegExp(r'\s+[-|–—:•·]\s+');
final _chapterWords = RegExp(
    r'^(chapter|ch\.?|episode|ep\.?|part|vol(ume)?\.?|prologue|epilogue)\b|^\d+[.:]',
    caseSensitive: false);
const _genericSegments = {
  'novel', 'novels', 'fiction', 'book', 'books', 'read', 'series', 'story',
  'stories', 'works', 'chapter', 'chapters', 'b', 's', 'n',
};

/// "1. Good Morning Brother - Mother of Learning | Royal Road" → "Mother of
/// Learning". Falls back to the novel's slug in the URL, then the site name.
String guessBookTitle(ExtractedChapter chapter) {
  final chapterTitle = chapter.title.toLowerCase();
  final parts = chapter.tabTitle
      .split(_separators)
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .where((s) => !chapterTitle.contains(s.toLowerCase()))
      .where((s) => !s.toLowerCase().contains(chapterTitle))
      .where((s) => !_chapterWords.hasMatch(s))
      .toList();
  if (parts.length > 1) parts.removeLast(); // usually the site's name
  if (parts.isNotEmpty) return parts.first;

  for (final segment in chapter.url.pathSegments) {
    final s = segment.toLowerCase();
    if (_genericSegments.contains(s) || RegExp(r'^\d+$').hasMatch(s)) continue;
    if (s.contains('chapter') || RegExp(r'^(ch|c|mw)?-?\d').hasMatch(s)) continue;
    return s
        .split(RegExp(r'[-_]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }
  return chapter.url.host.replaceFirst('www.', '');
}
