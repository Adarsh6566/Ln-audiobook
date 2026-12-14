/// Every kind of book (online novel, EPUB, PDF) opens on its chapter index,
/// never starts narration by itself, and enters the reader only when a
/// chapter or Resume is chosen, still paused. The web index has loading,
/// error/retry and "no index" states and fetches no chapter text.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/books/imported_book.dart';
import 'package:audiobook/library/library.dart';
import 'package:audiobook/reader/audio_out.dart';
import 'package:audiobook/reader/chapter_source.dart';
import 'package:audiobook/reader/reader_controller.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/ui/book_index_screen.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:audiobook/web/toc_discoverer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every call so a test can prove nothing was played or started.
class _Out implements AudioOut {
  final calls = <String>[];
  bool _playing = false;

  @override
  Stream<int?> get currentIndexStream => const Stream.empty();
  @override
  Stream<void> get completedStream => const Stream.empty();
  @override
  int? get currentIndex => _playing ? 0 : null;
  @override
  bool get isCompleted => false;
  @override
  bool get playing => _playing;
  @override
  bool interrupted = false;

  @override
  Future<void> start(List<AudioItem> items, {required bool play}) async {
    calls.add('start(play: $play)');
    _playing = play;
  }

  @override
  Future<void> append(AudioItem item) async {}
  @override
  Future<void> playFrom(int index) async {
    calls.add('playFrom');
    _playing = true;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing = true;
  }

  @override
  Future<void> pause() async => _playing = false;
  @override
  Future<void> clear() async => _playing = false;
}

class _Synth implements SpeechSynth {
  @override
  int get sampleRate => 100;
  @override
  Future<SynthResult> synthesize(String text, {double speed = 1}) async =>
      SynthResult(Float32List(100), 100, Duration.zero);
}

/// Text for PDF/EPUB books is on disk already, so any text works here.
class _Source implements ChapterSource {
  @override
  Future<ExtractedChapter?> load(Book book, int index) async {
    if (index >= book.chapters.length) return null;
    return ExtractedChapter(
      url: book.chapters[index].url,
      title: book.chapters[index].title,
      paragraphs: ['A line of text. Another line of text.'],
      next: null,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: book.title,
    );
  }
}

String _list(String base, int from, int to) => [
      for (var i = from; i <= to; i++)
        '<li><a href="$base/chapter-$i">Chapter $i: Title $i</a></li>'
    ].join();

void main() {
  late Directory tmp;
  late Library library;
  late _Out out;
  late ReaderController reader;
  final fetched = <Uri>[];

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('index_first');
    library = await Library.open(tmp);
    out = _Out();
    fetched.clear();
  });

  tearDown(() async {
    reader.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // A save was still finishing; the OS cleans the temp folder.
    }
  });

  ReaderController makeReader(ChapterSource source) => reader =
      ReaderController(
        library: library,
        source: source,
        out: out,
        voice: () async => _Synth(),
        voiceId: () => 'v',
      );

  WebChapterSource webSource(
          Future<FetchedPage> Function(Uri) fetch) =>
      WebChapterSource(
        library: library,
        fetch: (u) {
          fetched.add(u);
          return fetch(u);
        },
        // Chapter text is never needed while only the index is read.
        extractor: () async => throw StateError('chapter text was fetched'),
        toc: TocDiscoverer(fetch: (u) {
          fetched.add(u);
          return fetch(u);
        }),
      );

  Future<Book> shelve(BookKind kind, {int chapters = 12}) async {
    final book = await library.addImported(
        ImportedBook('Test ${kind.name}', null, [
          for (var i = 0; i < chapters; i++)
            ImportedChapter('Part $i',
                paragraphs: const ['Some text here.'],
                page: kind == BookKind.pdf ? i * 7 + 1 : null),
        ]),
        kind);
    return book;
  }

  /// Lets real file/future work finish while the widget tree keeps pumping
  /// (callbacks started during a frame run in the test's fake zone).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<List<String>> pumpIndex(WidgetTester tester, Book book) async {
    final pushed = <String>[];
    await tester.binding.setSurfaceSize(const Size(500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: BookIndexScreen(
        book: book,
        reader: reader,
        library: library,
        playerEvents: const Stream.empty(),
        coverBuilder: (_) => const SizedBox(width: 112, height: 168),
        readerBuilder: (_) {
          pushed.add('reader');
          return const Scaffold(body: Text('READER OPEN'));
        },
      ),
    ));
    await tester.pump();
    return pushed;
  }

  for (final kind in [BookKind.epub, BookKind.pdf]) {
    group('${kind.name} book', () {
      testWidgets('opens on its index and starts nothing', (tester) async {
        late Book book;
        await tester.runAsync(() async {
          makeReader(_Source());
          book = await shelve(kind);
        });
        final pushed = await pumpIndex(tester, book);

        expect(find.text('Part 0'), findsOneWidget);
        expect(find.textContaining('Start reading'), findsOneWidget);
        expect(pushed, isEmpty);
        expect(out.calls, isEmpty);
        expect(reader.status, ReaderStatus.idle);
        expect(reader.book, isNull);
      });

      testWidgets('a chapter tap opens the reader paused', (tester) async {
        late Book book;
        await tester.runAsync(() async {
          makeReader(_Source());
          book = await shelve(kind);
        });
        final pushed = await pumpIndex(tester, book);

        await tester.runAsync(() async {
          await tester.tap(find.text('Part 3'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(pushed, ['reader']);
        expect(find.text('READER OPEN'), findsOneWidget);
        expect(book.chapterIndex, 3);
        expect(out.calls, ['start(play: false)']);
        expect(out.playing, isFalse);
      });
    });
  }

  testWidgets('Resume goes to the saved chapter and still does not play',
      (tester) async {
    late Book book;
    await tester.runAsync(() async {
      makeReader(_Source());
      book = await shelve(BookKind.epub);
      book.chapterIndex = 5;
      book.sentenceIndex = 4;
    });
    final pushed = await pumpIndex(tester, book);
    final resume = find.textContaining('Resume reading: Part 5');
    expect(resume, findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(resume);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(milliseconds: 400));

    expect(pushed, ['reader']);
    expect(book.chapterIndex, 5);
    expect(book.sentenceIndex, 4);
    expect(out.calls, ['start(play: false)']);
  });

  testWidgets('PDF rows show their start page', (tester) async {
    late Book book;
    await tester.runAsync(() async {
      makeReader(_Source());
      book = await shelve(BookKind.pdf);
    });
    await pumpIndex(tester, book);
    expect(find.text('p. 1'), findsOneWidget);
    expect(find.text('p. 8'), findsOneWidget);
  });

  test('the chapter already playing is left playing; others load paused',
      () async {
    makeReader(_Source());
    final book = await shelve(BookKind.epub);
    await reader.open(book); // explicit play
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(out.playing, isTrue);

    await reader.listenTo(book, 0, autoplay: false); // same chapter
    expect(out.playing, isTrue);
    expect(out.calls, ['start(play: true)']);

    await reader.togglePlay();
  });

  group('online novel', () {
    Future<Book> novel() => library.addWebBook(
        Uri.parse('https://novel.test/n/chapter-1'),
        title: 'Big Novel',
        indexUrl: Uri.parse('https://novel.test/n'));

    FetchedPage page(Uri u, String body) =>
        FetchedPage(u, '<html><body>$body</body></html>');

    testWidgets('reads a paginated chapter list, fetching no chapter text',
        (tester) async {
      late Book book;
      await tester.runAsync(() async {
        makeReader(webSource((u) async {
          if (u.path == '/n' && u.query == 'page=2') {
            return page(u, '<ul>${_list('/n', 11, 20)}</ul>');
          }
          if (u.path == '/n') {
            return page(
                u,
                '<ul>${_list('/n', 1, 10)}</ul>'
                '<a rel="next" href="/n?page=2">next</a>');
          }
          throw StateError('unexpected fetch $u');
        }));
        book = await novel();
      });
      await pumpIndex(tester, book);
      // First frame: the list is being read.
      expect(find.text('Finding the chapter list…'), findsOneWidget);

      await settle(tester);

      expect(find.text('Finding the chapter list…'), findsNothing);
      expect(book.chapters.length, 20);
      expect(book.tocUrl, Uri.parse('https://novel.test/n'));
      // Only index pages were downloaded, never a chapter page.
      expect(fetched.where((u) => u.path.contains('chapter-')), isEmpty);
      expect(out.calls, isEmpty);
      expect(reader.status, ReaderStatus.idle);
    });

    testWidgets('shows the error with Retry, then recovers', (tester) async {
      late Book book;
      var failing = true;
      await tester.runAsync(() async {
        makeReader(webSource((u) async {
          if (failing) throw const SocketException('offline');
          return page(u, '<ul>${_list('/n', 1, 6)}</ul>');
        }));
        book = await novel();
      });
      await pumpIndex(tester, book);
      await settle(tester);

      expect(find.textContaining('Could not read the chapter list'),
          findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The pasted chapter is still listed and nothing was played.
      expect(find.text('Big Novel'), findsWidgets);
      expect(out.calls, isEmpty);

      failing = false;
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.textContaining('Could not read the chapter list'),
          findsNothing);
      expect(book.chapters.length, 6);
    });

    testWidgets('says so when no index is found and opens the chapter directly',
        (tester) async {
      late Book book;
      await tester.runAsync(() async {
        makeReader(webSource((u) async => page(u, '<p>nothing here</p>')));
        // No known index page: discovery has to search from the chapter.
        book = await library.addWebBook(
            Uri.parse('https://novel.test/n/chapter-1'),
            title: 'Lone Chapter');
      });
      final pushed = await pumpIndex(tester, book);
      await settle(tester);

      expect(find.textContaining('No full chapter list was found'),
          findsOneWidget);
      final direct = find.text('Open the chapter directly');
      expect(direct, findsOneWidget);
      expect(book.chapters, hasLength(1));

      await tester.ensureVisible(direct);
      await tester.tap(direct);
      await settle(tester);
      expect(pushed, ['reader']);
      expect(out.calls.where((c) => c.contains('true')), isEmpty);
    });

    testWidgets('a cached index shows at once with no fetching',
        (tester) async {
      late Book book;
      await tester.runAsync(() async {
        makeReader(webSource((u) async => throw StateError('no network')));
        book = await novel();
        for (var i = 2; i <= 5; i++) {
          book.chapters.add(ChapterRef(
              Uri.parse('https://novel.test/n/chapter-$i'), 'Chapter $i'));
        }
        book.tocCheckedAt = DateTime.now();
      });
      await pumpIndex(tester, book);
      expect(find.text('Chapter 3'), findsOneWidget);
      expect(find.text('Finding the chapter list…'), findsNothing);
      expect(fetched, isEmpty);
    });
  });
}
