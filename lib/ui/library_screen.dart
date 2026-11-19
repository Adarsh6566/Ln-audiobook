import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../books/epub.dart';
import '../books/importer.dart';
import '../library/library.dart';
import '../reader/reader_controller.dart';
import '../services/app_services.dart';
import 'add_link_screen.dart';
import 'background_play_card.dart';
import 'book_index_screen.dart';
import 'chapter_status.dart';
import 'find_book_screen.dart';
import 'photo_import_screen.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'voice_card.dart';
import 'voice_lab_screen.dart';
import 'widgets/book_cover.dart';
import 'widgets/kind_chip.dart';
import 'widgets/mini_player.dart';

/// Home: what to continue, then your web novels and books, most recent first.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  /// Kind filter, or null for everything. Telugu gets its own chip once
  /// Book carries a language flag (open question; needs a model change).
  String? _kind;
  bool _grid = false;

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddMenu(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      bottomNavigationBar: const MiniPlayer(),
      body: ListenableBuilder(
        listenable: Listenable.merge([s.library, s.reader]),
        builder: (context, _) {
          final books = s.library.books;
          final visible = _kind == null
              ? books
              : books.where((b) => b.kind.name == _kind).toList();
          return Column(
            children: [
              if (books.isNotEmpty)
                _ShelfToolbar(
                  filter: _kind,
                  onFilter: () => _showFilterSheet(context),
                  grid: _grid,
                  onToggleView: () => setState(() => _grid = !_grid),
                ),
              Expanded(
                child: CustomScrollView(
                  slivers: [
              SliverAppBar(
                pinned: true,
                title: const Text('Audiobook'),
                actions: [
                  IconButton(
                    tooltip: 'Voice Lab',
                    icon: const Icon(Icons.graphic_eq),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const VoiceLabScreen())),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SettingsScreen())),
                  ),
                ],
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, _grid ? 0 : 104),
                sliver: SliverList.list(children: [
                  VoiceCard(voice: s.voice),
                  if (books.isNotEmpty) const BackgroundPlayCard(),
                  if (books.isEmpty)
                    const _EmptyLibrary()
                  else ...[
                    _ContinueCard(book: books.first),
                    if (!_grid) ...[
                      _SectionLabel('Your library · ${visible.length}'),
                      if (visible.isEmpty)
                        const _NothingHere()
                      else
                        for (final book in visible) _BookTile(book: book),
                    ],
                  ],
                ]),
              ),
              if (_grid && books.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
                  sliver: visible.isEmpty
                      ? const SliverToBoxAdapter(child: _NothingHere())
                      : SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: 0.667,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (c, i) => _GridTile(book: visible[i]),
                            childCount: visible.length,
                          ),
                        ),
                ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showFilterSheet(BuildContext context) {
    const kinds = ['web', 'epub', 'pdf', 'photos'];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child:
                  Text('Show', style: Theme.of(context).textTheme.titleLarge),
            ),
            RadioListTile<String?>(
              title: const Text('All books'),
              value: null,
              groupValue: _kind,
              onChanged: (v) {
                setState(() => _kind = v);
                Navigator.pop(c);
              },
            ),
            for (final k in kinds)
              RadioListTile<String?>(
                title: Text(kindLabel(k)),
                secondary: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                      color: kindColor(k), shape: BoxShape.circle),
                ),
                value: k,
                groupValue: _kind,
                onChanged: (v) {
                  setState(() => _kind = v);
                  Navigator.pop(c);
                },
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// Fixed toolbar under the app bar: filter on the left, view toggle on
/// the right. It never scrolls away with the shelf.
class _ShelfToolbar extends StatelessWidget {
  final String? filter;
  final VoidCallback onFilter;
  final bool grid;
  final VoidCallback onToggleView;

  const _ShelfToolbar({
    required this.filter,
    required this.onFilter,
    required this.grid,
    required this.onToggleView,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: onFilter,
            icon: const Icon(Icons.filter_list),
            label:
                Text(filter == null ? 'All books' : kindLabel(filter!)),
          ),
          const Spacer(),
          IconButton(
            tooltip: grid ? 'List view' : 'Grid view',
            icon: Icon(grid ? Icons.view_list : Icons.grid_view),
            onPressed: onToggleView,
          ),
        ],
      ),
    );
  }
}

class _NothingHere extends StatelessWidget {
  const _NothingHere();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Text('No books of this kind yet.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  final Book book;

  const _GridTile({required this.book});

  static IconData _kindIcon(String kind) {
    switch (kind) {
      case 'web':
        return Icons.language;
      case 'epub':
        return Icons.menu_book_outlined;
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'photos':
        return Icons.photo_outlined;
      default:
        return Icons.book_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _bookProgress(book);
    // Sharp square tile: square art, title riding on an 80% black bar
    // overlapping the bottom, progress as a thin line on the bottom edge.
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(),
      child: InkWell(
        onTap: () => _openBook(context, book),
        child: LayoutBuilder(
          builder: (c, constraints) {
            final w = constraints.maxWidth;
            final file = AppServices.instance.library.coverFile(book);
            // Paperback 2:3 tile; the title bar overlaps the art.
            return SizedBox(
              width: w,
              height: w * 1.5,
              child: Stack(
                children: [
                  BookCover(
                      title: book.title,
                      kind: book.kind.name,
                      width: w,
                      radius: 0,
                      coverFile: file),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        shape: BoxShape.circle,
                      ),
                      child: PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert,
                            size: 20, color: Colors.white),
                        tooltip: 'Book options',
                        padding: EdgeInsets.zero,
                        onSelected: (action) =>
                            handleBookAction(context, book, action),
                        itemBuilder: (_) => bookMenuItems(book),
                      ),
                    ),
                  ),
                  // Real covers carry their own titles; generated art gets
                  // the overlay bar.
                  if (file == null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: progress == null ? 0 : 3,
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(book.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    height: 1.2)),
                          ),
                          const SizedBox(width: 6),
                          Icon(_kindIcon(book.kind.name),
                              size: 16,
                              color:
                                  Colors.white.withValues(alpha: 0.85)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      height: 3,
                      child: progress == null
                          ? const SizedBox.shrink()
                          : LinearProgressIndicator(
                              value: progress,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.25),
                              valueColor:
                                  const AlwaysStoppedAnimation<Color>(
                                      Color(0xFF1E40AF)),
                            ),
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
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 6),
      child: Text(text.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
              letterSpacing: 1.4,
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700)),
    );
  }
}

void _showAddMenu(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AddOption(
              icon: Icons.search,
              title: 'Find a book',
              subtitle: 'Search free libraries and story sites by name',
              onTap: () {
                Navigator.pop(sheet);
                openFindBook(context);
              },
            ),
            _AddOption(
              icon: Icons.add_link,
              title: 'Web link',
              subtitle: 'A web novel chapter or article',
              onTap: () {
                Navigator.pop(sheet);
                openAddLink(context);
              },
            ),
            _AddOption(
              icon: Icons.menu_book,
              title: 'PDF or EPUB file',
              subtitle: 'Chapters are listed so you can pick one',
              onTap: () {
                Navigator.pop(sheet);
                importFile(context);
              },
            ),
            _AddOption(
              icon: Icons.document_scanner_outlined,
              title: 'Photos of pages',
              subtitle: 'Take or choose photos of a printed book',
              onTap: () {
                Navigator.pop(sheet);
                openPhotoImport(context);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _AddOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddOption(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: Icon(icon),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}

/// Pick a PDF/EPUB, read it into chapters, then show its chapter list.
Future<void> importFile(BuildContext context) async {
  final picked = await FilePicker.pickFile(
      type: FileType.custom, allowedExtensions: const ['pdf', 'epub']);
  if (picked == null || !context.mounted) return;
  final progress = ValueNotifier('Reading "${picked.name}"…');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 20),
        Expanded(
          child: ValueListenableBuilder(
              valueListenable: progress, builder: (_, text, _) => Text(text)),
        ),
      ]),
    ),
  );
  try {
    final bytes = await picked.readAsBytes();
    progress.value = 'Finding the chapters…';
    final book = await importBook(
        AppServices.instance.library, picked.name, bytes,
        onStatus: (s) => progress.value = s);
    // EPUBs usually ship cover art: use it instead of a generated one.
    if (kindOf(picked.name) == BookKind.epub) {
      progress.value = 'Painting the cover…';
      final art = findEpubCover(bytes);
      if (art != null) {
        await AppServices.instance.library.saveCoverBytes(book, art);
      }
    }
    if (!context.mounted) return;
    Navigator.pop(context); // progress dialog
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));
  } catch (e) {
    if (!context.mounted) return;
    Navigator.pop(context);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text("Couldn't import this file"),
        content: Text('$e'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
        ],
      ),
    );
  }
}

Future<void> openFindBook(BuildContext context) => Navigator.push(
    context, MaterialPageRoute(builder: (_) => const FindBookScreen()));

Future<void> openPhotoImport(BuildContext context) => Navigator.push(
    context, MaterialPageRoute(builder: (_) => const PhotoImportScreen()));

Future<void> openAddLink(BuildContext context, {Uri? url}) {
  return Navigator.push(context,
      MaterialPageRoute(builder: (_) => AddLinkScreen(initialUrl: url)));
}

Future<void> openReader(BuildContext context, Book book) async {
  final reader = AppServices.instance.reader;
  if (reader.book?.id != book.id || reader.status == ReaderStatus.idle) {
    if (!await confirmSwitch(context, book.title)) return;
    await reader.open(book);
  }
  if (!context.mounted) return;
  await Navigator.push(
      context, MaterialPageRoute(builder: (_) => const ReaderScreen()));
}

/// What tapping a book does: web novels open the reader, books with a
/// chapter list open that list.
Future<void> _openBook(BuildContext context, Book book) =>
    book.kind == BookKind.web && !Library.isSplitPage(book)
        ? openReader(context, book)
        : Navigator.push(context,
            MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));

/// How far through the book you are (0..1), or null when the book has no
/// known length: a web novel is fetched chapter by chapter as you go.
double? _bookProgress(Book book) {
  if (book.kind == BookKind.web && !Library.isSplitPage(book)) return null;
  final n = book.chapters.length;
  if (n == 0) return null;
  final total = book.marks[book.chapterIndex]?.total ?? 0;
  final inChapter = total > 0 ? (book.sentenceIndex / total).clamp(0.0, 1.0) : 0.0;
  return ((book.chapterIndex + inChapter) / n).clamp(0.0, 1.0);
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 8),
      child: Column(
        children: [
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [scheme.primaryContainer, scheme.tertiaryContainer]),
            ),
            child: Icon(Icons.headphones_rounded,
                size: 56, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(height: 24),
          Text('Your shelf is empty', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            Platform.isAndroid
                ? 'Open a web novel chapter in Chrome and tap Share → Audiobook, '
                    'or add a link or a book yourself.'
                : 'Paste a web novel chapter\'s address, or pick a PDF or '
                    'EPUB file.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text('Listens in English and తెలుగు',
              style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.primary, fontWeight: FontWeight.w600)),
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () => openFindBook(context),
                icon: const Icon(Icons.search),
                label: const Text('Find a book'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => openAddLink(context),
                icon: const Icon(Icons.add_link),
                label: const Text('Add web link'),
              ),
              OutlinedButton.icon(
                onPressed: () => importFile(context),
                icon: const Icon(Icons.menu_book),
                label: const Text('Import PDF or EPUB'),
              ),
              OutlinedButton.icon(
                onPressed: () => openPhotoImport(context),
                icon: const Icon(Icons.document_scanner_outlined),
                label: const Text('Photos of pages'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The most recent book, big, with a way straight back into it.
class _ContinueCard extends StatelessWidget {
  final Book book;

  const _ContinueCard({required this.book});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final colors = coverColors(book.title);
    final chapter = book.currentChapter;
    final progress = _bookProgress(book);
    final playing = s.reader.book?.id == book.id && s.reader.isRunning;
    const onColor = Colors.white;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.first, Color.lerp(colors.first, colors.last, 0.75)!]),
        boxShadow: [
          BoxShadow(
              color: colors.first.withValues(alpha: 0.3),
              blurRadius: 20,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () => _openBook(context, book),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                BookCover(
                    title: book.title,
                    kind: book.kind.name,
                    width: 72,
                    coverFile: s.library.coverFile(book)),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(playing ? 'NOW PLAYING' : 'CONTINUE LISTENING',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: onColor.withValues(alpha: 0.8),
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: display(const TextStyle(color: onColor),
                              size: 20, height: 1.2)),
                      const SizedBox(height: 4),
                      Text(
                        'Chapter ${book.chapterIndex + 1}'
                        '${chapter == null ? '' : ' · ${chapter.title}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: onColor.withValues(alpha: 0.85)),
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: progress,
                            backgroundColor: onColor.withValues(alpha: 0.25),
                            valueColor: const AlwaysStoppedAnimation(onColor),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                  child: Icon(playing ? Icons.graphic_eq : Icons.play_arrow_rounded,
                      size: 32, color: colors.first),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  final Book book;

  const _BookTile({required this.book});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playing = s.reader.book?.id == book.id && s.reader.isRunning;
    final chapter = book.currentChapter;
    final progress = _bookProgress(book);
    return Card(
      child: InkWell(
        onTap: () => _openBook(context, book),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              BookCover(
                  title: book.title,
                  kind: book.kind.name,
                  width: 52,
                  coverFile: s.library.coverFile(book)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      'Chapter ${book.chapterIndex + 1}'
                      '${chapter == null ? '' : ' · ${chapter.title}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      if (playing) ...[
                        Icon(Icons.graphic_eq,
                            size: 16, color: scheme.primary),
                        const SizedBox(width: 6),
                      ],
                      KindChip(book.kind.name),
                    ]),
                    if (progress != null) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                          value: progress, minHeight: 4),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (action) =>
                    handleBookAction(context, book, action),
                itemBuilder: (_) => bookMenuItems(book),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Per-book options: rename, drop a custom cover, remove. Shared by the
/// list tile and the grid tile's top-corner menu.
List<PopupMenuEntry<String>> bookMenuItems(Book book) => [
      const PopupMenuItem(value: 'rename', child: Text('Rename')),
      if (AppServices.instance.library.coverFile(book) != null)
        const PopupMenuItem(
            value: 'cover-generated', child: Text('Use generated cover')),
      const PopupMenuItem(value: 'delete', child: Text('Remove')),
    ];

Future<void> handleBookAction(
    BuildContext context, Book book, String action) async {
  final s = AppServices.instance;
  if (action == 'rename') {
    final name = await askBookName(context, book.title);
    if (name != null && name.trim().isNotEmpty) {
      book.title = name.trim();
      await s.library.save();
    }
  } else if (action == 'cover-generated') {
    await s.library.clearCover(book);
  } else if (action == 'delete' && context.mounted) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove “${book.title}”?'),
        content: const Text('Its saved chapters and audio are deleted. You '
            'can add it again from any chapter link.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) {
      if (s.reader.book?.id == book.id) await s.reader.close();
      await s.library.remove(book);
    }
  }
}

Future<String?> askBookName(BuildContext context, String current) {
  final controller = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Rename'),
      content: TextField(controller: controller, autofocus: true),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('Save')),
      ],
    ),
  );
}
