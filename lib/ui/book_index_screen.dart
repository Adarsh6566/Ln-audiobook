import 'dart:async';

import 'package:flutter/material.dart';

import '../library/library.dart';
import '../reader/chapter_source.dart';
import '../reader/reader_controller.dart';
import '../services/app_services.dart';
import 'chapter_status.dart';
import 'library_screen.dart';
import 'reader_screen.dart';
import 'widgets/book_cover.dart';
import 'widgets/chapter_index_list.dart';
import 'widgets/kind_chip.dart';

/// A book's chapter index, the first screen of every book (online novel,
/// EPUB, PDF, photos): a header with the cover, title and a Resume button,
/// then one row per chapter. Opening a book shows this and starts nothing.
/// Picking a chapter (or Resume) opens the reader on it, paused: narration
/// starts only when the user presses play. The chapter that is already
/// playing carries on untouched.
///
/// For an online novel the chapter list is read here, with a loading state,
/// an error with Retry, and an honest note when the site has no findable
/// index; chapter text is only fetched when a chapter is opened.
class BookIndexScreen extends StatefulWidget {
  final Book book;

  /// Seams for tests; the app uses [AppServices].
  final ReaderController? reader;
  final Library? library;
  final Stream<Object?>? playerEvents;
  final WidgetBuilder? readerBuilder;

  /// Replaces the header cover (which reads the global settings).
  final Widget Function(Book book)? coverBuilder;

  const BookIndexScreen({
    super.key,
    required this.book,
    this.reader,
    this.library,
    this.playerEvents,
    this.readerBuilder,
    this.coverBuilder,
  });

  @override
  State<BookIndexScreen> createState() => _BookIndexScreenState();
}

class _BookIndexScreenState extends State<BookIndexScreen> {
  final _list = GlobalKey<ChapterIndexListState>();
  bool _refreshing = false;
  String? _indexError;

  Book get _book => widget.book;
  ReaderController get _reader => widget.reader ?? AppServices.instance.reader;
  Library get _library => widget.library ?? AppServices.instance.library;

  /// A web novel whose chapter list can be read from its site (not a page
  /// that was cut into parts, whose list is already complete).
  bool get _hasWebIndex =>
      _book.kind == BookKind.web &&
      !Library.isSplitPage(_book) &&
      _reader.source is WebChapterSource;

  /// The site was asked and has no chapter list we could find.
  bool get _noIndex =>
      _hasWebIndex &&
      !_refreshing &&
      _indexError == null &&
      _book.tocUrl == null &&
      _book.tocCheckedAt != null;

  @override
  void initState() {
    super.initState();
    // A novel nobody has asked for its chapter list yet (just added, or
    // from an older version): read it now, showing progress.
    if (_hasWebIndex && _book.tocCheckedAt == null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => unawaited(_loadIndex(announce: false)));
    }
  }

  /// Opens the reader on [chapter] without playing. See the class comment.
  Future<void> _open(BuildContext context, int chapter) async {
    final reader = _reader;
    if (!reader.isCurrent(_book, chapter) &&
        !await confirmSwitch(context, _book.chapters[chapter].title,
            reader: reader)) {
      return;
    }
    await reader.listenTo(_book, chapter, autoplay: false);
    if (!context.mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: widget.readerBuilder ?? (_) => const ReaderScreen()));
  }

  /// Reads (or re-reads) a web novel's chapter index and appends new
  /// chapters; progress, bookmarks and cached text are untouched.
  Future<void> _loadIndex({bool announce = true}) async {
    final source = _reader.source;
    if (source is! WebChapterSource || _refreshing) return;
    setState(() {
      _refreshing = true;
      _indexError = null;
    });
    String? message;
    try {
      final added = await source.refreshIndex(_book);
      if (announce) {
        message = added == null
            ? 'No chapter index found for this site. New chapters still '
                'appear as you read on.'
            : added == 0
                ? 'No new chapters.'
                : '$added new chapter${added == 1 ? '' : 's'} added.';
      }
    } on Object catch (e) {
      _indexError = '$e';
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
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
          if (_hasWebIndex)
            IconButton(
              tooltip: 'Refresh chapter list',
              icon: _refreshing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              onPressed: _refreshing ? null : _loadIndex,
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
                  !_library.books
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
        stream: widget.playerEvents ??
            AppServices.instance.player.playerStateStream,
        builder: (context, _) => ListenableBuilder(
          listenable: Listenable.merge([_library, _reader]),
          builder: (context, _) {
            if (_book.chapters.isEmpty) return _empty(context);
            return ChapterIndexList(
              key: _list,
              book: _book,
              header: _header(context),
              markRead: true,
              statusOf: (i) => chapterStatus(_book, i, _reader),
              isPlaying: (i) => _reader.isCurrent(_book, i) && _reader.isRunning,
              onOpen: (i) => _open(context, i),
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
              widget.coverBuilder?.call(_book) ??
                  BookCover(
                      title: _book.title,
                      kind: _book.kind.name,
                      width: 112,
                      coverFile: _library.coverFile(_book)),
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
          _indexStatus(context),
        ],
      ),
    );
  }

  /// Opens the reader at the saved place, paused (the reader has the Play
  /// button).
  Widget _resumeButton(BuildContext context) {
    final reader = _reader;
    final current = _book.currentChapter;
    final started = _book.sentenceIndex > 0 ||
        _book.chapterIndex > _book.chapters.indexWhere((c) => !c.skippable);
    final playing = reader.isCurrent(_book, _book.chapterIndex) && reader.isRunning;
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: current == null ? null : () => _open(context, _book.chapterIndex),
      icon: Icon(playing ? Icons.volume_up : Icons.menu_book),
      label: Text(
        current == null
            ? 'Start reading'
            : playing
                ? 'Now playing: ${current.title}'
                : started
                    ? 'Resume reading: ${current.title}'
                    : 'Start reading',
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// Loading, error (with Retry) or "no index found" for an online novel's
  /// chapter list; nothing for other books.
  Widget _indexStatus(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    if (_refreshing) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(children: [
          const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(child: Text('Finding the chapter list…', style: muted)),
        ]),
      );
    }
    final error = _indexError;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Could not read the chapter list: $error', style: muted),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: _loadIndex,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry')),
          ),
        ]),
      );
    }
    if (_noIndex) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              'No full chapter list was found for this site. You can still '
              'read from the chapter above; later chapters are found through '
              'its "next" links as you go.',
              style: muted),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: () => _open(context, _book.chapterIndex),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open the chapter directly')),
          ),
        ]),
      );
    }
    return const SizedBox.shrink();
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
