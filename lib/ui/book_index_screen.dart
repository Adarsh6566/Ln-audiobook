import 'dart:async';

import 'package:flutter/material.dart';

import '../library/library.dart';
import '../services/app_services.dart';
import 'chapter_status.dart';
import 'library_screen.dart';
import 'reader_screen.dart';
import 'widgets/book_cover.dart';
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
  final _scroll = ScrollController();
  final _filter = TextEditingController();

  /// Marks the current chapter's row so "Jump to current" can scroll to it.
  final _currentKey = GlobalKey();
  String _query = '';

  Book get _book => widget.book;

  @override
  void dispose() {
    _scroll.dispose();
    _filter.dispose();
    super.dispose();
  }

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

  /// Scrolls the list back to the chapter being heard. Clears a search
  /// first, since the current chapter may be filtered out.
  void _jumpToCurrent() {
    if (_book.chapters.isEmpty) return;
    if (_query.isNotEmpty) {
      setState(() {
        _query = '';
        _filter.clear();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _currentKey.currentContext;
      if (row != null) {
        unawaited(Scrollable.ensureVisible(row,
            alignment: 0.4, duration: const Duration(milliseconds: 300)));
      }
    });
  }

  /// Chapter indexes matching the search box, or every chapter unfiltered.
  List<int> _visible() {
    if (_query.isEmpty) {
      return List<int>.generate(_book.chapters.length, (i) => i);
    }
    return [
      for (var i = 0; i < _book.chapters.length; i++)
        if (_book.chapters[i].title.toLowerCase().contains(_query)) i,
    ];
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
              onPressed: _jumpToCurrent,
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
            final visible = _visible();
            return Scrollbar(
              controller: _scroll,
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(child: _header(context)),
                  // A search box only earns its space on long lists.
                  if (_book.chapters.length > 8)
                    SliverToBoxAdapter(child: _search(context)),
                  if (visible.isEmpty)
                    SliverToBoxAdapter(child: _noMatches(context))
                  else
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 24),
                      sliver: SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) =>
                            _chapterRow(context, visible[i]),
                      ),
                    ),
                ],
              ),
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

  Widget _search(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: TextField(
        controller: _filter,
        decoration: InputDecoration(
          hintText: 'Search chapters',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() {
                    _query = '';
                    _filter.clear();
                  }),
                ),
          border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(16))),
        ),
        onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
      ),
    );
  }

  Widget _chapterRow(BuildContext context, int index) {
    final theme = Theme.of(context);
    final s = AppServices.instance;
    final chapter = _book.chapters[index];
    final dim = chapter.skippable;
    final status = chapterStatus(_book, index, s.reader);
    final playing = s.reader.isCurrent(_book, index) && s.reader.isRunning;
    return ListTile(
      key: index == _book.chapterIndex ? _currentKey : null,
      leading: SizedBox(
        width: 32,
        child: Text('${index + 1}',
            textAlign: TextAlign.end,
            style: theme.textTheme.labelLarge
                ?.copyWith(color: dim ? theme.disabledColor : null)),
      ),
      title: Text(chapter.title,
          style: dim ? TextStyle(color: theme.disabledColor) : null),
      subtitle: status != null
          ? Text(status)
          : dim
              ? const Text('Skipped when reading on')
              : null,
      selected: index == _book.chapterIndex,
      trailing: Icon(playing
          ? Icons.volume_up
          : status != null
              ? Icons.bookmark
              : Icons.play_circle_outline),
      onTap: () => _listen(context, index),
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

  Widget _noMatches(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      child: Center(
        child: Text('No chapters match your search.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}
