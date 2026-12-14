import 'dart:io';

import 'package:audiobook/services/listening_stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 14, 10);

  test('counts only time that was playing at both ticks', () {
    final s = ListeningStats.empty();
    s.tick(t0, playing: true);
    s.tick(t0.add(const Duration(seconds: 5)), playing: true); // +5
    s.tick(t0.add(const Duration(seconds: 10)), playing: false); // paused
    s.tick(t0.add(const Duration(seconds: 15)), playing: false);
    s.tick(t0.add(const Duration(seconds: 20)), playing: true); // resumed
    s.tick(t0.add(const Duration(seconds: 25)), playing: true); // +5
    expect(s.totalSeconds, 10);
  });

  test('a long gap (app suspended) adds nothing; repeats add nothing', () {
    final s = ListeningStats.empty();
    s.tick(t0, playing: true);
    s.tick(t0.add(const Duration(minutes: 10)), playing: true);
    s.tick(t0.add(const Duration(minutes: 10)), playing: true); // same instant
    expect(s.totalSeconds, 0);
  });

  test('chapters and books are counted once', () {
    final s = ListeningStats.empty();
    expect(s.chapterCompleted('b', 0), isTrue);
    expect(s.chapterCompleted('b', 0), isFalse);
    expect(s.chapterCompleted('b', 1), isTrue);
    expect(s.bookCompleted('b'), isTrue);
    expect(s.bookCompleted('b'), isFalse);
    expect((s.chaptersCompleted, s.booksCompleted), (2, 1));
  });

  test('recent lists seven days, oldest first, and survives a restart', () async {
    final dir = await Directory.systemTemp.createTemp('stats');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/stats.json');
    final s = await ListeningStats.open(file);
    s.tick(t0, playing: true);
    s.tick(t0.add(const Duration(seconds: 10)), playing: true);
    s.chapterCompleted('b', 3);
    await s.save();

    final again = await ListeningStats.open(file);
    expect(again.totalSeconds, 10);
    expect(again.chaptersCompleted, 1);
    final week = again.recent(t0);
    expect(week.length, 7);
    expect(week.last.$2, 10);
    expect(week.first.$2, 0);
    expect(week.first.$1.isBefore(week.last.$1), isTrue);
  });

  test('a damaged file starts empty instead of failing', () async {
    final dir = await Directory.systemTemp.createTemp('stats');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/stats.json')..writeAsStringSync('{nope');
    expect((await ListeningStats.open(file)).totalSeconds, 0);
  });
}
