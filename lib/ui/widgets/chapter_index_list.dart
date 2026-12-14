/// The scrolling chapter list of a book: header, search box, "go to chapter",
/// previous/next, and one fixed-height row per chapter. Fixed row height
/// keeps a 3000-chapter web novel lazy (only visible rows are built) and
/// lets "jump to" scroll straight to any row without building the ones in
/// between. Takes plain inputs so it can be tested without app services.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../library/library.dart';

/// Height of every row, with or without a subtitle.
const chapterRowExtent = 72.0;

class ChapterIndexList extends StatefulWidget {
  final Book book;

  /// Shown above the search box (cover, title, Resume).
  final Widget header;

  /// "Playing · 35% heard" and the like, or null for an untouched chapter.
  final String? Function(int chapter) statusOf;
  final bool Function(int chapter) isPlaying;
  final void Function(int chapter) onOpen;

  /// Chapters before the current one show a "read" tick (web novels only,
  /// where the list is the whole story).
  final bool markRead;

  const ChapterIndexList({
    super.key,
    required this.book,
    required this.header,
    required this.statusOf,
    required this.isPlaying,
    required this.onOpen,
    this.markRead = false,
  });

  @override
  State<ChapterIndexList> createState() => ChapterIndexListState();
}

class ChapterIndexListState extends State<ChapterIndexList> {
  final _scroll = ScrollController();
  final _filter = TextEditingController();
  final _headerKey = GlobalKey();
  final _toolsKey = GlobalKey();
  String _query = '';

  Book get _book => widget.book;

  @override
  void dispose() {
    _scroll.dispose();
    _filter.dispose();
    super.dispose();
  }

  /// Chapter indexes matching the search box (title, number or position).
  List<int> _visible() {
    final n = _book.chapters.length;
    if (_query.isEmpty) return List<int>.generate(n, (i) => i);
    return [
      for (var i = 0; i < n; i++)
        if (_book.chapters[i].title.toLowerCase().contains(_query) ||
            '${_book.chapters[i].number ?? i + 1}' == _query)
          i,
    ];
  }

  void _clearQuery() => setState(() {
        _query = '';
        _filter.clear();
      });

  /// Scrolls so [chapter] is near the middle. Clears a search first, since
  /// the chapter may be filtered out.
  void scrollToChapter(int chapter) {
    if (_query.isNotEmpty) _clearQuery();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients || !mounted) return;
      final top = (_headerKey.currentContext?.size?.height ?? 0) +
          (_toolsKey.currentContext?.size?.height ?? 0);
      final view = _scroll.position.viewportDimension;
      final target = top + chapter * chapterRowExtent - view * 0.4;
      unawaited(_scroll.animateTo(
          target.clamp(0.0, _scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut));
    });
  }

  /// The chapter a typed number means: the one the site numbered so, else
  /// that position in the list. Null when out of range.
  int? chapterForNumber(int n) {
    final byNumber = _book.chapters.indexWhere((c) => c.number == n);
    if (byNumber >= 0) return byNumber;
    return n >= 1 && n <= _book.chapters.length ? n - 1 : null;
  }

  Future<void> _goTo() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Go to chapter'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
              hintText: 'Chapter number (1–${_book.chapters.length})'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, controller.text),
              child: const Text('Go')),
        ],
      ),
    );
    final n = int.tryParse((text ?? '').trim());
    if (n == null || !mounted) return;
    final i = chapterForNumber(n);
    if (i == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No such chapter in this book.')));
      return;
    }
    scrollToChapter(i);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible();
    final current = _book.chapterIndex;
    final count = _book.chapters.length;
    return Scrollbar(
      controller: _scroll,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
              child: KeyedSubtree(key: _headerKey, child: widget.header)),
          if (count > 8)
            SliverToBoxAdapter(
                child: KeyedSubtree(key: _toolsKey, child: _tools(context))),
          if (visible.isEmpty)
            SliverToBoxAdapter(child: _noMatches(context))
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverFixedExtentList(
                itemExtent: chapterRowExtent,
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _row(context, visible[i], current),
                  childCount: visible.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tools(BuildContext context) {
    final current = _book.chapterIndex;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(children: [
        TextField(
          controller: _filter,
          decoration: InputDecoration(
            hintText: 'Search chapters',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.clear),
                    onPressed: _clearQuery),
            border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(16))),
          ),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        const SizedBox(height: 8),
        Row(children: [
          IconButton(
            tooltip: 'Previous chapter',
            icon: const Icon(Icons.skip_previous),
            onPressed: current > 0 ? () => widget.onOpen(current - 1) : null,
          ),
          // Always one row: a Wrap dropped "Current" under "Go to…" on phones
          // once the arrows took their share. Equal halves, labels shrink
          // rather than wrap or clip on very narrow windows.
          Expanded(
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: _goTo,
                    icon: const Icon(Icons.pin_outlined),
                    label: const FittedBox(
                        fit: BoxFit.scaleDown, child: Text('Go to…'))),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => scrollToChapter(current),
                    icon: const Icon(Icons.my_location),
                    label: const FittedBox(
                        fit: BoxFit.scaleDown, child: Text('Current'))),
              ),
            ]),
          ),
          IconButton(
            tooltip: 'Next chapter',
            icon: const Icon(Icons.skip_next),
            onPressed: current + 1 < _book.chapters.length
                ? () => widget.onOpen(current + 1)
                : null,
          ),
        ]),
      ]),
    );
  }

  Widget _row(BuildContext context, int index, int current) {
    final theme = Theme.of(context);
    final chapter = _book.chapters[index];
    final dim = chapter.skippable;
    final status = widget.statusOf(index);
    final playing = widget.isPlaying(index);
    final read = widget.markRead && index < current && status == null;
    return ListTile(
      leading: SizedBox(
        width: 40,
        child: Text('${chapter.number ?? index + 1}',
            textAlign: TextAlign.end,
            style: theme.textTheme.labelLarge
                ?.copyWith(color: dim ? theme.disabledColor : null)),
      ),
      title: Text(chapter.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: dim ? TextStyle(color: theme.disabledColor) : null),
      subtitle: _subtitle(chapter, status, dim: dim, read: read),
      selected: index == current,
      trailing: Icon(playing
          ? Icons.volume_up
          : status != null
              ? Icons.bookmark
              : read
                  ? Icons.check_circle_outline
                  : Icons.play_circle_outline),
      onTap: () => widget.onOpen(index),
    );
  }

  /// "p. 12 · Bookmarked · 35% heard": the page (PDFs) leads, then the
  /// listening state, or why a row is dimmed or ticked.
  Widget? _subtitle(ChapterRef chapter, String? status,
      {required bool dim, required bool read}) {
    final state = status ??
        (dim ? 'Skipped when reading on' : read ? 'Read' : null);
    final page = chapter.page;
    if (page == null && state == null) return null;
    return Text([if (page != null) 'p. $page', ?state].join(' · '));
  }

  Widget _noMatches(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      child: Center(
        child: Text('No chapters match your search.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}
