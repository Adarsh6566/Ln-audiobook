import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/books/imported_book.dart';
import 'package:audiobook/library/library.dart';
import 'package:audiobook/reader/audio_out.dart';
import 'package:audiobook/reader/chapter_source.dart';
import 'package:audiobook/reader/reader_controller.dart';
import 'package:audiobook/services/listening_stats.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// A playlist that only moves when the test says so.
class FakeOut implements AudioOut {
  final items = <AudioItem>[];
  final _index = StreamController<int?>.broadcast();
  final _completed = StreamController<void>.broadcast();
  int? _current;
  bool _playing = false;
  bool _done = false;
  final calls = <String>[];

  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  int? get currentIndex => _current;
  @override
  bool get isCompleted => _done;
  @override
  bool get playing => _playing;
  @override
  bool interrupted = false;

  void _moveTo(int i) {
    _current = i;
    _done = false;
    _index.add(i);
  }

  @override
  Future<void> start(List<AudioItem> list, {required bool play}) async {
    calls.add('start(play: $play)');
    items
      ..clear()
      ..addAll(list);
    _playing = play;
    _moveTo(0);
  }

  @override
  Future<void> append(AudioItem item) async => items.add(item);

  @override
  Future<void> playFrom(int index) async {
    calls.add('playFrom($index)');
    _playing = true;
    _moveTo(index);
  }

  @override
  Future<void> play() async => _playing = true;
  @override
  Future<void> pause() async => _playing = false;

  @override
  Future<void> clear() async {
    items.clear();
    _current = null;
    _playing = false;
    _done = false;
  }

  /// The current sentence finished playing.
  Future<void> finishCurrent() async {
    final next = (_current ?? -1) + 1;
    if (next < items.length) {
      _moveTo(next);
    } else {
      _done = true;
      _completed.add(null);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Each sentence becomes 1 s of audio (at 100 Hz, to keep files tiny).
class FakeSynth implements SpeechSynth {
  final spoken = <String>[];

  /// After this many sentences, synthesis waits for [release] (a phone
  /// that generates speech slower than it is played).
  int? blockAfter;
  Completer<void> _gate = Completer<void>();

  void release() {
    blockAfter = null;
    _gate.complete();
    _gate = Completer<void>();
  }

  @override
  int get sampleRate => 100;

  /// Sentences that make the voice throw.
  Set<String> failOn = {};

  @override
  Future<SynthResult> synthesize(String text, {double speed = 1}) async {
    if (failOn.contains(text)) throw StateError('cannot say "$text"');
    if (blockAfter != null && spoken.length >= blockAfter!) await _gate.future;
    spoken.add(text);
    return SynthResult(Float32List(100), 100, Duration.zero);
  }
}

ExtractedChapter _chapter(int n, {Uri? next}) => ExtractedChapter(
      url: Uri.parse('https://novel.test/ch$n'),
      title: 'Chapter $n',
      paragraphs: ['Chapter $n', 'The first line. The second line.', 'The third line.'],
      next: next,
      previous: null,
      method: ExtractMethod.heuristic,
      tabTitle: 'Chapter $n - Test Novel | Site',
    );

class FakeSource implements ChapterSource {
  final int chapters;

  FakeSource(this.chapters);

  @override
  Future<ExtractedChapter?> load(Book book, int index) async =>
      index < chapters ? _chapter(index) : null;
}

Future<void> until(bool Function() condition, [String? what]) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 5)) {
      throw TimeoutException('Timed out waiting for ${what ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Waits until [value] stops changing (the producer has gone quiet).
Future<void> settled(Object? Function() value) async {
  var last = value();
  var quietFor = 0;
  while (quietFor < 15) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final now = value();
    quietFor = now == last ? quietFor + 1 : 0;
    last = now;
  }
}

void main() {
  late Directory tmp;
  late Library library;
  late Book book;
  late FakeOut out;
  late FakeSynth synth;
  final readers = <ReaderController>[];

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('reader_test');
    library = await Library.open(tmp);
    book = await library.addFromChapter(_chapter(0));
    out = FakeOut();
    synth = FakeSynth();
  });
  tearDown(() async {
    for (final r in readers) {
      r.dispose();
    }
    readers.clear();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tmp.delete(recursive: true);
  });

  final events = <String>[];
  ReaderController reader(ChapterSource source,
      {int lookaheadSeconds = 600,
      Library? lib,
      AudioOut? audio,
      String voiceId = 'test-voice',
      ListeningStats? stats,
      Duration idleRelease = const Duration(minutes: 20),
      List<Duration> retryWaits = const [Duration(milliseconds: 20)]}) {
    events.clear();
    final r = ReaderController(
      library: lib ?? library,
      source: source,
      out: audio ?? out,
      voice: () async => synth,
      voiceId: () => voiceId,
      lookahead: Duration(seconds: lookaheadSeconds),
      idleRelease: idleRelease,
      idleCheck: const Duration(milliseconds: 20),
      statsTick: const Duration(milliseconds: 20),
      stats: stats,
      log: events.add,
      retryWaits: retryWaits,
    );
    readers.add(r);
    return r;
  }

  test('reads chapters in order, carrying on until caught up', () async {
    final r = reader(FakeSource(2));
    await r.open(book);
    await until(() => r.message?.contains('caught up') ?? false, 'caught up');

    // "Chapter n" opens each chapter's text, so no extra title is spoken.
    expect(synth.spoken, [
      'Chapter zero', 'The first line.', 'The second line.', 'The third line.',
      'Chapter one', 'The first line.', 'The second line.', 'The third line.',
    ]);
    expect(out.calls.first, 'start(play: true)');
    expect(r.queued.last, (1, 3));

    for (var i = 0; i < 8; i++) {
      await out.finishCurrent();
    }
    expect(r.status, ReaderStatus.finished);
  });

  test('saves the listening position and resumes from it', () async {
    final r = reader(FakeSource(2));
    await r.open(book);
    await until(() => r.queued.length == 8, 'all 8 sentences');
    for (var i = 0; i < 5; i++) {
      await out.finishCurrent(); // → chapter 1, sentence 1
    }
    expect((book.chapterIndex, book.sentenceIndex), (1, 1));
    expect(r.chapter!.title, 'Chapter 1');
    await r.togglePlay(); // pausing saves

    final reopened = await Library.open(tmp);
    final again = reopened.byId(book.id)!;
    expect((again.chapterIndex, again.sentenceIndex), (1, 1));

    // Resuming reuses the audio already on disk: nothing is re-spoken.
    synth.spoken.clear();
    final out2 = FakeOut();
    final r2 = reader(FakeSource(2), lib: reopened, audio: out2);
    await r2.open(again);
    await until(() => r2.queued.length == 3, 'rest of chapter 1');
    expect(synth.spoken, isEmpty);
    expect(r2.queued.first, (1, 1));
  });

  test('stops at the chapter end when continuous reading is off', () async {
    book.continuous = false;
    final r = reader(FakeSource(3));
    await r.open(book);
    await settled(() => r.queued.length);
    expect(r.queued, [(0, 0), (0, 1), (0, 2), (0, 3)]);
  });

  test('buffers only the lookahead, refilling as you listen', () async {
    // Items are 1 s of speech + pause; allow about 3 s ahead.
    final r = reader(FakeSource(5), lookaheadSeconds: 3);
    await r.open(book);
    await settled(() => r.queued.length);
    final before = r.queued.length;
    expect(before, inInclusiveRange(3, 5));

    await out.finishCurrent();
    await out.finishCurrent();
    await settled(() => r.queued.length);
    expect(r.queued.length, greaterThan(before));
  });

  test('reading on in a PDF/EPUB skips front and back matter', () async {
    final imported = ImportedBook('A Book', null, [
      ImportedChapter('Cover', paragraphs: const ['A Book.'], skippable: true),
      ImportedChapter('Chapter 1', paragraphs: const ['Chapter 1', 'One.']),
      ImportedChapter('Copyright', paragraphs: const ['Rights.'], skippable: true),
      ImportedChapter('Chapter 2', paragraphs: const ['Chapter 2', 'Two.']),
    ]);
    final local = await library.addImported(imported, BookKind.epub);
    expect(local.chapterIndex, 1, reason: 'starts at the first real chapter');
    final r = reader(WebChapterSource(
        library: library,
        fetch: (_) => throw StateError('no network for local books'),
        extractor: () => throw StateError('unused')));
    await r.open(local);
    await until(() => r.message?.contains('caught up') ?? false, 'end of book');
    expect(synth.spoken, ['Chapter one', 'One.', 'Chapter two', 'Two.']);
  });

  test('jumping to audio that is ready just seeks', () async {
    final r = reader(FakeSource(1));
    await r.open(book);
    await settled(() => r.queued.length);
    out.calls.clear();
    await r.jumpTo(0, 3);
    expect(out.calls, ['playFrom(3)']);
    expect(r.queued.length, 4, reason: 'nothing regenerated');
  });

  group('going back to a chapter', () {
    test('the chapter playing carries on instead of starting over', () async {
      final r = reader(FakeSource(2));
      await r.open(book);
      await settled(() => r.queued.length);
      await out.finishCurrent();
      await out.finishCurrent(); // chapter 0, sentence 2
      expect(r.isRunning, isTrue);
      expect(r.isCurrent(book, 0), isTrue);

      out.calls.clear();
      await r.listenTo(book, 0); // tapped while playing: nothing changes
      expect(out.calls, isEmpty);
      expect(out.currentIndex, 2);

      await r.togglePlay(); // paused
      expect(r.isRunning, isFalse);
      await r.listenTo(book, 0); // tapped while paused: resumes in place
      expect(out.calls, isEmpty, reason: 'no restart, no seek');
      expect(out.playing, isTrue);
      expect((book.chapterIndex, book.sentenceIndex), (0, 2));
    });

    test('each chapter keeps its own bookmark', () async {
      final r = reader(FakeSource(3));
      await r.open(book);
      await until(() => r.queued.length == 12, 'all 12 sentences');
      await out.finishCurrent();
      await out.finishCurrent(); // chapter 0, sentence 2 of 4
      expect(book.marks[0], (sentence: 2, total: 4));

      await r.listenTo(book, 2); // chapter 2 has no bookmark: its start
      expect(out.calls.last, 'playFrom(8)');
      await out.finishCurrent(); // chapter 2, sentence 1

      await r.listenTo(book, 0); // back to where chapter 0 was left
      expect(out.calls.last, 'playFrom(2)');
      expect((book.chapterIndex, book.sentenceIndex), (0, 2));
      expect(book.resumeAt(2), 1);

      await r.togglePlay(); // pausing saves, bookmarks included
      final again = (await Library.open(tmp)).byId(book.id)!;
      expect(again.marks, {0: (sentence: 2, total: 4), 2: (sentence: 1, total: 4)});
      expect(again.resumeAt(2), 1);
    });

    test('a chapter heard to the end starts over next time', () async {
      final r = reader(FakeSource(2));
      await r.open(book);
      await settled(() => r.queued.length);
      for (var i = 0; i < 5; i++) {
        await out.finishCurrent(); // through chapter 0 into chapter 1
      }
      expect((book.chapterIndex, book.sentenceIndex), (1, 1));
      expect(book.marks.containsKey(0), isFalse);
      expect(book.resumeAt(0), 0);
    });

    test('a different book opens at its own place', () async {
      final other = await library.addFromChapter(ExtractedChapter(
        url: Uri.parse('https://other.test/ch0'),
        title: 'Chapter 0',
        paragraphs: const ['Chapter 0', 'The first line. The second line.', 'The third line.'],
        next: null,
        previous: null,
        method: ExtractMethod.heuristic,
        tabTitle: '',
      ));
      other.sentenceIndex = 2;
      final r = reader(FakeSource(1));
      await r.open(book);
      await settled(() => r.queued.length);
      expect(r.isCurrent(other, 0), isFalse);
      await r.listenTo(other, 0);
      await until(() => r.book == other && r.queued.isNotEmpty, 'other book');
      expect(r.queued.first, (0, 2));
    });
  });

  test('audio made before sentences were grouped differently is cleared once',
      () async {
    // As left by version 0.3.3: audio, but no format marker.
    File(p.join(tmp.path, 'audio', 'format')).deleteSync();
    final old = File(p.join(tmp.path, 'audio', 'abc', 'ch_0', 's_00001.wav'))
      ..createSync(recursive: true);
    await Library.open(tmp);
    expect(old.existsSync(), isFalse);
    final fresh = File(p.join(tmp.path, 'audio', 'abc', 'ch_0', 's_00001.wav'))
      ..createSync(recursive: true);
    await Library.open(tmp);
    expect(fresh.existsSync(), isTrue, reason: 'only once');
  });

  test('books saved before bookmarks keep their place when you switch', () {
    final old = Book.fromJson({
      'id': 'x',
      'title': 'Old',
      'chapters': [
        for (var i = 0; i < 3; i++) {'url': 'book://x/$i', 'title': 'C$i'},
      ],
      'chapterIndex': 1,
      'sentenceIndex': 7,
    });
    expect(old.marks, isEmpty);
    old.moveTo(2);
    expect((old.chapterIndex, old.sentenceIndex), (2, 0));
    old.moveTo(1);
    expect((old.chapterIndex, old.sentenceIndex), (1, 7));
  });

  test('interjections are spoken with the sentence next to them', () async {
    final r = reader(_TextSource(['Chapter 1', 'Boom! The door gave way.',
        '"Ahh!" he screamed. Then silence fell over the hall.', 'Pa!',
        'The whip cracked again.']));
    await r.open(book);
    await settled(() => r.queued.length);
    expect(synth.spoken, [
      'Chapter one',
      'Boom, The door gave way.',
      '"Ahh," he screamed.',
      'Then silence fell over the hall.',
      'Pa, The whip cracked again.',
    ]);
    // On screen nothing changes; both sentences light up together.
    final ch = r.chapter!;
    expect(ch.paragraphs[1].sentences, ['Boom!', 'The door gave way.']);
    expect([ch.utteranceAt(1, 0), ch.utteranceAt(1, 1)], [1, 1]);
    expect([ch.utteranceAt(3, 0), ch.utteranceAt(4, 0)], [4, 4]);
    expect(ch.paragraphStarts, [0, 1, 2, 4, 4]);
  });

  group('a long pause', () {
    test('closes the player, and play carries on from the same sentence',
        () async {
      final r = reader(FakeSource(1), idleRelease: const Duration(milliseconds: 150));
      await r.open(book);
      await settled(() => r.queued.length);
      await out.finishCurrent();
      await out.finishCurrent(); // sentence 2
      await r.togglePlay(); // pause
      await until(() => r.queued.isEmpty, 'player closed');
      expect(out.items, isEmpty);
      expect(events.last, contains('closed the player'));

      await r.togglePlay();
      await until(() => r.queued.isNotEmpty, 'reopened');
      expect(r.queued.first, (0, 2));
      expect(out.playing, isTrue);
    });

    test('is not counted while a call has paused reading', () async {
      final r = reader(FakeSource(1), idleRelease: const Duration(milliseconds: 150));
      await r.open(book);
      await settled(() => r.queued.length);
      out.interrupted = true;
      await out.pause();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(r.queued, isNotEmpty);
      out.interrupted = false; // the call ended but nobody pressed play
      await until(() => r.queued.isEmpty, 'closed after the call');
    });
  });

  group('reading survives', () {
    test('a chapter download that fails a few times', () async {
      final source = _FlakySource(failures: 3);
      final r = reader(source,
          retryWaits: const [Duration(milliseconds: 20), Duration(milliseconds: 20),
              Duration(milliseconds: 20), Duration(milliseconds: 20)]);
      await r.open(book);
      await until(() => r.queued.length == 8, 'both chapters despite failures');
      // The early fetch takes the first failure; the producer retries the rest.
      expect(source.failures, 0);
      expect(events.where((e) => e.contains('Trying again')), isNotEmpty);
      expect(r.status, ReaderStatus.reading);
    });

    test('but gives up when it keeps failing', () async {
      final r = reader(_FlakySource(failures: 99));
      await r.open(book);
      await until(() => r.queued.length == 4, 'chapter 0');
      for (var i = 0; i < 4; i++) {
        await out.finishCurrent();
      }
      await until(() => r.status == ReaderStatus.error, 'error once audio runs out');
      expect(r.message, contains('offline'));
    });

    test('a dropped connection is retried, not fatal', () async {
      final source = _FlakySource(
          failures: 1,
          failWith: () => http.ClientException('Connection closed'));
      final r = reader(source,
          retryWaits: const [Duration(milliseconds: 20)]);
      await r.open(book);
      await until(() => r.queued.length == 8, 'both chapters despite the drop');
      expect(source.failures, 0);
      expect(r.status, ReaderStatus.reading);
    });

    test('a stale player index falls back to regenerating', () async {
      final throwing = _ThrowingOut();
      final r = reader(FakeSource(1), audio: throwing);
      await r.open(book);
      await settled(() => r.queued.length);
      expect(r.queued, hasLength(4));
      // The sentence is queued but the player rejects the seek: instead
      // of throwing, the chapter is regenerated from the cache.
      throwing.calls.clear();
      await r.jumpTo(0, 1);
      await settled(() => r.queued.length);
      expect(r.queued, [(0, 1), (0, 2), (0, 3)]);
      expect(throwing.calls, contains('start(play: true)'));
      expect(r.status, ReaderStatus.reading);
    });

    test('a sentence the voice cannot say (it is skipped)', () async {
      synth.failOn = {'The second line.'};
      final r = reader(FakeSource(1));
      await r.open(book);
      await settled(() => r.queued.length);
      expect(r.queued, [(0, 0), (0, 1), (0, 2), (0, 3)]);
      expect(events.where((e) => e.contains('skipped')), hasLength(1));
    });

    test('but not a voice that fails every time', () async {
      synth.failOn = {'Chapter zero', 'The first line.', 'The second line.', 'The third line.'};
      final r = reader(FakeSource(1));
      await r.open(book);
      await until(() => r.message != null, 'gave up');
      expect(r.queued, hasLength(2), reason: 'two skipped, the third failure stops');
      await out.finishCurrent();
      await out.finishCurrent();
      await until(() => r.status == ReaderStatus.error, 'error');
    });
  });

  test('the next web chapter is fetched as soon as a chapter starts', () async {
    final source = _FlakySource(failures: 0);
    // Room for only a couple of sentences: the producer is still in
    // chapter 0 when the test looks.
    final r = reader(source, lookaheadSeconds: 1);
    await r.open(book);
    await until(() => source.loads.contains(1), 'chapter 1 fetched early');
    expect(r.queued.every((q) => q.$1 == 0), isTrue);
  });

  test('the log says when the voice falls behind and catches up', () async {
    synth.blockAfter = 2;
    final r = reader(FakeSource(1));
    await r.open(book);
    await until(() => r.queued.length == 2, 'two sentences');
    await out.finishCurrent();
    await out.finishCurrent(); // ran out
    synth.release();
    await until(() => r.status == ReaderStatus.reading && r.queued.length > 2, 'resumed');
    expect(events.where((e) => e.contains('waiting for the voice')), hasLength(1));
    expect(events.where((e) => e.contains('caught up after')), hasLength(1));
  });

  test('a slow voice makes playback wait, then resume by itself', () async {
    synth.blockAfter = 2;
    final r = reader(FakeSource(1));
    await r.open(book);
    await until(() => r.queued.length == 2, 'two sentences');

    await out.finishCurrent(); // sentence 1 playing
    await out.finishCurrent(); // ran out of audio
    expect(r.status, ReaderStatus.waiting);

    synth.release();
    await until(() => out.calls.contains('playFrom(2)'), 'auto-resume');
    expect(r.status, ReaderStatus.reading);
    expect(out.currentIndex, 2);
  });

  test('a failed fetch after queued audio surfaces once audio runs out',
      () async {
    final r = reader(_FailingSource());
    await r.open(book);
    await until(() => r.message != null && r.queued.length == 4, 'failure');
    expect(r.status, ReaderStatus.reading); // still playing chapter 0
    for (var i = 0; i < 4; i++) {
      await out.finishCurrent();
    }
    expect(r.status, ReaderStatus.error);
    expect(r.message, contains('offline'));
  });

  group('WebChapterSource', () {
    String page(int n, {bool withNext = true}) => '''
<html><head><title>Chapter $n - Test Novel | Site</title></head><body>
<div id="content">${[for (var i = 0; i < 6; i++) '<p>Line $i of chapter $n, long enough to count as real story text for the heuristic.</p>'].join()}</div>
${withNext ? '<a href="/ch${n + 1}">Next Chapter</a>' : ''}
</body></html>''';

    test('follows next links and re-checks the last chapter for new ones',
        () async {
      final recipes = await RecipeStore.open(File(p.join(tmp.path, 'r.json')));
      var ch0HasNext = false;
      final fetched = <String>[];
      final source = WebChapterSource(
        library: library,
        extractor: () async => ChapterExtractor(recipes, null),
        fetch: (url) async {
          fetched.add(url.path);
          final n = int.parse(url.path.replaceFirst('/ch', ''));
          return FetchedPage(url, page(n, withNext: n > 0 || ch0HasNext));
        },
      );

      // Chapter 0 was cached when the book was added, with no next link.
      expect(await source.load(book, 1), isNull);
      expect(fetched, ['/ch0']); // re-checked chapter 0 for a new chapter

      ch0HasNext = true; // the author published chapter 1
      fetched.clear();
      final ch1 = await source.load(book, 1);
      expect(fetched, ['/ch0', '/ch1']);
      expect(ch1!.title, 'Chapter 1');
      expect(book.chapters.map((c) => c.url.path), ['/ch0', '/ch1']);

      fetched.clear();
      await source.load(book, 1);
      expect(fetched, isEmpty, reason: 'served from the cache');
    });

    test('blocked sites go through the browser fetcher', () async {
      final recipes = await RecipeStore.open(File(p.join(tmp.path, 'r.json')));
      var browserUsed = false;
      final b = await library.addFromChapter(ExtractedChapter(
        url: Uri.parse('https://blocked.test/ch5'),
        title: 'Chapter 5',
        paragraphs: const ['x'],
        next: Uri.parse('https://blocked.test/ch6'),
        previous: null,
        method: ExtractMethod.heuristic,
        tabTitle: '',
      ));
      final source = WebChapterSource(
        library: library,
        extractor: () async => ChapterExtractor(recipes, null),
        fetch: (url) async => throw SiteBlockedError(url, 403),
        browserFetch: (url) async {
          browserUsed = true;
          return FetchedPage(url, page(6));
        },
      );
      final ch = await source.load(b, 1);
      expect(browserUsed, isTrue);
      expect(ch!.paragraphs.first, startsWith('Line 0 of chapter 6'));
    });
  });

  group('empty content (issue #4)', () {
    test('a web book with no chapters finishes instead of throwing',
        () async {
      final empty = Book(
          id: 'empty', kind: BookKind.web, title: 'Empty', chapters: []);
      expect(empty.host, isEmpty);
      expect(empty.origin, isEmpty);
      final r = reader(WebChapterSource(
          library: library,
          fetch: (_) => throw StateError('must not fetch'),
          extractor: () => throw StateError('unused')));
      await r.open(empty);
      await until(() => r.status == ReaderStatus.finished, 'finished');
      expect(r.message, contains('caught up'));
    });

    test('an untitled chapter with no text is skipped, not an error',
        () async {
      final r = reader(_EmptySource());
      await r.open(book);
      await until(() => r.status == ReaderStatus.finished, 'finished');
      expect(r.status, isNot(ReaderStatus.error));
      expect(synth.spoken, isEmpty);
    });
  });

  group('voice-keyed audio (issue #3)', () {
    Future<void> restart(Book b) async {
      b.chapterIndex = 0;
      b.sentenceIndex = 0;
    }

    test('a new voice regenerates instead of replaying the old one',
        () async {
      await restart(book);
      final r1 = reader(FakeSource(1), voiceId: 'alan', audio: FakeOut());
      await r1.open(book);
      await settled(() => r1.queued.length);
      final firstCount = synth.spoken.length;
      expect(firstCount, greaterThan(0));

      // Same voice, new session: cache hit, nothing is re-spoken.
      await restart(book);
      synth.spoken.clear();
      final r2 = reader(FakeSource(1), voiceId: 'alan', audio: FakeOut());
      await r2.open(book);
      await settled(() => r2.queued.length);
      expect(synth.spoken, isEmpty);

      // New voice: the chapter cache is wiped for its key and every
      // sentence is spoken again in the new voice.
      await restart(book);
      synth.spoken.clear();
      final r3 = reader(FakeSource(1), voiceId: 'michael', audio: FakeOut());
      await r3.open(book);
      await settled(() => r3.queued.length);
      expect(synth.spoken.length, firstCount);

      // The marker records whose audio is on disk now.
      final marker = File(p.join(
          library.audioDir(book, 0).path, 'voice'));
      expect(await marker.exists(), isTrue);
      expect(await marker.readAsString(), 'michael:100');
    });
  });

  test('book titles come from the tab title or the URL', () {
    ExtractedChapter ch(String url, String title, String tab) =>
        ExtractedChapter(
            url: Uri.parse(url),
            title: title,
            paragraphs: const [],
            next: null,
            previous: null,
            method: ExtractMethod.ai,
            tabTitle: tab);
    expect(
        guessBookTitle(ch(
            'https://www.royalroad.com/fiction/21220/mother-of-learning/chapter/301778/1-good-morning-brother',
            '1. Good Morning Brother',
            '1. Good Morning Brother - Mother of Learning | Royal Road')),
        'Mother of Learning');
    expect(
        guessBookTitle(ch(
            'https://www.wuxiaworld.com/novel/martial-world/mw-chapter-1',
            'Chapter 1 - Lin Ming',
            '')),
        'Martial World');
  });

  group('background playback off', () {
    test('pauses and keeps the position when the app leaves the screen',
        () async {
      final r = reader(FakeSource(2));
      await r.open(book);
      await until(() => r.queued.length == 8, 'all sentences');
      expect(out.playing, isTrue);
      await r.pauseForBackground();
      expect(out.playing, isFalse);
      expect(events.any((e) => e.contains('background playback is off')), isTrue);
      // Already paused: a second call is a no-op, not a second log line.
      final before = events.length;
      await r.pauseForBackground();
      expect(events.length, before);
    });
  });

  group('sleep timer', () {
    test('a timer pauses playback and clears itself', () async {
      final r = reader(FakeSource(2));
      await r.open(book);
      await until(() => r.queued.length == 8, 'all sentences');
      r.setSleepTimer(const Duration(milliseconds: 80));
      expect(r.sleepActive, isTrue);
      expect(r.sleepRemaining, isNotNull);
      await until(() => !out.playing, 'paused by the timer');
      expect(r.sleepActive, isFalse);
      expect(r.sleepRemaining, isNull);
    });

    test('stop after this chapter pauses when the next chapter starts',
        () async {
      final r = reader(FakeSource(2));
      await r.open(book);
      await until(() => r.queued.length == 8, 'all sentences');
      r.sleepAfterChapter();
      expect(r.sleepAtChapterEnd, isTrue);
      await out.finishCurrent();
      await out.finishCurrent();
      await out.finishCurrent();
      expect(out.playing, isTrue, reason: 'still inside chapter 0');
      await out.finishCurrent(); // into chapter 1
      await until(() => !out.playing, 'paused at the chapter end');
      expect(r.sleepActive, isFalse);
      expect(book.chapterIndex, 1);
    });

    test('cancelling leaves playback alone', () async {
      final r = reader(FakeSource(1));
      await r.open(book);
      await until(() => r.queued.length == 4, 'sentences');
      r.setSleepTimer(const Duration(milliseconds: 40));
      r.cancelSleep();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(out.playing, isTrue);
    });
  });

  group('listening statistics', () {
    test('a finished chapter and book are counted once', () async {
      final stats = ListeningStats.empty();
      final r = reader(FakeSource(2), stats: stats);
      await r.open(book);
      await until(() => r.queued.length == 8, 'all sentences');
      for (var i = 0; i < 8; i++) {
        await out.finishCurrent();
      }
      expect(stats.chaptersCompleted, 2);
      expect(stats.booksCompleted, 1);
    });

    test('only time spent playing is counted', () async {
      final stats = ListeningStats.empty();
      final r = reader(FakeSource(1), stats: stats);
      await r.open(book);
      await until(() => r.queued.length == 4, 'sentences');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final playing = stats.totalSeconds;
      expect(playing, greaterThan(0));
      await r.togglePlay(); // pause
      final atPause = stats.totalSeconds;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(stats.totalSeconds, closeTo(atPause, 0.06));
    });
  });

  test('onOpen runs before audio is made, so book prefs can apply', () async {
    final seen = <String>[];
    final r = ReaderController(
      library: library,
      source: FakeSource(1),
      out: out,
      voice: () async => synth,
      voiceId: () => 'v',
      onOpen: (b) => seen.add('open ${b.id} spoken=${synth.spoken.length}'),
    );
    readers.add(r);
    await r.open(book);
    expect(seen, ['open ${book.id} spoken=0']);
  });
}

/// Two chapters; chapter 1's download fails the first [failures] times.
class _FlakySource implements ChapterSource {
  int failures;
  final loads = <int>[];
  final Object Function()? failWith;

  _FlakySource({required this.failures, this.failWith});

  @override
  Future<ExtractedChapter?> load(Book book, int index) async {
    loads.add(index);
    if (index > 1) return null;
    if (index == 1 && failures > 0) {
      failures--;
      throw failWith?.call() ?? const FetchError('You appear to be offline.');
    }
    return _chapter(index);
  }
}

/// playFrom always throws: the player playlist was rebuilt under us.
class _ThrowingOut extends FakeOut {
  @override
  Future<void> playFrom(int index) async => throw StateError('stale index');
}

/// One chapter with the given paragraphs.
class _TextSource implements ChapterSource {
  final List<String> paragraphs;

  _TextSource(this.paragraphs);

  @override
  Future<ExtractedChapter?> load(Book book, int index) async => index > 0
      ? null
      : ExtractedChapter(
          url: Uri.parse('https://novel.test/ch0'),
          title: 'Chapter 1',
          paragraphs: paragraphs,
          next: null,
          previous: null,
          method: ExtractMethod.heuristic,
          tabTitle: '',
        );
}

/// A chapter with no title and no text (issue #4).
class _EmptySource implements ChapterSource {
  @override
  Future<ExtractedChapter?> load(Book book, int index) async => index > 0
      ? null
      : ExtractedChapter(
          url: Uri.parse('https://novel.test/ch0'),
          title: '',
          paragraphs: const [],
          next: null,
          previous: null,
          method: ExtractMethod.heuristic,
          tabTitle: '',
        );
}

class _FailingSource implements ChapterSource {
  @override
  Future<ExtractedChapter?> load(Book book, int index) async {
    if (index == 0) return _chapter(0);
    throw const FetchError('You appear to be offline.');
  }
}
