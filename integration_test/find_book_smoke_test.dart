// Drives the new "Find a book" and "Photos of pages" screens in the real app,
// with the real network. Run with:
//   flutter test integration_test/find_book_smoke_test.dart -d windows
// Playback is muted; every book it adds is removed afterwards.
import 'package:audiobook/library/library.dart';
import 'package:audiobook/main.dart' as app;
import 'package:audiobook/reader/reader_controller.dart';
import 'package:audiobook/services/app_services.dart';
import 'package:audiobook/ui/book_index_screen.dart';
import 'package:audiobook/ui/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> pumpUntil(WidgetTester tester, Finder what, String why,
    {Duration limit = const Duration(minutes: 3)}) async {
  final watch = Stopwatch()..start();
  while (what.evaluate().isEmpty) {
    if (watch.elapsed > limit) fail('Timed out waiting for $why');
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Find a book and Photos of pages work in the real app',
      (tester) async {
    await app.main();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final s = AppServices.instance;
    await s.player.setVolume(0);
    final before = s.library.books.map((b) => b.id).toSet();

    Future<void> openFind() async {
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find a book'));
      await tester.pumpAndSettle();
      expect(find.text('Find a book'), findsWidgets);
    }

    Future<void> search(String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
    }

    try {
      // 1. A web novel that is on lightnovel.to: tap it, the audiobook starts.
      await openFind();
      await search('mother of learning');
      await pumpUntil(tester, find.text('Mother Of Learning'), 'the result');
      expect(find.textContaining('lightnovel.to'), findsWidgets);
      expect(find.text('FREE DOWNLOADS'), findsNothing);
      await tester.tap(find.text('Mother Of Learning'));
      await pumpUntil(tester, find.byType(ReaderScreen), 'the reader to open');
      await tester.pump(const Duration(seconds: 1));
      final novel = s.library.books.firstWhere((b) => !before.contains(b.id));
      expect(novel.kind, BookKind.web);
      expect(novel.title, 'Mother Of Learning');
      expect((await s.library.loadChapter(novel, 0))!.paragraphs, isNotEmpty);
      expect(s.reader.book?.id, novel.id);
      // ignore: avoid_print
      print('[smoke] web novel "${novel.title}" opened, status ${s.reader.status.name}');
      await s.reader.close();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 2. A book that is not a web novel: rerouted to a free download.
      await openFind();
      await search('pride and prejudice');
      await pumpUntil(tester, find.text('FREE DOWNLOADS'), 'the download list');
      expect(find.textContaining("isn't on lightnovel.to"), findsOneWidget);
      await tester.tap(find.text('Pride and Prejudice').first);
      await pumpUntil(tester, find.byType(BookIndexScreen), 'the imported book');
      final epub = s.library.books
          .firstWhere((b) => !before.contains(b.id) && b.kind == BookKind.epub);
      expect(epub.chapters.length, greaterThan(10));
      // ignore: avoid_print
      print('[smoke] downloaded "${epub.title}" with ${epub.chapters.length} chapters');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 3. The photos screen draws.
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Photos of pages'));
      await tester.pumpAndSettle();
      expect(find.text('Photos to audio'), findsOneWidget);
      expect(find.text('Choose photos'), findsOneWidget);
      expect(find.textContaining('Read text'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
    } finally {
      if (s.reader.status != ReaderStatus.idle) await s.reader.close();
      for (final b in [...s.library.books]) {
        if (!before.contains(b.id)) await s.library.remove(b);
      }
      await s.playbackLog.clear();
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
