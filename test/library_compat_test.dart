/// A shelf saved by version 0.4.0 (before photo books and Find a book) must
/// open and behave exactly as before, and new photo books must survive a
/// save and reload next to the old kinds.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/books/imported_book.dart';
import 'package:audiobook/library/library.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

/// library.json as 0.4.0 wrote it: one book of each kind it had.
const _v040 = '''[
 {"id":"web1","kind":"web","title":"Mother of Learning",
  "chapters":[{"url":"https://www.royalroad.com/fiction/1/x/chapter/1/a","title":"Chapter 1"},
              {"url":"https://www.royalroad.com/fiction/1/x/chapter/2/b","title":"Chapter 2"}],
  "chapterIndex":1,"sentenceIndex":7,"marks":{"0":[12,40]},"continuous":false,
  "updatedAt":"2026-11-01T10:00:00.000"},
 {"id":"epub1","kind":"epub","title":"Dune",
  "chapters":[{"url":"book://epub1/0","title":"Cover","skippable":true},
              {"url":"book://epub1/1","title":"Chapter One"}],
  "chapterIndex":1,"sentenceIndex":0,"marks":{},"continuous":true,
  "updatedAt":"2026-11-02T10:00:00.000"},
 {"id":"pdf1","kind":"pdf","title":"Manual",
  "chapters":[{"url":"book://pdf1/0","title":"Part 1"}],
  "chapterIndex":0,"sentenceIndex":3,"marks":{"0":[3,9]},
  "updatedAt":"2026-11-03T10:00:00.000"},
 {"id":"old","title":"Saved before kinds existed",
  "chapters":[{"url":"https://example.com/c1","title":"C1"}],
  "chapterIndex":0,"sentenceIndex":0}
]''';

Future<Library> _openWith(String json) async {
  final dir = Directory.systemTemp.createTempSync('compat');
  Directory('${dir.path}/lib').createSync();
  File('${dir.path}/lib/library.json').writeAsStringSync(json);
  return Library.open(Directory('${dir.path}/lib'));
}

void main() {
  test('a 0.4.0 shelf opens with every book, place and bookmark intact',
      () async {
    final lib = await _openWith(_v040);
    expect(lib.books, hasLength(4));
    // Most recently updated first, as before (a book saved with no date
    // counts as just now, so it leads; the rest follow by their dates).
    expect(lib.books.map((b) => b.id), ['old', 'pdf1', 'epub1', 'web1']);

    final web = lib.byId('web1')!;
    expect(web.kind, BookKind.web);
    expect(web.chapterIndex, 1);
    expect(web.sentenceIndex, 7);
    expect(web.continuous, isFalse);
    expect(web.marks[0], (sentence: 12, total: 40));
    expect(web.origin, 'royalroad.com');

    final epub = lib.byId('epub1')!;
    expect(epub.kind, BookKind.epub);
    expect(epub.chapters.first.skippable, isTrue);
    expect(epub.origin, 'EPUB');

    final pdf = lib.byId('pdf1')!;
    expect(pdf.kind, BookKind.pdf);
    expect(pdf.resumeAt(0), 3);
    expect(pdf.origin, 'PDF');

    // No "kind" at all: a web novel, as always.
    expect(lib.byId('old')!.kind, BookKind.web);
  });

  test('saving rewrites the old books without changing them', () async {
    final lib = await _openWith(_v040);
    await lib.save();
    final saved = jsonDecode(
        File('${lib.root.path}/library.json').readAsStringSync()) as List;
    final web = saved.firstWhere((b) => b['id'] == 'web1') as Map;
    expect(web['kind'], 'web');
    expect(web['chapterIndex'], 1);
    expect(web['sentenceIndex'], 7);
    expect(web['marks'], {'0': [12, 40]});
    expect(web['continuous'], false);
    final epub = saved.firstWhere((b) => b['id'] == 'epub1') as Map;
    expect((epub['chapters'] as List).first['skippable'], true);
  });

  test('photo books save and reload beside the old kinds; pages can be added',
      () async {
    final lib = await _openWith(_v040);
    final photos = await lib.addImported(
        const ImportedBook('Scanned pages', null, [
          ImportedChapter('Part 1', paragraphs: ['One.', 'Two.']),
        ]),
        BookKind.photos);
    expect(photos.origin, 'Photos');

    await lib.appendImported(photos, const [
      ImportedChapter('Part 2', paragraphs: ['Three.']),
    ]);
    expect(photos.chapters.map((c) => c.title), ['Part 1', 'Part 2']);
    expect((await lib.loadChapter(photos, 1))!.paragraphs, ['Three.']);

    final again = await Library.open(lib.root);
    expect(again.books, hasLength(5));
    final back = again.byId(photos.id)!;
    expect(back.kind, BookKind.photos);
    expect(back.chapters, hasLength(2));
    expect(again.byId('web1')!.kind, BookKind.web);
  });

  test('an unknown kind (a newer app wrote it) falls back to a web book',
      () async {
    final lib = await _openWith('[{"id":"x","kind":"hologram","title":"T",'
        '"chapters":[{"url":"https://a.b/c","title":"C"}],'
        '"chapterIndex":0,"sentenceIndex":0}]');
    expect(lib.books.single.kind, BookKind.web);
  });

  test('books without a cover key predate covers and use generated art',
      () async {
    final lib = await _openWith(_v040);
    expect(lib.byId('web1')!.cover, isNull);
    expect(lib.coverFile(lib.byId('web1')!), isNull);
  });

  test('a saved cover survives reload; clearing returns to generated art',
      () async {
    final lib = await _openWith(_v040);
    final book = lib.byId('pdf1')!;
    // Minimal valid PNG (1x1): magic + IHDR + IEND.
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      ...[0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0],
      ...[0x90, 0x77, 0x53, 0xDE, 0, 0, 0, 0, 73, 69, 78, 68, 0xAE, 0x42, 0x60, 0x82],
    ]);
    await lib.saveCoverBytes(book, png);
    expect(book.cover, isNotNull);
    expect(lib.coverFile(book)!.existsSync(), isTrue);

    final again = await Library.open(lib.root);
    expect(again.byId('pdf1')!.cover, book.cover);
    expect(again.coverFile(again.byId('pdf1')!)!.existsSync(), isTrue);

    await again.clearCover(again.byId('pdf1')!);
    expect(again.byId('pdf1')!.cover, isNull);
    expect(again.coverFile(again.byId('pdf1')!), isNull);
  });

  test('books saved without a telugu key predate detection and read as English',
      () async {
    final lib = await _openWith(_v040);
    for (final id in ['web1', 'epub1', 'pdf1', 'old']) {
      expect(lib.byId(id)!.telugu, isFalse, reason: id);
    }
  });

  test('imported Telugu books are flagged; the flag survives a reload',
      () async {
    final lib = await _openWith(_v040);
    final teluguBook = await lib.addImported(
        const ImportedBook('Telugu Novel', null, [
          ImportedChapter('Part 1', paragraphs: [
            'అతను ఇంటికి వెళ్ళాడు.',
            'ఆమె పుస్తకం చదివింది.',
            'వారు మాట్లాడుకున్నారు.',
          ]),
        ]),
        BookKind.epub);
    expect(teluguBook.telugu, isTrue);
    final englishBook = await lib.addImported(
        const ImportedBook('English Novel', null, [
          ImportedChapter('Part 1', paragraphs: ['One.', 'Two.']),
        ]),
        BookKind.pdf);
    expect(englishBook.telugu, isFalse);

    final again = await Library.open(lib.root);
    expect(again.byId(teluguBook.id)!.telugu, isTrue);
    expect(again.byId(englishBook.id)!.telugu, isFalse);
  });

  test('books without the new keys predate covers, favourites and trash',
      () async {
    final lib = await _openWith(_v040);
    for (final id in ['web1', 'epub1', 'pdf1', 'old']) {
      final book = lib.byId(id)!;
      expect(book.coverFamily, isNull, reason: id);
      expect(book.coverSeed, isNull, reason: id);
      expect(book.favourite, isFalse, reason: id);
      expect(book.deletedAt, isNull, reason: id);
    }
    expect(lib.trashed, isEmpty);

    // Absent keys stay absent on save, except favourite which is always
    // written like continuous.
    await lib.save();
    final saved = jsonDecode(
        File('${lib.root.path}/library.json').readAsStringSync()) as List;
    final web = saved.firstWhere((b) => b['id'] == 'web1') as Map;
    expect(web.containsKey('coverFamily'), isFalse);
    expect(web.containsKey('coverSeed'), isFalse);
    expect(web.containsKey('deletedAt'), isFalse);
    expect(web['favourite'], isFalse);
  });

  test('favourite, trash date and cover identity survive a save and reload',
      () async {
    final lib = await _openWith(_v040);
    final book = lib.byId('web1')!;
    book.coverFamily = 'inkmist';
    book.coverSeed = 42;
    book.favourite = true;
    book.deletedAt = DateTime.parse('2026-11-10T10:00:00.000');
    await lib.save();

    final again = await Library.open(lib.root);
    final back = again.byId('web1')!;
    expect(back.coverFamily, 'inkmist');
    expect(back.coverSeed, 42);
    expect(back.favourite, isTrue);
    expect(back.deletedAt, DateTime.parse('2026-11-10T10:00:00.000'));
  });

  test('trashed books hide from the shelf but stay listed until restored',
      () async {
    final lib = await _openWith(_v040);
    await lib.moveToTrash(lib.byId('web1')!);
    await lib.moveToTrash(lib.byId('epub1')!);
    expect(lib.books.map((b) => b.id), ['old', 'pdf1']);
    // Most recently trashed first.
    expect(lib.trashed.map((b) => b.id), ['epub1', 'web1']);

    // Trash survives a restart, and trashed books stay resolvable.
    final again = await Library.open(lib.root);
    expect(again.books.map((b) => b.id), ['old', 'pdf1']);
    expect(again.trashed.map((b) => b.id), ['epub1', 'web1']);
    expect(again.byId('web1'), isNotNull);

    await again.restore(again.byId('web1')!);
    expect(again.books.first.id, 'web1');
    expect(again.trashed.map((b) => b.id), ['epub1']);
  });

  test('purgeExpiredTrash deletes only books trashed over 30 days ago',
      () async {
    final lib = await _openWith(_v040);
    lib.byId('web1')!.deletedAt =
        DateTime.now().subtract(const Duration(days: 31));
    lib.byId('epub1')!.deletedAt =
        DateTime.now().subtract(const Duration(days: 29));
    await lib.save();
    await lib.purgeExpiredTrash();
    expect(lib.byId('web1'), isNull);
    expect(lib.trashed.map((b) => b.id), ['epub1']);
    expect(lib.books.map((b) => b.id), ['old', 'pdf1']);

    // The survivor reloads still trashed.
    final again = await Library.open(lib.root);
    expect(again.byId('epub1')!.deletedAt, isNotNull);
    expect(again.books.map((b) => b.id), ['old', 'pdf1']);
  });

  test('new books get a cover family by kind and a stable seed', () async {
    final lib = await _openWith(_v040);
    final pdf = await lib.addImported(
        const ImportedBook('Manual', null, [
          ImportedChapter('Part 1', paragraphs: ['One.']),
        ]),
        BookKind.pdf);
    expect(pdf.coverFamily, 'paper');
    final epub = await lib.addImported(
        const ImportedBook('Novel', null, [
          ImportedChapter('Part 1', paragraphs: ['One.']),
        ]),
        BookKind.epub);
    expect(epub.coverFamily, 'bookbinder');
    final photos = await lib.addImported(
        const ImportedBook('Scans', null, [
          ImportedChapter('Part 1', paragraphs: ['One.']),
        ]),
        BookKind.photos);
    expect(photos.coverFamily, 'lens');
    // A Telugu photo book takes the regional set over the lens set.
    final telugu = await lib.addImported(
        const ImportedBook('Telugu Novel', null, [
          ImportedChapter('Part 1', paragraphs: [
            'అతను ఇంటికి వెళ్ళాడు.',
            'ఆమె పుస్తకం చదివింది.',
            'వారు మాట్లాడుకున్నారు.',
          ]),
        ]),
        BookKind.photos);
    expect(telugu.coverFamily, 'regional');
    for (final book in [pdf, epub, photos, telugu]) {
      expect(book.coverSeed, book.id.hashCode & 0x7fffffff);
    }

    // The assigned identity survives a reload.
    final again = await Library.open(lib.root);
    expect(again.byId(pdf.id)!.coverFamily, 'paper');
    expect(again.byId(pdf.id)!.coverSeed, pdf.coverSeed);
  });

  test('re-adding a known chapter keeps a custom cover family and seed',
      () async {
    ExtractedChapter chapter() => ExtractedChapter(
          url: Uri.parse('https://example.com/novel/ch1'),
          title: 'Chapter 1',
          paragraphs: const ['Hello.'],
          next: null,
          previous: null,
          method: ExtractMethod.heuristic,
          tabTitle: 'Novel | Site',
        );
    final lib = await _openWith(_v040);
    final book = await lib.addFromChapter(chapter());
    expect(book.coverFamily, 'inkmist');
    book.coverFamily = 'custom';
    book.coverSeed = 7;
    final same = await lib.addFromChapter(chapter());
    expect(identical(same, book), isTrue);
    expect(book.coverFamily, 'custom');
    expect(book.coverSeed, 7);
  });

  group('per-book playback preferences', () {
    test('old shelves read as no own voice or speed; date added = last used',
        () async {
      final lib = await _openWith(_v040);
      final b = lib.byId('web1')!;
      expect(b.voiceId, isNull);
      expect(b.speed, isNull);
      expect(b.addedAt, DateTime.parse('2026-11-01T10:00:00.000'));
    });

    test('voice, speed and date added survive a save and reload', () async {
      final lib = await _openWith(_v040);
      final b = lib.byId('web1')!;
      b.voiceId = 'alan';
      b.speed = 1.5;
      await lib.save();
      final again = Book.fromJson(b.toJson());
      expect((again.voiceId, again.speed), ('alan', 1.5));
      expect(again.addedAt, b.addedAt);
      // A book that never set them writes no such keys.
      expect(lib.byId('epub1')!.toJson().containsKey('speed'), isFalse);
    });
  });

  group('chapter index fields (0.5.3)', () {
    test('old shelves have no index and keep next-link behaviour', () async {
      final lib = await _openWith(_v040);
      final b = lib.byId('web1')!;
      expect(b.tocUrl, isNull);
      expect(b.tocCheckedAt, isNull);
      expect(b.chapters.every((c) => c.number == null), isTrue);
      expect(b.chapters, hasLength(2));
      final json = b.toJson();
      expect(json.containsKey('tocUrl'), isFalse);
      expect(json.containsKey('tocCheckedAt'), isFalse);
      expect((json['chapters'] as List).first, isNot(contains('number')));
    });

    test('index fields survive a save and reload', () async {
      final lib = await _openWith(_v040);
      final b = lib.byId('web1')!;
      b.tocUrl = Uri.parse('https://www.royalroad.com/fiction/1/x');
      b.tocCheckedAt = DateTime.parse('2026-12-01T00:00:00.000');
      b.chapters.first.number = 1;
      final again = Book.fromJson(b.toJson());
      expect(again.tocUrl, b.tocUrl);
      expect(again.tocCheckedAt, b.tocCheckedAt);
      expect(again.chapters.first.number, 1);
      expect(again.chapterIndex, 1);
    });
  });

  group('index-first fields (0.7.1)', () {
    test('old shelves have no page numbers and still load and save', () async {
      final lib = await _openWith(_v040);
      for (final b in lib.books) {
        expect(b.chapters.every((c) => c.page == null), isTrue);
        for (final c in b.toJson()['chapters'] as List) {
          expect(c, isNot(contains('page')));
        }
      }
    });

    test('a chapter page survives a save and reload', () {
      final b = Book.fromJson({
        'id': 'p',
        'kind': 'pdf',
        'title': 'T',
        'chapterIndex': 0,
        'sentenceIndex': 0,
        'chapters': [
          {'url': 'book://p/0', 'title': 'One', 'page': 12},
          {'url': 'book://p/1', 'title': 'Two'},
        ],
      });
      expect(b.chapters.map((c) => c.page), [12, null]);
      expect(Book.fromJson(b.toJson()).chapters.map((c) => c.page), [12, null]);
    });

    test('a web novel added by address has one chapter, no text, no index yet',
        () async {
      final lib = await _openWith(_v040);
      final u = Uri.parse('https://novel.test/n/chapter-1');
      final b = await lib.addWebBook(u,
          title: 'Novel', indexUrl: Uri.parse('https://novel.test/n'));
      expect(b.kind, BookKind.web);
      expect(b.chapters.single.url, u);
      expect(b.tocUrl, Uri.parse('https://novel.test/n'));
      expect(b.tocCheckedAt, isNull);
      expect(await lib.loadChapter(b, 0), isNull);
      // The same address again returns the same book.
      expect((await lib.addWebBook(u, title: 'Other')).id, b.id);
    });
  });
}
