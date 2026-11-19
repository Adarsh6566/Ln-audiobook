/// The bookshelf: every web novel you've started, its chapters so far and
/// where you stopped. Stored as JSON in the app's private folder.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../books/imported_book.dart';
import '../text/telugu.dart';
import '../web/chapter_extractor.dart';

class ChapterRef {
  final Uri url;
  String title;

  /// Front/back matter in a PDF/EPUB: dimmed in lists and skipped when
  /// reading on from the previous chapter.
  final bool skippable;

  ChapterRef(this.url, this.title, {this.skippable = false});

  Map<String, Object> toJson() =>
      {'url': '$url', 'title': title, if (skippable) 'skippable': true};

  factory ChapterRef.fromJson(Map json) => ChapterRef(
      Uri.parse(json['url'] as String), json['title'] as String,
      skippable: json['skippable'] as bool? ?? false);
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
  })  : marks = marks ?? {},
        updatedAt = updatedAt ?? DateTime.now();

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
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      );
}

class Library extends ChangeNotifier {
  final Directory root;
  final List<Book> books;

  Library._(this.root, this.books);

  File get _file => File(p.join(root.path, 'library.json'));

  static Future<Library> open(Directory root) async {
    await root.create(recursive: true);
    final lib = Library._(root, []);
    if (await lib._file.exists()) {
      try {
        final list = jsonDecode(await lib._file.readAsString()) as List;
        lib.books.addAll(list.map((b) => Book.fromJson(b as Map)));
      } on FormatException {
        // Keep the broken file for inspection instead of overwriting it.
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
    for (final b in books) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// Starts a book from its first fetched chapter, or returns the existing
  /// book if this chapter's URL is already on the shelf (jumping to it).
  Future<Book> addFromChapter(ExtractedChapter chapter,
      {bool continuous = true}) async {
    for (final book in books) {
      final i = book.chapters.indexWhere((c) => c.url == chapter.url);
      if (i >= 0) {
        book.moveTo(i);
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
    books.add(book);
    await saveChapter(book, 0, chapter);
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
    for (final book in books) {
      if (book.chapters.any((c) => c.url == parts.first.url)) {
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
    books.add(book);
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
            skippable: c.skippable),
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
    books.add(book);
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
    books.remove(book);
    final dir = Directory(p.join(root.path, 'books', book.id));
    if (await dir.exists()) await dir.delete(recursive: true);
    final cover = coverFile(book);
    if (cover != null) await cover.delete();
    await deleteAudio(book);
    await save();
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
    await File(p.join(_coversDir.path, name)).writeAsBytes(png);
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
  Future<void> touch(Book book) async {
    book.updatedAt = DateTime.now();
    await save();
  }

  /// Saves run one after another: two at once would write the same
  /// temporary file and could leave a half-written library behind.
  Future<void> _saving = Future.value();

  Future<void> save() {
    _sort();
    final json = jsonEncode([for (final b in books) b.toJson()]);
    final done = _saving.catchError((Object _) {}).then((_) async {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(json);
      await tmp.rename(_file.path); // atomic: never a half-written library
      notifyListeners();
    });
    _saving = done;
    return done;
  }

  void _sort() => books.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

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
    }
  }

  Future<void> saveChapter(Book book, int index, ExtractedChapter chapter) async {
    final file = _chapterFile(book, index);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(chapter.toJson()));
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
