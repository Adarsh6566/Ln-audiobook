import 'package:flutter/material.dart';

import '../library/library.dart';
import '../reader/chapter_source.dart';
import '../services/app_services.dart';
import 'chapter_status.dart';
import 'library_screen.dart';
import 'reader_screen.dart';
import 'widgets/book_cover.dart';
import 'widgets/chapter_index_list.dart';
import 'widgets/kind_chip.dart';

/// A PDF/EPUB's chapter list: a header with the cover, title and a Resume
/// button, then one row per chapter. Tap a chapter to listen to it. Each
/// chapter carries on from where you left it, and the one playing never
/// restarts.
class BookIndexScreen extends StatefulWidget {
  final Book book;

  const BookIndexScreen({super.key, required this.book});

  @override
  State<BookIndexScreen> createState() => _BookIndexScreenState();
}

class _BookIndexScreenState extends State<BookIndexScreen> {
  final _list = GlobalKey<ChapterIndexListState>();
  bool _refreshing = false;

  Book get _book => widget.book;

  Future<void> _listen(BuildContext context, int chapter) async {
    final reader = AppServices.instance.reader;
    if (!reader.isCurrent(_book, chapter) &&
        !await confirmSwitch(context, _book.chapters[chapter].title)) {
      return;
    }
    await reader.listenTo(_book, chapter);
    if (!context.mounted) return;
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const ReaderScreen()));
  }

  /// Re-reads a web novel's chapter index and appends new chapters.
  Future<void> _refresh() async {
    final source = AppServices.instance.reader.source;
    if (source is! WebChapterSource || _refreshing) return;
    setState(() => _refreshing = true);
    String message;
    try {
      final added = await source.refreshIndex(_book);
      message = added == null
          ? 'No chapter index found for this site. New chapters still '
              'appear as you read on.'
          : added == 0
              ? 'No new chapters.'
              : '$added new chapter${added == 1 ? '' : 's'} added.';
    } on Object catch (e) {
      message = 'Could not refresh the chapter list: $e';
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(_book.title, maxLines: 2),
        actions: [
          if (_book.chapters.isNotEmpty)
            IconButton(
              tooltip: 'Jump to current chapter',
              icon: const Icon(Icons.my_location),
              onPressed: () =>
                  _list.currentState?.scrollToChapter(_book.chapterIndex),
            ),
          if (_book.kind == BookKind.web)
            IconButton(
              tooltip: 'Refresh chapter list',
              icon: _refreshing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              onPressed: _refreshing ? null : _refresh,
            ),
          // Shared shelf menu (rename / generated cover / remove). The
          // library_screen import cycles back to this file, which analyzes
          // clean and matches the existing pattern (library_screen already
          // imports this file for the same helpers in reverse).
          PopupMenuButton<String>(
            tooltip: 'Book options',
            onSelected: (action) async {
              await handleBookAction(context, _book, action);
              if (!context.mounted) return;
              if (action == 'delete' &&
                  !AppServices.instance.library.books
                      .any((b) => b.id == _book.id)) {
                Navigator.pop(context);
                return;
              }
              // The AppBar title lives outside the ListenableBuilder below,
              // so repaint it after a rename or cover change.
              setState(() {});
            },
            itemBuilder: (_) => bookMenuItems(_book),
          ),
        ],
      ),
      // The player's own state too: pausing from the lock screen or a
      // headset should show here.
      body: StreamBuilder(
        stream: s.player.playerStateStream,
        builder: (context, _) => ListenableBuilder(
          listenable: Listenable.merge([s.library, s.reader]),
          builder: (context, _) {
            if (_book.chapters.isEmpty) return _empty(context);
            return ChapterIndexList(
              key: _list,
              book: _book,
              header: _header(context),
              markRead: _book.kind == BookKind.web,
              statusOf: (i) => chapterStatus(_book, i, s.reader),
              isPlaying: (i) => s.reader.isCurrent(_book, i) && s.reader.isRunning,
              onOpen: (i) => _listen(context, i),
            );
          },
        ),
      ),
    );
  }

  /// Cover, title in Fraunces (via the theme's headline style), kind badge
  /// and the Resume button that opens the reader exactly as before.
  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppServices.instance;
    final stories = _book.chapters.where((c) => !c.skippable).length;
    final origin = _book.origin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BookCover(
                  title: _book.title,
                  kind: _book.kind.name,
                  width: 112,
                  coverFile: s.library.coverFile(_book)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_book.title,
                        style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    KindChip(_book.kind.name),
                    const SizedBox(height: 8),
                    Text(
                      '${_book.chapters.length} chapters'
                      '${stories != _book.chapters.length ? ' · $stories to hear' : ''}'
                      '${origin.isNotEmpty ? ' · $origin' : ''}',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _resumeButton(context),
        ],
      ),
    );
  }

  Widget _resumeButton(BuildContext context) {
    final reader = AppServices.instance.reader;
    final current = _book.currentChapter;
    final started = _book.sentenceIndex > 0 ||
        _book.chapterIndex > _book.chapters.indexWhere((c) => !c.skippable);
    final playing = reader.isCurrent(_book, _book.chapterIndex) && reader.isRunning;
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: () => _listen(context, _book.chapterIndex),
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
    );
  }

  Widget _empty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text('No chapters in this book yet',
            textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
      ),
    );
  }
}
