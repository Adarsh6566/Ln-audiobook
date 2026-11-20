/// Kill-mid-write must never corrupt a shelf, settings file, chapter cache
/// or site-recipe store: every writer goes through a `.tmp` file first.
/// Corrupt files (bad text or right JSON with wrong types) must degrade
/// gracefully instead of crashing startup (issue #6).
library;

import 'dart:io';

import 'package:audiobook/library/library.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

ExtractedChapter _chapter() => ExtractedChapter(
      url: Uri.parse('https://novel.test/ch0'),
      title: 'Chapter 0',
      paragraphs: const ['First line. Second line.'],
      next: null,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: 'Chapter 0 - Test',
    );

void main() {
  group('chapter cache (issue #6)', () {
    test('unreadable chapters read as missing, never throwing', () async {
      final dir = await Directory.systemTemp.createTemp('atomic_chapter');
      final lib = await Library.open(dir);
      final book = await lib.addFromChapter(_chapter());

      // Corrupt text.
      await File(p.join(
              dir.path, 'books', book.id, 'chapter_0.json'))
          .writeAsString('{oops');
      expect(await lib.loadChapter(book, 0), isNull);

      // Right JSON, wrong types.
      await File(
              p.join(dir.path, 'books', book.id, 'chapter_0.json'))
          .writeAsString('{"url": 1, "title": "x", "paragraphs": "nope"}');
      expect(await lib.loadChapter(book, 0), isNull);

      // And a clean write still round-trips afterwards.
      await lib.saveChapter(book, 0, _chapter());
      final back = await lib.loadChapter(book, 0);
      expect(back!.paragraphs, ['First line. Second line.']);

      await dir.delete(recursive: true);
    });

    test('a corrupt-typed shelf quarantines instead of crashing startup',
        () async {
      final dir = await Directory.systemTemp.createTemp('atomic_shelf');
      await File(p.join(dir.path, 'library.json')).writeAsString(
          '[{"id":"x","title":"Half","chapters":"not-a-list",'
          '"chapterIndex":0,"sentenceIndex":0}]');
      final lib = await Library.open(dir);
      expect(lib.books, isEmpty);
      expect(
          await File(p.join(dir.path, 'library.json.broken')).exists(),
          isTrue);
      await dir.delete(recursive: true);
    });
  });

  group('site recipes (issue #6)', () {
    test('corrupt text or types degrade to an empty store', () async {
      final dir = await Directory.systemTemp.createTemp('atomic_recipes');
      final file = File(p.join(dir.path, 'site_recipes.json'));

      await file.writeAsString('not json{{');
      expect((await RecipeStore.open(file)).forHost('x.test'), isNull);

      await file.writeAsString('[{"host": 1, "container": 2}]');
      expect((await RecipeStore.open(file)).forHost('x.test'), isNull);

      await dir.delete(recursive: true);
    });
  });

  group('settings (issue #6)', () {
    test('corrupt text or types fall back to defaults', () async {
      final dir = await Directory.systemTemp.createTemp('atomic_settings');
      final file = File(p.join(dir.path, 'settings.json'));

      await file.writeAsString('{oops');
      final fresh = await Settings.load(dir);
      expect(fresh.threads, greaterThan(0));
      expect(fresh.textSize, 18);

      await file.writeAsString(
          '{"threads": "lots", "textSize": "big", "customVoices": [{"nope": 1}]}');
      final typed = await Settings.load(dir);
      expect(typed.threads, greaterThan(0));
      expect(typed.textSize, 18);
      expect(typed.customVoices, isEmpty);

      await dir.delete(recursive: true);
    });

    test('thread counts are clamped into a sane range', () async {
      final dir = await Directory.systemTemp.createTemp('atomic_threads');
      final s = await Settings.load(dir);
      await s.update(threads: 99);
      expect(s.threads, 16);
      await s.update(threads: 0);
      expect(s.threads, 1);

      // The clamped value survives a reload.
      final again = await Settings.load(dir);
      expect(again.threads, 1);

      await dir.delete(recursive: true);
    });
  });
}
