// Launches the real app and walks through the screens, failing on any
// exception (layout overflow, null error, bad theme). Run with:
//   flutter test integration_test/ui_smoke_test.dart -d windows
// The test book it adds is removed afterwards.
import 'package:audiobook/books/imported_book.dart';
import 'package:audiobook/library/library.dart';
import 'package:audiobook/main.dart' as app;
import 'package:audiobook/services/app_services.dart';
import 'package:audiobook/ui/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every screen draws without errors', (tester) async {
    await app.main();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final s = AppServices.instance;
    await s.player.setVolume(0);

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    // Home and the Add menu.
    expect(find.text('Audiobook'), findsWidgets);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add web link'), findsOneWidget);
    expect(find.text('Import PDF or EPUB'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10)); // dismiss the sheet
    await tester.pumpAndSettle();

    // Settings, scrolled to the bottom.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Storage and data'), findsOneWidget);
    expect(find.text('Voice Lab'), findsOneWidget);

    // Voice Lab (now reached from Settings only).
    await tester.tap(find.text('Voice Lab'));
    await tester.pumpAndSettle();
    expect(find.text('తె'), findsWidgets,
        reason: 'Telugu voices are labelled');
    await back();
    await back(); // out of Settings

    // A book with a Telugu title: continue card, tile, cover letter, index.
    final book = await s.library.addImported(
        const ImportedBook('తెలుగు కథలు', null, [
          ImportedChapter('అధ్యాయం 1', paragraphs: [
            'రాముడు అడవికి వెళ్ళాడు. అక్కడ ఒక పెద్ద చెట్టు కనిపించింది.',
            'సీత ఇంట్లో ఉంది. ఆమె రాముడి కోసం ఎదురు చూస్తోంది.',
          ]),
          ImportedChapter('అధ్యాయం 2', paragraphs: [
            'అందరూ సంతోషించారు. ఆ రోజు ఊరంతా పండుగ చేసుకుంది.',
          ]),
        ]),
        BookKind.epub);
    try {
      await tester.pumpAndSettle();
      expect(find.text('CONTINUE LISTENING'), findsOneWidget);
      expect(find.textContaining('YOUR LIBRARY'), findsOneWidget);
      expect(find.text('తెలుగు కథలు'), findsWidgets);
      expect(find.text('తె'), findsWidgets,
          reason: 'cover shows the first whole syllable, not half of it');

      await tester.tap(find.text('తెలుగు కథలు').last);
      await tester.pumpAndSettle();
      expect(find.text('అధ్యాయం 2'), findsWidgets);
      await back();

      // The reading screen, with text, at two text sizes. (Timed pumps: the
      // screen has spinners that never settle.)
      await s.reader.open(book, autoplay: false);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(MaterialApp(
          theme: Theme.of(tester.element(find.byType(Scaffold).first)),
          home: const ReaderScreen()));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.textContaining('అధ్యాయం'), findsWidgets);
      await s.settings.update(textSize: 24);
      await tester.pump(const Duration(milliseconds: 500));
      await s.settings.update(textSize: 18);
      await tester.pump(const Duration(milliseconds: 500));
    } finally {
      await s.reader.close();
      await s.library.remove(book);
    }
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
