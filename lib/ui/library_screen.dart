import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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
import 'onboarding_screen.dart';
import 'photo_import_screen.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'voice_card.dart';
import 'voice_lab_screen.dart';
import 'widgets/add_sheet.dart';
import 'widgets/app_nav.dart';
import 'widgets/book_cover.dart';
import 'widgets/filter_sort_sheet.dart';
import 'widgets/kind_chip.dart';
import 'widgets/kind_marker.dart';

/// Home: what to continue, then your web novels and books, most recent first.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

/// Local stand-ins until the model lands Book.favourite/deletedAt (plus
/// Library.moveToTrash): in-memory favourite ids, and ids hidden during the
/// Trash Undo window. Trash deletes only after the SnackBar closes without
/// Undo, so nothing is ever destroyed before the user can take it back.
final _favouriteIds = <String>{};
final _favouritesTick = ValueNotifier<int>(0);
final _pendingTrashIds = <String>{};
final _trashTick = ValueNotifier<int>(0);

/// Whether [book] is starred. Reads Book.favourite once that field lands;
/// until then this in-memory set (lost on restart).
bool isFavourite(Book book) => _favouriteIds.contains(book.id);

/// Flip the star. Becomes `book.favourite = !book.favourite; library.save()`
/// once the model field lands.
void toggleFavourite(Book book) {
  if (!_favouriteIds.remove(book.id)) _favouriteIds.add(book.id);
  _favouritesTick.value++;
}

/// Hide [books] immediately, delete them only if the Undo window lapses.
/// Becomes Library.moveToTrash + restore once that helper lands.
Future<void> trashBooks(BuildContext context, List<Book> books) async {
  if (books.isEmpty) return;
  final s = AppServices.instance;
  if (s.reader.book != null &&
      books.any((b) => b.id == s.reader.book!.id)) {
    await s.reader.close();
  }
  final ids = {for (final b in books) b.id};
  _pendingTrashIds.addAll(ids);
  _trashTick.value++;
  if (!context.mounted) {
    await _deleteTrash(ids);
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final reason = await messenger
      .showSnackBar(
        SnackBar(
          content: Text(books.length == 1
              ? 'Moved "${books.first.title}" to Trash'
              : 'Moved ${books.length} books to Trash'),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(label: 'Undo', onPressed: () {}),
        ),
      )
      .closed;
  if (reason == SnackBarClosedReason.action) {
    _pendingTrashIds.removeAll(ids);
    _trashTick.value++;
  } else {
    await _deleteTrash(ids);
  }
}

Future<void> _deleteTrash(Set<String> ids) async {
  final s = AppServices.instance;
  _pendingTrashIds.removeAll(ids);
  for (final id in ids) {
    final book = s.library.byId(id);
    if (book != null) await s.library.remove(book);
  }
  _trashTick.value++;
}

class _LibraryScreenState extends State<LibraryScreen> {
  /// Shelf filter: a kind name, 'telugu' for Telugu-language books, or
  /// null for everything.
  String? _kind;

  /// Reading-status filter: 'listening', 'to-listen', 'finished', 'all' or
  /// 'favourites'.
  String _status = 'all';

  /// In-memory title search.
  String _query = '';
  final _searchController = TextEditingController();

  bool _grid = false;

  /// FAB is extended while still, icon-only while scrolling down.
  bool _fabExtended = true;

  /// Multi-select (grid long-press): book ids.
  final Set<String> _selected = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final selecting = _selected.isNotEmpty;
    return AppNav(
      selectedIndex: 0,
      appBar: selecting
          ? AppBar(
              leading: IconButton(
                tooltip: 'Clear selection',
                icon: const Icon(Icons.close),
                onPressed: () => setState(_selected.clear),
              ),
              title: Text('${_selected.length} selected'),
              actions: [
                IconButton(
                  tooltip: 'Favourite',
                  icon: const Icon(Icons.favorite_border),
                  onPressed: () {
                    final books = [
                      for (final b in s.library.books)
                        if (_selected.contains(b.id)) b,
                    ];
                    // Star all unless all are already starred.
                    final allFav =
                        books.isNotEmpty && books.every(isFavourite);
                    for (final b in books) {
                      if (isFavourite(b) == allFav) toggleFavourite(b);
                    }
                    setState(_selected.clear);
                  },
                ),
                IconButton(
                  tooltip: 'Move to Trash',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    final books = [
                      for (final b in s.library.books)
                        if (_selected.contains(b.id)) b,
                    ];
                    setState(_selected.clear);
                    trashBooks(context, books);
                  },
                ),
              ],
            )
          : AppBar(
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
      floatingActionButton: ListenableBuilder(
        listenable: s.reader,
        builder: (context, _) {
          // Scaffold already lifts the FAB above the nav bar + mini-player,
          // so only the breathing-room token is added here (see ShelfInsets).
          return Padding(
            padding: EdgeInsets.only(bottom: ShelfInsets.breathingRoom),
            child: _fabExtended
                ? FloatingActionButton.extended(
                    onPressed: () => showAddSheet(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Add'),
                  )
                : FloatingActionButton(
                    tooltip: 'Add',
                    onPressed: () => showAddSheet(context),
                    child: const Icon(Icons.add),
                  ),
          );
        },
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          final extended = n.direction != ScrollDirection.reverse;
          if (extended != _fabExtended) {
            setState(() => _fabExtended = extended);
          }
          return false;
        },
        child: ListenableBuilder(
          listenable: Listenable.merge(
              [s.library, s.reader, s.settings, _favouritesTick, _trashTick]),
          builder: (context, _) {
            final books = s.library.books;
            final sort = s.settings.shelfSort;
            final shelf = [
              for (final b in books)
                if (!_pendingTrashIds.contains(b.id)) b,
            ];
            final visible = _filterSort(shelf, sort);
            final hasMini = s.reader.book != null;
            final bottomPad = ShelfInsets.bottom(
              miniPlayer: hasMini,
              fab: true,
              systemBottom: MediaQuery.of(context).padding.bottom,
            );
            return Column(
              children: [
                if (books.isNotEmpty) ...[
                  _ShelfToolbar(
                    searchController: _searchController,
                    onQuery: (q) => setState(() => _query = q),
                    onFilterSort: () => showFilterSortSheet(
                      context: context,
                      kind: _kind,
                      onKindChanged: (k) => setState(() => _kind = k),
                      sort: sort,
                      onSortChanged: (v) =>
                          AppServices.instance.settings.update(shelfSort: v),
                    ),
                    grid: _grid,
                    onToggleView: () => setState(() => _grid = !_grid),
                  ),
                  _StatusChips(
                    status: _status,
                    onStatus: (v) => setState(() => _status = v),
                  ),
                ],
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding:
                            EdgeInsets.fromLTRB(16, 0, 16, _grid ? 0 : bottomPad),
                        sliver: SliverList.list(children: [
                          VoiceCard(voice: s.voice),
                          if (books.isNotEmpty) const BackgroundPlayCard(),
                          if (books.isEmpty)
                            // First run shows the 3-step onboarding; afterwards the
                            // regular empty shelf stays (also for users who skipped
                            // without adding anything).
                            s.settings.onboarded
                                ? const _EmptyLibrary()
                                : const OnboardingScreen()
                          else if (shelf.isEmpty)
                            const _NothingHere()
                          else ...[
                            _continueSection(shelf),
                            if (!_grid) ...[
                              _SectionLabel(
                                  'Your library · ${visible.length}'),
                              if (visible.isEmpty)
                                const _NothingHere()
                              else
                                for (final book in visible)
                                  _BookTile(
                                    book: book,
                                    selected:
                                        _selected.contains(book.id),
                                    onTap: () {
                                      if (selecting) {
                                        setState(() {
                                          if (!_selected.remove(book.id)) {
                                            _selected.add(book.id);
                                          }
                                        });
                                      } else {
                                        _openBook(context, book);
                                      }
                                    },
                                    onLongPress: () => setState(
                                        () => _selected.add(book.id)),
                                  ),
                            ],
                          ],
                        ]),
                      ),
                      if (books.isNotEmpty &&
                          shelf.isNotEmpty &&
                          _grid)
                        SliverPadding(
                          padding:
                              EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
                          sliver: visible.isEmpty
                              ? const SliverToBoxAdapter(
                                  child: _NothingHere())
                              : SliverGrid(
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 0.6,
                                  ),
                                  delegate: SliverChildBuilderDelegate(
                                    (c, i) => _GridTile(
                                      book: visible[i],
                                      selected: _selected
                                          .contains(visible[i].id),
                                      onTap: () {
                                        final book = visible[i];
                                        if (selecting) {
                                          setState(() {
                                            if (!_selected
                                                .remove(book.id)) {
                                              _selected.add(book.id);
                                            }
                                          });
                                        } else {
                                          _openBook(context, book);
                                        }
                                      },
                                      onLongPress: () => setState(() =>
                                          _selected.add(visible[i].id)),
                                    ),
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
      ),
    );
  }

  /// Applies status + kind/Telugu + title-search filters, then the persisted
  /// shelf sort. Recent keeps library order (updatedAt desc).
  List<Book> _filterSort(List<Book> shelf, String sort) {
    Iterable<Book> v = shelf.where((b) {
      switch (_status) {
        case 'listening':
          return _shelfStatus(b) == 'listening';
        case 'to-listen':
          return _shelfStatus(b) == 'to-listen';
        case 'finished':
          return _shelfStatus(b) == 'finished';
        case 'favourites':
          return isFavourite(b);
        default:
          return true;
      }
    });
    v = switch (_kind) {
      null => v,
      'telugu' => v.where((b) => b.telugu),
      _ => v.where((b) => b.kind.name == _kind),
    };
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      v = v.where((b) => b.title.toLowerCase().contains(q));
    }
    final out = v.toList();
    switch (sort) {
      case 'title':
        out.sort((a, b) =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case 'progress':
        // Unknown length (web, still growing) sorts last.
        out.sort((a, b) =>
            (_bookProgress(b) ?? -1).compareTo(_bookProgress(a) ?? -1));
      default:
        break;
    }
    return out;
  }

  /// Hero when nothing is active; otherwise a carousel of in-progress books.
  Widget _continueSection(List<Book> shelf) {
    final active = AppServices.instance.reader.book;
    if (active == null) {
      return _ContinueCard(book: shelf.first);
    }
    final inProgress =
        shelf.where((b) => _shelfStatus(b) == 'listening').take(5).toList();
    final carousel = inProgress.isNotEmpty
        ? inProgress
        : [
            if (AppServices.instance.library.byId(active.id) != null) active,
          ];
    if (carousel.isEmpty) return _ContinueCard(book: shelf.first);
    return _ContinueCarousel(books: carousel);
  }
}

/// Single-select status chips: Listening / To listen / Finished / All
/// (+ Favourites). Combines with the kind/Telugu filter, not against it.
class _StatusChips extends StatelessWidget {
  final String status;
  final ValueChanged<String> onStatus;

  const _StatusChips({required this.status, required this.onStatus});

  @override
  Widget build(BuildContext context) {
    const options = [
      ('listening', 'Listening'),
      ('to-listen', 'To listen'),
      ('finished', 'Finished'),
      ('all', 'All'),
      ('favourites', 'Favourites'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          for (final (value, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(label),
                selected: status == value,
                showCheckmark: false,
                onSelected: (_) => onStatus(value),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fixed toolbar: title search on the left, one "Filter & sort" icon button
/// (tooltip, opens the sheet) and the grid/list toggle. It never scrolls
/// away with the shelf.
class _ShelfToolbar extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onQuery;
  final VoidCallback onFilterSort;
  final bool grid;
  final VoidCallback onToggleView;

  const _ShelfToolbar({
    required this.searchController,
    required this.onQuery,
    required this.onFilterSort,
    required this.grid,
    required this.onToggleView,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: searchController,
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search titles',
                border: OutlineInputBorder(
                  borderRadius:
                      BorderRadius.all(Radius.circular(AppRadius.field)),
                ),
                contentPadding: EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Filter & sort',
            icon: const Icon(Icons.filter_list),
            onPressed: onFilterSort,
          ),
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
        child: Text('Nothing matches these filters.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

/// Grid tile: cover art with no overlay menu, then a caption strip below
/// (progress + kebab). Long-press enters multi-select.
class _GridTile extends StatelessWidget {
  final Book book;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _GridTile({
    required this.book,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = _bookProgress(book);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        side: selected
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: LayoutBuilder(
          builder: (c, constraints) {
            final w = constraints.maxWidth;
            final file = AppServices.instance.library.coverFile(book);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      BookCover(
                          title: book.title,
                          kind: book.kind.name,
                          width: w,
                          radius: 0,
                          coverFile: file),
                      // Title bar: always on unless titles are hidden in
                      // Settings. It carries the name when a first-page cover
                      // is used (the page art has no clean title of its own).
                      if (AppServices.instance.settings.coverTitles)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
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
                                Icon(KindMarker.iconFor(book.kind.name),
                                    size: 16,
                                    color: Colors.white
                                        .withValues(alpha: 0.85)),
                              ],
                            ),
                          ),
                        ),
                      if (selected)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Icon(Icons.check_circle,
                              color: scheme.primary),
                        ),
                      if (isFavourite(book))
                        const Positioned(
                          top: 8,
                          right: 8,
                          child: Icon(Icons.favorite,
                              size: 20, color: Colors.white),
                        ),
                    ],
                  ),
                ),
                // Caption strip below the art: progress + kebab, never an
                // overlay menu on the art itself.
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 0, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: progress == null
                            ? const SizedBox(height: 3)
                            : SizedBox(
                                height: 3,
                                child: LinearProgressIndicator(
                                  value: progress,
                                  backgroundColor: scheme.outlineVariant,
                                ),
                              ),
                      ),
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: PopupMenuButton<String>(
                          iconSize: 20,
                          padding: EdgeInsets.zero,
                          tooltip: 'Book options',
                          onSelected: (action) =>
                              handleBookAction(context, book, action),
                          itemBuilder: (_) => bookMenuItems(book),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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

/// Reading status derived from position only (no model fields): a finished
/// book is at 1.0, a started one is being listened to, the rest wait.
String _shelfStatus(Book book) {
  final p = _bookProgress(book);
  if (p != null && p == 1.0) return 'finished';
  final started = book.chapterIndex > 0 ||
      book.sentenceIndex > 0 ||
      book.marks.isNotEmpty ||
      (p != null && p > 0);
  if (started) return 'listening';
  return 'to-listen';
}

/// Generic chapter titles ("Chapter 3", "Ch 12", bare numbers): matched so
/// they can be replaced by the position label instead of shown next to it.
final _genericChapterTitle = RegExp(
    r'^(chapter|ch\.?|episode|ep\.?|part|prologue|epilogue|vol(ume)?\.?)\b|^\d+[.:]',
    caseSensitive: false);

bool _isGenericTitle(String title) =>
    title.trim().isEmpty ||
    _genericChapterTitle.hasMatch(title.trim());

/// 'Part X of Y' (index+1 of count), 'N parts' for photo books, or
/// 'ongoing' for web books whose total is still unknown.
String _positionLabel(Book book) {
  final n = book.chapters.length;
  if (book.kind == BookKind.photos) {
    return '$n ${n == 1 ? 'part' : 'parts'}';
  }
  if (book.kind == BookKind.web && !Library.isSplitPage(book)) {
    return 'ongoing';
  }
  if (n == 0) return 'ongoing';
  return 'Part ${book.chapterIndex + 1} of $n';
}

/// Where you are: the real chapter title when it says something, otherwise
/// the position label. Never two "Chapter" labels together.
String _whereLabel(Book book) {
  final ch = book.currentChapter;
  if (ch != null && !_isGenericTitle(ch.title)) return ch.title;
  return _positionLabel(book);
}

/// Row meta line: KIND · N chapters · Part X of Y (photos: 'N parts';
/// web with unknown total: 'ongoing').
String _metaLine(Book book) {
  final n = book.chapters.length;
  final kind = kindLabel(book.kind.name).toUpperCase();
  if (book.kind == BookKind.photos) {
    return '$kind · $n ${n == 1 ? 'part' : 'parts'}';
  }
  final count = '$n ${n == 1 ? 'chapter' : 'chapters'}';
  return '$kind · $count · ${_positionLabel(book)}';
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

/// The most recent book, big, with a way straight back into it. Shown only
/// when nothing is active; while something plays, the carousel below takes
/// over so the hero never duplicates the mini-player.
class _ContinueCard extends StatelessWidget {
  final Book book;

  const _ContinueCard({required this.book});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final colors = coverColors(book.title);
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
                        _whereLabel(book),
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

/// While something is active: a horizontal carousel (max 5) of in-progress
/// books with mini Continue cards (cover, title, position, Resume).
class _ContinueCarousel extends StatelessWidget {
  final List<Book> books;

  const _ContinueCarousel({required this.books});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel('Continue · ${books.length}'),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: books.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (c, i) => _MiniContinueCard(book: books[i]),
          ),
        ),
      ],
    );
  }
}

class _MiniContinueCard extends StatelessWidget {
  final Book book;

  const _MiniContinueCard({required this.book});

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    return SizedBox(
      width: 264,
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: () => _openBook(context, book),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                BookCover(
                    title: book.title,
                    kind: book.kind.name,
                    width: 56,
                    showTitle: false,
                    coverFile: s.library.coverFile(book)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(_positionLabel(book),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: () => openReader(context, book),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Resume'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(48, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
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
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _BookTile({
    required this.book,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playing = s.reader.book?.id == book.id && s.reader.isRunning;
    final progress = _bookProgress(book);
    return Card(
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: BorderSide(color: scheme.primary, width: 2),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 0, 12),
              child: Row(
                children: [
                  if (selected)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child:
                          Icon(Icons.check_circle, color: scheme.primary),
                    ),
                  BookCover(
                      title: book.title,
                      kind: book.kind.name,
                      width: 56,
                      showTitle: false,
                      coverFile: s.library.coverFile(book)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          _metaLine(book),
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
                          if (isFavourite(book)) ...[
                            Icon(Icons.favorite,
                                size: 16, color: scheme.primary),
                            const SizedBox(width: 6),
                          ],
                          KindMarker(book.kind.name),
                        ]),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      onSelected: (action) =>
                          handleBookAction(context, book, action),
                      itemBuilder: (_) => bookMenuItems(book),
                    ),
                  ),
                ],
              ),
            ),
            // 3 dp progress bar along the row's bottom edge.
            if (progress != null)
              SizedBox(
                height: 3,
                child: LinearProgressIndicator(
                    value: progress, minHeight: 3),
              ),
          ],
        ),
      ),
    );
  }
}

/// Per-book options: favourite, rename, drop a custom cover, trash. Shared
/// by the list tile, the grid caption strip and the book index screen's
/// overflow menu (same signature as before, so existing call sites hold).
List<PopupMenuEntry<String>> bookMenuItems(Book book) => [
      PopupMenuItem(
          value: 'favourite',
          child:
              Text(isFavourite(book) ? 'Remove from Favourites' : 'Favourite')),
      const PopupMenuItem(value: 'rename', child: Text('Rename')),
      if (AppServices.instance.library.coverFile(book) != null)
        const PopupMenuItem(
            value: 'cover-generated', child: Text('Use generated cover')),
      const PopupMenuItem(value: 'trash', child: Text('Move to Trash')),
    ];

Future<void> handleBookAction(
    BuildContext context, Book book, String action) async {
  final s = AppServices.instance;
  if (action == 'favourite') {
    toggleFavourite(book);
  } else if (action == 'rename') {
    final name = await askBookName(context, book.title);
    if (name != null && name.trim().isNotEmpty) {
      book.title = name.trim();
      await s.library.save();
    }
  } else if (action == 'cover-generated') {
    await s.library.clearCover(book);
  } else if (action == 'trash') {
    await trashBooks(context, [book]);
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
