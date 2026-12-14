import 'package:flutter/material.dart';

import '../library/library.dart';
import '../reader/reader_controller.dart';
import '../services/app_services.dart';

/// "Playing · 35% heard", "Bookmarked · 60% heard", or null for a chapter
/// you haven't started.
String? chapterStatus(Book book, int chapter, ReaderController reader) {
  final at = book.resumeAt(chapter);
  final total = book.marks[chapter]?.total ?? 0;
  final heard = at > 0 && total > 0 ? ' · ${(100 * at / total).round()}% heard' : '';
  if (reader.isCurrent(book, chapter)) {
    return '${reader.isRunning ? 'Playing' : 'Paused'}$heard';
  }
  return at > 0 ? 'Bookmarked$heard' : null;
}

/// Tapping another chapter or book while one is playing asks first instead
/// of cutting it off. Returns whether to go ahead.
Future<bool> confirmSwitch(BuildContext context, String target,
    {ReaderController? reader}) async {
  reader ??= AppServices.instance.reader;
  if (!reader.isRunning) return true;
  final playing = reader.chapter?.title ?? reader.book?.title ?? 'A chapter';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Play “$target”?'),
      content: Text('“$playing” is playing. Your place in it is bookmarked, '
          'so you can go back to it later.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep listening')),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Switch')),
      ],
    ),
  );
  return ok ?? false;
}
