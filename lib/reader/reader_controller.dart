/// Reads a book aloud. A producer turns sentences into audio files a few
/// minutes ahead of the listener and appends them to the player's playlist;
/// the player's position flows back into the book's saved place. If the
/// phone generates speech slower than real time, playback waits for the
/// producer and then carries on by itself.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../audio/loudness.dart';
import '../audio/wav.dart';
import '../library/library.dart';
import '../tts/clone_guard.dart';
import '../tts/clone_profiles.dart' show isCloneVoiceId;
import '../tts/tts_engine.dart';
import '../web/chapter_extractor.dart';
import '../services/listening_stats.dart';
import '../web/page_fetcher.dart';
import 'audio_out.dart';
import 'chapter_source.dart';
import 'utterances.dart';

/// What the reader is doing, for status lines. Whether audio is currently
/// playing or paused comes from the player itself.
enum ReaderStatus { idle, preparing, reading, waiting, finished, error }

class _Queued {
  final int chapter;
  final int sentence;
  final double seconds;

  const _Queued(this.chapter, this.sentence, this.seconds);
}

class ReaderController extends ChangeNotifier {
  final Library library;
  final ChapterSource source;
  final AudioOut out;
  final Future<SpeechSynth> Function() voice;

  /// Identifies the voice behind [voice] (id enough; the sample rate is
  /// appended where the key is used). The on-disk cache is keyed by it,
  /// so switching voices can never replay the old voice's files.
  final String Function() voiceId;

  /// How much generated audio to keep ready beyond the current sentence.
  final Duration lookahead;

  /// Paused this long (not by a call), the player is closed: its
  /// notification goes and the phone may sleep. Play picks up at the same
  /// sentence.
  final Duration idleRelease;

  /// Receives one line per notable event, for the playback log.
  final void Function(String event) log;

  /// Waits between attempts when fetching a chapter fails (see [_retrying]).
  final List<Duration> retryWaits;

  /// Where real listening time and finished chapters/books are counted.
  final ListeningStats? stats;

  /// Called when a book is opened, before its audio is made, so per-book
  /// voice and speed can be applied.
  final void Function(Book book)? onOpen;

  ReaderController({
    required this.library,
    required this.source,
    required this.out,
    required this.voice,
    required this.voiceId,
    this.lookahead = const Duration(minutes: 8),
    this.idleRelease = const Duration(minutes: 20),
    Duration idleCheck = const Duration(minutes: 1),
    Duration statsTick = const Duration(seconds: 5),
    this.stats,
    this.onOpen,
    this.log = _ignore,
    this.retryWaits = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(minutes: 1),
      Duration(minutes: 1),
      Duration(minutes: 2),
      Duration(minutes: 2),
      Duration(minutes: 4),
      Duration(minutes: 4),
    ],
  }) {
    _subs = [
      out.currentIndexStream.listen(_onIndex),
      out.completedStream.listen((_) => _onCompleted()),
    ];
    _idleTimer = Timer.periodic(idleCheck, (_) => _checkIdle());
    if (stats != null) {
      _statsTimer = Timer.periodic(statsTick, (_) => _tickStats());
    }
  }

  static void _ignore(String _) {}

  late final List<StreamSubscription<Object?>> _subs;
  late final Timer _idleTimer;
  Timer? _statsTimer;
  DateTime? _statsSavedAt;
  DateTime? _idleSince;

  // ── Sleep timer ──────────────────────────────────────────────────────
  DateTime? _sleepAt;
  Timer? _sleepTimer;
  bool _sleepAtChapterEnd = false;
  bool _disposed = false;

  /// Time left on the sleep timer, or null when no timed timer is set.
  Duration? get sleepRemaining {
    final at = _sleepAt;
    if (at == null) return null;
    final left = at.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// "Stop after current chapter" is armed.
  bool get sleepAtChapterEnd => _sleepAtChapterEnd;
  bool get sleepActive => _sleepAt != null || _sleepAtChapterEnd;

  /// Pauses after [d]. Replaces any earlier timer.
  void setSleepTimer(Duration d) {
    cancelSleep(notify: false);
    _sleepAt = DateTime.now().add(d);
    _sleepTimer = Timer(d, () => unawaited(_sleepNow('timer ran out')));
    log('Sleep timer set for ${d.inMinutes} min');
    notifyListeners();
  }

  /// Pauses when the chapter being heard ends.
  void sleepAfterChapter() {
    cancelSleep(notify: false);
    _sleepAtChapterEnd = true;
    log('Sleep timer: stop after this chapter');
    notifyListeners();
  }

  void cancelSleep({bool notify = true}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepAtChapterEnd = false;
    if (notify) notifyListeners();
  }

  /// Also called at every sentence boundary: if the OS delayed the Dart
  /// timer while the screen was off, the next sentence still stops it.
  Future<void> _sleepNow(String why) async {
    if (!sleepActive) return;
    cancelSleep(notify: false);
    log('Sleep timer: paused ($why)');
    await out.pause();
    await savePosition();
    if (!_disposed) notifyListeners();
  }

  void _tickStats() {
    final st = stats;
    if (st == null) return;
    final playing =
        status == ReaderStatus.reading && out.playing && !out.isCompleted;
    st.tick(DateTime.now(), playing: playing);
    _flushStats();
  }

  void _flushStats({bool force = false}) {
    final st = stats;
    if (st == null) return;
    final now = DateTime.now();
    final last = _statsSavedAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _statsSavedAt = now;
    unawaited(
      st.save().catchError((Object e) => log('Could not save stats: $e')),
    );
  }

  /// When playback ran out of audio and started waiting for the voice.
  DateTime? _stalledAt;

  /// Chapter downloads in flight, by "book id:chapter index".
  final _fetching = <String, Future<ExtractedChapter?>>{};

  /// Sentences in a row the voice failed to say.
  var _synthFailures = 0;

  // Voice speed since the last report: sentences, seconds spent, seconds made.
  var _made = 0;
  var _spent = 0.0;
  var _madeSeconds = 0.0;

  Book? book;
  ReaderStatus status = ReaderStatus.idle;

  /// Short line for the UI ("Fetching the next chapter…"), or error text.
  String? message;

  /// The chapter being heard (or about to be), and the sentence within it.
  LoadedChapter? chapter;
  int sentence = 0;

  final _chapters = <int, LoadedChapter>{};
  final _queue = <_Queued>[];
  int _generation = 0;
  bool _producerDone = false;
  bool _producerFailed = false;
  Completer<void>? _room;
  Timer? _saveTimer;

  /// Opens [b] at its saved position and starts reading.
  Future<void> open(Book b, {bool autoplay = true}) async {
    if (book != null && book!.id != b.id) await savePosition();
    book = b;
    _chapters.clear();
    onOpen?.call(b);
    await library.touch(b);
    await _restart(b.chapterIndex, b.sentenceIndex, autoplay: autoplay);
  }

  /// Audio is playing, or about to be (the first sentences are being made,
  /// or the voice is catching up): switching now would cut it off.
  bool get isRunning => switch (status) {
    ReaderStatus.preparing || ReaderStatus.waiting => true,
    ReaderStatus.reading => out.playing && !out.isCompleted,
    _ => false,
  };

  /// [chapterIndex] of [b] is the chapter loaded in the player.
  bool isCurrent(Book b, int chapterIndex) =>
      book?.id == b.id &&
      status != ReaderStatus.idle &&
      b.chapterIndex == chapterIndex;

  /// Listens to [chapterIndex] of [b] from its bookmark (or its start). The
  /// chapter already in the player is never started over: it carries on,
  /// resuming if paused. With [autoplay] false the chapter is only loaded:
  /// nothing is spoken until the user presses play (the index screens use
  /// this so opening a book or chapter never starts narration), and a
  /// chapter that is already loaded is left exactly as it is.
  Future<void> listenTo(Book b, int chapterIndex,
      {bool autoplay = true}) async {
    if (isCurrent(b, chapterIndex)) {
      if (autoplay && !isRunning) await togglePlay();
      return;
    }
    b.moveTo(chapterIndex);
    if (book?.id == b.id && status != ReaderStatus.idle) {
      await jumpTo(chapterIndex, b.sentenceIndex, autoplay: autoplay);
    } else {
      await open(b, autoplay: autoplay);
    }
  }

  /// Moves to [chapterIndex]/[sentenceIndex], reusing queued audio if the
  /// target is already generated. [autoplay] false loads the target paused.
  Future<void> jumpTo(int chapterIndex, int sentenceIndex,
      {bool autoplay = true}) async {
    if (!autoplay) {
      await _restart(chapterIndex, sentenceIndex, autoplay: false);
      return;
    }
    final i = _queue.indexWhere(
      (q) => q.chapter == chapterIndex && q.sentence == sentenceIndex,
    );
    if (i >= 0) {
      try {
        await out.playFrom(i);
      } catch (_) {
        // The playlist was rebuilt under us (e.g. the idle release
        // cleared it): regenerate from the target instead of throwing.
        await _restart(chapterIndex, sentenceIndex, autoplay: true);
        return;
      }
      _setStatus(ReaderStatus.reading);
      return;
    }
    await _restart(chapterIndex, sentenceIndex, autoplay: true);
  }

  Future<void> skipSentence(int delta) async {
    final ch = chapter;
    if (ch == null) return;
    final target = sentence + delta;
    if (target < 0) return previousChapter();
    if (target >= ch.utterances.length) return nextChapter();
    await jumpTo(ch.index, target);
  }

  Future<void> nextChapter() async {
    final ch = chapter;
    if (ch != null) await jumpTo(ch.index + 1, 0);
  }

  Future<void> previousChapter() async {
    final ch = chapter;
    if (ch == null) return;
    // Like a music player: a tap mid-chapter restarts the chapter.
    await jumpTo(sentence > 2 || ch.index == 0 ? ch.index : ch.index - 1, 0);
  }

  /// Pauses when the app leaves the foreground because the user switched
  /// screen-off playback off in Settings. Does nothing if already paused.
  Future<void> pauseForBackground() async {
    if (_disposed || !out.playing || out.isCompleted) return;
    log('Paused: background playback is off in Settings');
    await out.pause();
    await savePosition();
    _flushStats(force: true);
  }

  Future<void> togglePlay() async {
    log(
      out.playing && !out.isCompleted
          ? 'You pressed pause'
          : 'You pressed play',
    );
    if (out.playing && !out.isCompleted) {
      await out.pause();
      await savePosition();
      _flushStats(force: true);
    } else if (_queue.isEmpty ||
        status == ReaderStatus.finished ||
        status == ReaderStatus.error) {
      final b = book;
      if (b != null) {
        await _restart(b.chapterIndex, b.sentenceIndex, autoplay: true);
      }
    } else {
      await out.play();
    }
    notifyListeners();
  }

  Future<void> setContinuous(bool value) async {
    final b = book;
    if (b == null) return;
    b.continuous = value;
    await library.save();
    // Switched on after reading stopped at a chapter end: carry on.
    if (value && _producerDone && _queue.isNotEmpty) {
      unawaited(
        _produce(_generation, _queue.last.chapter + 1, 0, first: false),
      );
    }
    notifyListeners();
  }

  /// Tells listeners the book's own speed or voice changed.
  void prefsChanged() => notifyListeners();

  /// Stops reading and empties the player (e.g. the book was deleted).
  Future<void> close() async {
    cancelSleep(notify: false);
    await savePosition();
    _generation++;
    _queue.clear();
    await out.clear();
    book = null;
    chapter = null;
    _setStatus(ReaderStatus.idle);
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    _saveTimer?.cancel();
    _idleTimer.cancel();
    _statsTimer?.cancel();
    _sleepTimer?.cancel();
    _generation++;
    super.dispose();
  }

  /// Keeping the player open while paused keeps the phone awake (that is
  /// what lets reading resume after a call, or after the voice falls
  /// behind with the screen off), so a long pause closes it.
  void _checkIdle() {
    if (_queue.isEmpty || isRunning || out.interrupted) {
      _idleSince = null;
      return;
    }
    final since = _idleSince ??= DateTime.now();
    if (DateTime.now().difference(since) < idleRelease) return;
    _idleSince = null;
    log(
      'Paused for ${idleRelease.inMinutes} min: closed the player '
      '(play carries on from the same sentence)',
    );
    unawaited(() async {
      await savePosition();
      _generation++;
      _queue.clear();
      _wakeProducer();
      await out.clear();
      notifyListeners();
    }());
  }

  // ── Producer ───────────────────────────────────────────────────────────

  Future<void> _restart(int ch, int s, {required bool autoplay}) async {
    final gen = ++_generation;
    _queue.clear();
    _producerDone = false;
    _wakeProducer();
    await out.clear();
    sentence = s;
    message = null;
    _setStatus(ReaderStatus.preparing);
    unawaited(_produce(gen, ch, s, first: true, autoplay: autoplay));
  }

  Future<void> _produce(
    int gen,
    int ch,
    int s, {
    required bool first,
    bool autoplay = true,
  }) async {
    _producerDone = false;
    _producerFailed = false;
    try {
      final synth = await voice();
      while (gen == _generation) {
        final loaded = await _load(gen, ch);
        if (gen != _generation) return;
        if (loaded == null) break; // No further chapter.
        await _checkVoiceDir(book!, ch, audioKey(voiceId(), synth.sampleRate));
        if (gen != _generation) return;
        _fetchEarly(book!, ch + 1);
        if (first) {
          chapter = loaded;
          // An empty chapter (no utterances at all) made clamp(0, -1)
          // throw RangeError (issue #4): skip it, like the loop below does.
          s = loaded.utterances.isEmpty
              ? 0
              : s.clamp(0, loaded.utterances.length - 1);
          sentence = s;
          notifyListeners();
        }

        for (var i = s; i < loaded.utterances.length; i++) {
          await _waitForRoom(gen);
          if (gen != _generation) return;
          final seconds = await _ensureAudio(synth, loaded, i);
          if (gen != _generation) return;
          final item = AudioItem(
            library.audioFile(book!, ch, i).path,
            '${book!.id}:$ch:$i',
            loaded.title,
            book!.title,
          );
          _queue.add(_Queued(ch, i, seconds));
          if (first) {
            first = false;
            await out.start([item], play: autoplay);
            _setStatus(ReaderStatus.reading);
          } else {
            // Playback only completes if it ran out of audio while playing,
            // so a completed player means the listener is waiting for us.
            final stalled = out.isCompleted;
            await out.append(item);
            // Re-checked: completed may have fired while append was in
            // flight, which would strand the player on "completed" with
            // an unplayed item.
            if (stalled || out.isCompleted) {
              final waited = _stalledAt == null
                  ? ''
                  : ' after ${DateTime.now().difference(_stalledAt!).inSeconds} s';
              _stalledAt = null;
              log('The voice caught up$waited: playing again');
              await out.playFrom(_queue.length - 1);
              _setStatus(ReaderStatus.reading);
            }
          }
        }
        if (!book!.continuous) break;
        ch++;
        s = 0;
        // Reading on: skip front/back matter such as a copyright page.
        final chapters = book!.chapters;
        while (ch < chapters.length && chapters[ch].skippable) {
          ch++;
        }
      }
    } catch (e) {
      if (gen != _generation) return;
      log('Could not prepare more audio: $e');
      message = '$e';
      _producerDone = true;
      _producerFailed = true;
      // Audio already queued keeps playing; the error shows when it runs out.
      _setStatus(
        _queue.isEmpty || out.isCompleted ? ReaderStatus.error : status,
      );
      return;
    }
    if (gen != _generation) return;
    _producerDone = true;
    if (_queue.isEmpty || out.isCompleted) {
      _setStatus(ReaderStatus.finished);
    } else {
      notifyListeners();
    }
  }

  Future<LoadedChapter?> _load(int gen, int index) async {
    final cached = _chapters[index];
    if (cached != null) return cached;
    final b = book!;
    final what = index < b.chapters.length
        ? 'Loading “${b.chapters[index].title}”'
        : 'Fetching the next chapter';
    message = '$what…';
    notifyListeners();
    final text = await _retrying(gen, what, () => _text(b, index));
    if (gen != _generation) return null;
    message = text == null ? 'No next chapter yet — you\'re caught up.' : null;
    if (text == null) return null;
    final loaded = LoadedChapter.build(index, text);
    _chapters[index] = loaded;
    _chapters.removeWhere((k, _) => k < index - 2 || k > index + 2);
    return loaded;
  }

  /// Guards the on-disk cache against voice changes: every chapter folder
  /// carries a tiny `voice` marker with the voice (and sample rate) that
  /// made its WAVs. A missing or mismatched marker wipes that chapter so
  /// the current voice regenerates it, instead of replaying another
  /// voice's audio (issue #3). Old shelves (no marker) pay for one
  /// regeneration per chapter and are then protected.
  Future<void> _checkVoiceDir(Book b, int ch, String key) async {
    final dir = library.audioDir(b, ch);
    final marker = File(p.join(dir.path, 'voice'));
    String? stamped;
    try {
      if (await marker.exists()) stamped = await marker.readAsString();
    } catch (_) {
      stamped = null; // unreadable marker: treat as a miss below
    }
    if (stamped == key) return;
    log('Voice changed: clearing cached audio for chapter ${ch + 1}');
    if (await dir.exists()) {
      await for (final e in dir.list()) {
        if (e.path != marker.path) await e.delete(recursive: true);
      }
    } else {
      await dir.create(recursive: true);
    }
    // Atomic write like the rest of the repo: never leave a half marker.
    final tmp = File('${marker.path}.tmp');
    await tmp.writeAsString(key);
    await tmp.rename(marker.path);
  }

  /// Generates sentence [i] unless its file is already on disk; returns
  /// its length in seconds.
  Future<double> _ensureAudio(
    SpeechSynth synth,
    LoadedChapter ch,
    int i,
  ) async {
    final file = library.audioFile(book!, ch.index, i);
    if (await file.exists()) {
      // Reuse only a whole WAV of this voice's sample rate: a file cut
      // short (killed app, full disk) or written at another rate would
      // play as a stutter or at the wrong pitch.
      final seconds = await wavSeconds(file, synth.sampleRate);
      if (seconds != null) return seconds;
      log('Cached audio for sentence ${i + 1} was incomplete: regenerating');
    }
    final u = ch.utterances[i];
    SynthResult result;
    try {
      result = await synth.synthesize(u.text);
      _synthFailures = 0;
    } catch (e) {
      // One sentence the voice can't say must not end reading: it is
      // skipped. A voice that fails every time is a real error, though.
      if (++_synthFailures >= 3) rethrow;
      log(
        'The voice could not say sentence ${i + 1} of “${ch.title}” ($e): skipped',
      );
      result = SynthResult(Float32List(0), synth.sampleRate, Duration.zero);
    }
    _noteSpeed(result);
    final samples = concat([
      normalizeLoudness(result.samples, result.sampleRate,
          fitPeaks: isCloneVoiceId(voiceId())),
      silence(u.pauseAfter, result.sampleRate),
    ]);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await writeWav(tmp, samples, result.sampleRate);
    await tmp.rename(file.path); // never leave a half-written file behind
    return samples.length / result.sampleRate;
  }

  /// A chapter's text, sharing one download between the producer and an
  /// early fetch of the same chapter.
  Future<ExtractedChapter?> _text(Book b, int index) {
    final key = '${b.id}:$index';
    // (A block body: returning the removed future would make this one
    // wait for itself.)
    return _fetching[key] ??= source.load(b, index).whenComplete(() {
      _fetching.remove(key);
    });
  }

  /// Fetches the next web chapter as soon as this one starts, rather than
  /// minutes later when the screen may be off and the phone stingy with
  /// network. A failure here is fine: it is fetched again when needed.
  void _fetchEarly(Book b, int index) {
    if (b.kind != BookKind.web || !b.continuous) return;
    _text(b, index).then(
      (_) {},
      onError: (Object e) {
        log(
          'Fetching the next chapter early failed ($e); will retry when needed',
        );
      },
    );
  }

  /// Runs [op] again after a wait when it fails for a reason that may pass
  /// (no network, a site timing out): with the screen off a phone may cut
  /// an app's network for minutes, and one failed download must not end
  /// reading for good. Gives up after about a quarter of an hour.
  Future<T> _retrying<T>(int gen, String what, Future<T> Function() op) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await op();
      } catch (e) {
        if (gen != _generation ||
            attempt >= retryWaits.length ||
            !_mayPass(e)) {
          rethrow;
        }
        final wait = retryWaits[attempt];
        log('$what failed ($e). Trying again in ${wait.inSeconds} s');
        message = '$what failed — trying again in ${wait.inSeconds} s…';
        notifyListeners();
        await Future<void>.delayed(wait);
        if (gen != _generation) rethrow;
      }
    }
  }

  static bool _mayPass(Object e) =>
      e is FetchError ||
      e is SiteBlockedError ||
      e is TimeoutException ||
      e is SocketException ||
      e is HttpException ||
      e is HandshakeException ||
      e is http.ClientException ||
      e is TlsException ||
      e is CertificateException ||
      e is OSError;

  /// Logs how fast the voice runs every 25 sentences: below 1× real time
  /// it can't keep up, and playback will wait for it.
  void _noteSpeed(SynthResult r) {
    _made++;
    _spent += r.elapsed.inMicroseconds / 1e6;
    _madeSeconds += r.audioSeconds;
    if (_made < 25) return;
    final speed = _madeSeconds / (_spent == 0 ? 1e-6 : _spent);
    log(
      'Voice speed: ${speed.toStringAsFixed(1)}× real time '
      '($_made sentences, ${_secondsAhead().round()} s ready ahead)',
    );
    _made = 0;
    _spent = 0;
    _madeSeconds = 0;
  }

  double _secondsAhead() {
    final current = out.currentIndex ?? 0;
    var total = 0.0;
    for (var k = current + 1; k < _queue.length; k++) {
      total += _queue[k].seconds;
    }
    return total;
  }

  Future<void> _waitForRoom(int gen) async {
    while (gen == _generation &&
        _secondsAhead() > lookahead.inMilliseconds / 1000) {
      _room ??= Completer<void>();
      await _room!.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
  }

  void _wakeProducer() {
    _room?.complete();
    _room = null;
  }

  // ── Position tracking ──────────────────────────────────────────────────

  void _onIndex(int? index) {
    final b = book;
    if (index == null || b == null || index >= _queue.length) return;
    final q = _queue[index];
    final changedChapter = chapter?.index != q.chapter;
    if (changedChapter) {
      // Played on past its last sentence: next time it starts over.
      final left = chapter;
      if (left != null &&
          (b.marks[left.index]?.sentence ?? -1) >= left.utterances.length - 1) {
        b.marks.remove(left.index);
        stats?.chapterCompleted(b.id, left.index);
      }
      final loaded = _chapters[q.chapter];
      if (loaded != null) chapter = loaded;
      unawaited(
        library.pruneAudio(b, keepFrom: q.chapter - 1, keepTo: q.chapter + 3),
      );
    }
    sentence = q.sentence;
    b.chapterIndex = q.chapter;
    b.sentenceIndex = q.sentence;
    if (q.sentence == 0) {
      b.marks.remove(q.chapter);
    } else {
      // No known length (chapter evicted from memory): don't record a
      // total of 0, which resumeAt could never clear and would stick as
      // a bogus mid-chapter bookmark.
      final total = _chapters[q.chapter]?.utterances.length ?? 0;
      if (total > 0) {
        b.marks[q.chapter] = (sentence: q.sentence, total: total);
      } else {
        b.marks.remove(q.chapter);
      }
    }
    _wakeProducer();
    if (_sleepAtChapterEnd && changedChapter) {
      unawaited(_sleepNow('chapter ended'));
    } else if (_sleepAt != null && !DateTime.now().isBefore(_sleepAt!)) {
      unawaited(_sleepNow('time was up'));
    }
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), savePosition);
    if (changedChapter) unawaited(savePosition());
  }

  void _onCompleted() {
    if (_queue.isEmpty) return;
    // The player ran out of audio: nothing is left for a timer to stop.
    if (_producerDone) cancelSleep();
    if (_producerDone && !_producerFailed) {
      final b = book;
      final ch = chapter;
      if (b != null && ch != null) {
        stats?.chapterCompleted(b.id, ch.index);
        if (ch.index >= b.chapters.length - 1) stats?.bookCompleted(b.id);
      }
      _flushStats(force: true);
    }
    if (_producerDone) {
      _setStatus(_producerFailed ? ReaderStatus.error : ReaderStatus.finished);
    } else {
      _setStatus(ReaderStatus.waiting);
    }
  }

  Future<void> savePosition() async {
    final b = book;
    if (b != null) await library.touch(b);
  }

  void _setStatus(ReaderStatus s) {
    if (s != status) {
      if (s == ReaderStatus.waiting) _stalledAt = DateTime.now();
      final where = chapter == null
          ? ''
          : ' at chapter ${chapter!.index + 1}, sentence ${sentence + 1}';
      final line = switch (s) {
        ReaderStatus.waiting => 'Ran out of audio$where: waiting for the voice',
        ReaderStatus.error => 'Stopped by an error$where: $message',
        ReaderStatus.finished =>
          'Finished$where${message == null ? '' : ': $message'}',
        // "The voice caught up" already says so.
        ReaderStatus.reading when status == ReaderStatus.waiting => null,
        _ => 'Status: ${s.name}$where',
      };
      if (line != null) log(line);
    }
    status = s;
    notifyListeners();
  }

  /// Whole minutes of generated audio at or after the player position.
  /// The status strip shows this so listeners see the engine working.
  double get bufferedMinutes {
    final at = out.currentIndex;
    var total = 0.0;
    for (var i = 0; i < _queue.length; i++) {
      if (at == null || i >= at) total += _queue[i].seconds;
    }
    return total / 60;
  }

  @visibleForTesting
  List<(int, int)> get queued => [
    for (final q in _queue) (q.chapter, q.sentence),
  ];
}
