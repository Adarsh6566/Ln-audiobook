import 'package:flutter/material.dart';

import '../library/library.dart';
import '../services/app_services.dart';
import 'chapter_status.dart';
import 'reader_screen.dart';

/// A PDF/EPUB's chapter list: tap a chapter to listen to it. Each chapter
/// carries on from where you left it, and the one playing never restarts.
class BookIndexScreen extends StatelessWidget {
  final Book book;

  const BookIndexScreen({super.key, required this.book});

  Future<void> _listen(BuildContext context, int chapter) async {
    final reader = AppServices.instance.reader;
    if (!reader.isCurrent(book, chapter) &&
        !await confirmSwitch(context, book.chapters[chapter].title)) {
      return;
    }
    await reader.listenTo(book, chapter);
    if (!context.mounted) return;
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const ReaderScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppServices.instance;
    return Scaffold(
      appBar: AppBar(title: Text(book.title, maxLines: 2)),
      // The player's own state too: pausing from the lock screen or a
      // headset should show here.
      body: StreamBuilder(
        stream: s.player.playerStateStream,
        builder: (context, _) => ListenableBuilder(
          listenable: Listenable.merge([s.library, s.reader]),
          builder: (context, _) => ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: book.chapters.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _continueButton(context);
              final index = i - 1;
              final chapter = book.chapters[index];
              final dim = chapter.skippable;
              final status = chapterStatus(book, index, s.reader);
              final playing = s.reader.isCurrent(book, index) && s.reader.isRunning;
              return ListTile(
                leading: SizedBox(
                  width: 32,
                  child: Text('${index + 1}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelLarge?.copyWith(
                          color: dim ? theme.disabledColor : null)),
                ),
                title: Text(chapter.title,
                    style: dim ? TextStyle(color: theme.disabledColor) : null),
                subtitle: status != null
                    ? Text(status)
                    : dim
                        ? const Text('Skipped when reading on')
                        : null,
                selected: index == book.chapterIndex,
                trailing: Icon(playing
                    ? Icons.volume_up
                    : status != null
                        ? Icons.bookmark
                        : Icons.play_circle_outline),
                onTap: () => _listen(context, index),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _continueButton(BuildContext context) {
    final reader = AppServices.instance.reader;
    final current = book.currentChapter;
    final started = book.sentenceIndex > 0 ||
        book.chapterIndex > book.chapters.indexWhere((c) => !c.skippable);
    final playing = reader.isCurrent(book, book.chapterIndex) && reader.isRunning;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: FilledButton.icon(
        onPressed: () => _listen(context, book.chapterIndex),
        icon: Icon(playing ? Icons.volume_up : Icons.headphones),
        label: Text(
          current == null
              ? 'Start listening'
              : playing
                  ? 'Now playing: ${current.title}'
                  : started
                      ? 'Continue: ${current.title}'
                      : 'Start listening',
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
