/// What the listener has actually heard: seconds of real playback per day,
/// chapters finished, books finished. Kept on the device in one small JSON
/// file. Pure logic plus an atomic save, so it can be tested with a fake
/// clock.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class ListeningStats extends ChangeNotifier {
  final File? _file;

  /// Seconds listened per local day, keyed "YYYY-MM-DD".
  final Map<String, double> _daily;

  /// "bookId:chapterIndex" of every chapter heard to its end. A set, so a
  /// chapter replayed or reported twice counts once.
  final Set<String> _chapters;
  final Set<String> _books;

  DateTime? _lastTick;
  bool _lastPlaying = false;

  /// A tick further from the last one than this is not counted: the app was
  /// suspended or the clock jumped, and nobody can say it was listening.
  static const maxGap = Duration(seconds: 15);

  ListeningStats._(this._file, this._daily, this._chapters, this._books);

  ListeningStats.empty() : this._(null, {}, {}, {});

  static Future<ListeningStats> open(File file) async {
    try {
      if (await file.exists()) {
        final j = jsonDecode(await file.readAsString()) as Map;
        return ListeningStats._(
          file,
          {
            for (final e in (j['daily'] as Map? ?? {}).entries)
              e.key as String: (e.value as num).toDouble(),
          },
          {...((j['chapters'] as List?) ?? const []).cast<String>()},
          {...((j['books'] as List?) ?? const []).cast<String>()},
        );
      }
    } catch (_) {
      // A damaged file starts the counters over rather than blocking the app.
    }
    return ListeningStats._(file, {}, {}, {});
  }

  static String dayKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// Call regularly with the current time and whether audio is playing.
  /// Time is added only when playing at both this tick and the previous one,
  /// and the gap between them is short, so pauses and suspends add nothing
  /// and no moment is counted twice.
  void tick(DateTime now, {required bool playing}) {
    final last = _lastTick;
    final wasPlaying = _lastPlaying;
    _lastTick = now;
    _lastPlaying = playing;
    if (last == null || !playing || !wasPlaying) return;
    final gap = now.difference(last);
    if (gap <= Duration.zero || gap > maxGap) return;
    final key = dayKey(now);
    _daily[key] = (_daily[key] ?? 0) + gap.inMilliseconds / 1000;
    notifyListeners();
  }

  /// Returns true the first time this chapter is reported.
  bool chapterCompleted(String bookId, int chapter) {
    final added = _chapters.add('$bookId:$chapter');
    if (added) notifyListeners();
    return added;
  }

  bool bookCompleted(String bookId) {
    final added = _books.add(bookId);
    if (added) notifyListeners();
    return added;
  }

  double get totalSeconds => _daily.values.fold(0.0, (a, b) => a + b);
  int get chaptersCompleted => _chapters.length;
  int get booksCompleted => _books.length;

  /// Seconds per day for the [days] days ending [today], oldest first.
  List<(DateTime, double)> recent(DateTime today, {int days = 7}) => [
        for (var i = days - 1; i >= 0; i--)
          () {
            final d = DateTime(today.year, today.month, today.day - i);
            return (d, _daily[dayKey(d)] ?? 0.0);
          }(),
      ];

  Map<String, Object> toJson() => {
        'daily': _daily,
        'chapters': _chapters.toList(),
        'books': _books.toList(),
      };

  /// Written to .tmp then renamed, like the rest of the app's files.
  Future<void> save() async {
    final f = _file;
    if (f == null) return;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()));
    await tmp.rename(f.path);
  }
}
