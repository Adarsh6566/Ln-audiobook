/// The chapter index widget on a 1500-chapter web novel: lazy (only visible
/// rows are built), filter by title or number, jump to a chapter, current
/// and read markers, previous/next.
library;

import 'package:audiobook/library/library.dart';
import 'package:audiobook/ui/widgets/chapter_index_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Book _book(int n, {int current = 0}) => Book(
      id: 'b',
      title: 'Big Story',
      chapters: [
        for (var i = 1; i <= n; i++)
          ChapterRef(Uri.parse('https://x.example/c$i'), 'Chapter $i: Title $i',
              number: i),
      ],
      chapterIndex: current,
    );

Future<List<int>> _pump(WidgetTester tester, Book book,
    {GlobalKey<ChapterIndexListState>? key}) async {
  final opened = <int>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: ChapterIndexList(
        key: key,
        book: book,
        header: const SizedBox(height: 120, child: Text('HEADER')),
        markRead: true,
        statusOf: (i) => i == book.chapterIndex ? 'Bookmarked · 40% heard' : null,
        isPlaying: (_) => false,
        onOpen: opened.add,
      ),
    ),
  ));
  return opened;
}

void main() {
  testWidgets('is lazy: a 1500-chapter list builds only visible rows',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _book(1500));
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    expect(find.text('Chapter 1: Title 1'), findsOneWidget);
    expect(find.text('Chapter 900: Title 900'), findsNothing);
  });

  for (final width in [320.0, 360.0, 411.0, 1000.0]) {
    testWidgets('Go to… and Current share one row at width $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pump(tester, _book(30));
      final goTo = tester.getRect(find.widgetWithText(OutlinedButton, 'Go to…'));
      final cur = tester.getRect(find.widgetWithText(OutlinedButton, 'Current'));
      expect(goTo.top, cur.top, reason: 'same row');
      expect(goTo.height, cur.height);
      expect(goTo.width, closeTo(cur.width, 0.5));
      expect(cur.left - goTo.right, closeTo(8, 0.5), reason: 'even gap');
      expect(tester.takeException(), isNull, reason: 'no overflow');
    });
  }

  testWidgets('filters by title and by chapter number', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _book(1500));
    await tester.enterText(find.byType(TextField), 'title 1234');
    await tester.pump();
    expect(find.text('Chapter 1234: Title 1234'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
    await tester.enterText(find.byType(TextField), '77');
    await tester.pump();
    expect(find.text('Chapter 77: Title 77'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    expect(find.text('No chapters match your search.'), findsOneWidget);
  });

  testWidgets('Go to… scrolls to a chapter far down the list', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _book(1500));
    await tester.tap(find.text('Go to…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '1200');
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1200: Title 1200'), findsOneWidget);
    expect(find.text('Chapter 1: Title 1'), findsNothing);
  });

  testWidgets('a number the site skipped falls back to list position',
      (tester) async {
    final book = _book(30);
    // Site numbers jump 1..10 then 21..40.
    for (var i = 10; i < 30; i++) {
      book.chapters[i].number = i + 11;
    }
    final key = GlobalKey<ChapterIndexListState>();
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, book, key: key);
    expect(key.currentState!.chapterForNumber(25), 14);
    expect(key.currentState!.chapterForNumber(15), 14, reason: 'position 15');
    expect(key.currentState!.chapterForNumber(500), isNull);
  });

  testWidgets('shows current and read markers, and previous/next open '
      'the neighbours', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final book = _book(40, current: 3);
    final opened = await _pump(tester, book);
    expect(find.text('Bookmarked · 40% heard'), findsOneWidget);
    expect(find.text('Read'), findsNWidgets(3));
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(3));
    await tester.tap(find.byTooltip('Next chapter'));
    await tester.tap(find.byTooltip('Previous chapter'));
    expect(opened, [4, 2]);
  });

  testWidgets('Current button scrolls back to the chapter being heard',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _book(1500, current: 800));
    expect(find.text('Chapter 801: Title 801'), findsNothing);
    await tester.tap(find.text('Current'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 801: Title 801'), findsOneWidget);
  });
}
