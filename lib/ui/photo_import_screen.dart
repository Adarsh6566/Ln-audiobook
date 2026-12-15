import 'dart:io';

import 'package:flutter/material.dart';

import '../ai/ai_types.dart';
import 'package:image_picker/image_picker.dart';

import '../books/imported_book.dart';
import '../books/ocr_text.dart';
import '../books/page_reader.dart';
import '../books/photo_book.dart';
import '../library/library.dart';
import '../services/app_services.dart';
import 'book_index_screen.dart';
import 'ai_providers_screen.dart';

/// Photos are scaled down to this long side: plenty for print, and keeps
/// each well under the AI's 5 MB limit.
const _maxSide = 2400.0;
const _quality = 88;

/// What one Claude (Opus) page read costs, roughly, in US dollars. Shown as a live
/// "N pages, about $X-$Y" estimate next to the engine choice.
const _costLowPerPage = 0.02;
const _costHighPerPage = 0.03;

enum _Engine { device, ai }

/// The visible stages of the photo flow: capture on the import screen,
/// order the pages, read them, check the text, then save the book.
const _stages = ['Capture', 'Order', 'Read', 'Review', 'Save'];

/// Moves an item within a list for drag-reorder. The platform's
/// onReorderItem callback already adjusts for the removed item, so no
/// index arithmetic belongs here: a stale `- 1` adjustment (from the old
/// onReorder API) would silently corrupt the page order (issue #12).
void movePhoto<T>(List<T> list, int from, int to) {
  list.insert(to, list.removeAt(from));
}

/// Collect photos of book pages (camera or gallery), put them in order,
/// read their text, then check it before it goes on the shelf.
class PhotoImportScreen extends StatefulWidget {
  /// Open the camera straight away.
  final bool startWithCamera;

  const PhotoImportScreen({super.key, this.startWithCamera = false});

  @override
  State<PhotoImportScreen> createState() => _PhotoImportScreenState();
}

class _PhotoImportScreenState extends State<PhotoImportScreen> {
  final _picker = ImagePicker();
  final _pages = <XFile>[];
  late _Engine _engine =
      OnDevicePageReader.available ? _Engine.device : _Engine.ai;

  /// "Reading page 3 of 12…" while reading, else null.
  String? _progress;
  bool _cancelled = false;

  /// Which page the reader is on (0-based) and how many pages this run has.
  /// UI-only mirrors of [_progress] driving the per-page status chips.
  int _readIndex = 0;
  int _readTotal = 0;

  bool get _canUseCamera => _picker.supportsImageSource(ImageSource.camera);

  /// 0 Capture (no photos yet), 1 Order (photos ready), 2 Read (busy).
  /// Review (3) and Save (4) are shown by the review screen below.
  int get _stage => _progress != null ? 2 : (_pages.isEmpty ? 0 : 1);

  @override
  void initState() {
    super.initState();
    _recoverLostPhotos();
    if (widget.startWithCamera && _canUseCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _takePhoto());
    }
  }

  /// Android may close the app while the camera is open (low memory); the
  /// photo taken then is handed back on the next start.
  Future<void> _recoverLostPhotos() async {
    if (!Platform.isAndroid) return;
    final lost = await _picker.retrieveLostData();
    if (lost.isEmpty || !mounted) return;
    setState(() => _pages.addAll(lost.files ?? const []));
  }

  Future<void> _takePhoto() async {
    final shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: _maxSide,
        maxHeight: _maxSide,
        imageQuality: _quality);
    if (shot == null || !mounted) return;
    setState(() => _pages.add(shot));
  }

  Future<void> _choosePhotos() async {
    final picked = await _picker.pickMultiImage(
        maxWidth: _maxSide, maxHeight: _maxSide, imageQuality: _quality);
    if (picked.isEmpty || !mounted) return;
    setState(() => _pages.addAll(picked));
  }

  Future<void> _read() async {
    final s = AppServices.instance;
    final PageReader reader = _engine == _Engine.device
        ? OnDevicePageReader()
        : AiPageReader(s.ai);
    final pages = <List<String>>[];
    setState(() {
      _cancelled = false;
      _readIndex = 0;
      _readTotal = _pages.length;
      _progress = 'Reading page 1 of ${_pages.length}…';
    });
    try {
      for (final (i, photo) in _pages.indexed) {
        if (_cancelled) break;
        setState(() {
          _readIndex = i;
          _progress = 'Reading page ${i + 1} of ${_pages.length}…';
        });
        pages.add(await reader.read(File(photo.path)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _progress = null);
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text("Couldn't read page ${pages.length + 1}"),
          content: Text('$e'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('OK')),
          ],
        ),
      );
      return;
    } finally {
      await reader.close();
    }
    if (!mounted) return;
    setState(() => _progress = null);
    if (_cancelled) return;
    final paragraphs = joinPages(pages);
    if (paragraphs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No text was found in these photos.')));
      return;
    }
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => _ReviewScreen(paragraphs: paragraphs)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = _progress != null;
    final settings = AppServices.instance.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Photos to audio')),
      body: Column(
        children: [
          _FlowSteps(current: _stage),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              if (_canUseCamera) ...[
                Expanded(
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 56)),
                    onPressed: busy ? null : _takePhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Camera'),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton.tonalIcon(
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                  onPressed: busy ? null : _choosePhotos,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Gallery'),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _pages.isEmpty
                    ? 'No photos yet'
                    : 'Pages in order: ${_pages.length} '
                        '${_pages.length == 1 ? 'page' : 'pages'}',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          Expanded(
            child: _pages.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(32, 12, 32, 32),
                    child: Center(
                      child: Text(
                        _canUseCamera
                            ? 'Photograph pages in order, one page per photo, '
                                'flat and in good light. You can drag pages '
                                'to reorder them.'
                            : 'Choose photos of pages in order, one page per '
                                'photo. You can drag pages to reorder them.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    itemCount: _pages.length,
                    buildDefaultDragHandles: !busy,
                    onReorderItem: (from, to) =>
                        setState(() => movePhoto(_pages, from, to)),
                    itemBuilder: (context, i) => Card(
                      key: ObjectKey(_pages[i]),
                      margin: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.only(left: 8, right: 4),
                        minVerticalPadding: 8,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.file(File(_pages[i].path),
                              width: 52,
                              height: 68,
                              fit: BoxFit.cover,
                              cacheWidth: 140),
                        ),
                        title: Text('Page ${i + 1}'),
                        subtitle: Text(_pages[i].name,
                            overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: 'Remove page ${i + 1}',
                          icon: const Icon(Icons.delete_outlined),
                          onPressed: busy
                              ? null
                              : () => setState(() => _pages.removeAt(i)),
                        ),
                      ),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: busy
                  ? _ReadingPanel(
                      progress: _progress!,
                      index: _readIndex,
                      total: _readTotal,
                      onCancel: () => setState(() => _cancelled = true),
                    )
                  : ListenableBuilder(
                      listenable: Listenable.merge(
                          [settings, AppServices.instance.ai]),
                      builder: (context, _) {
                        final ai = AppServices.instance.ai
                            .availability(AiFeature.pageOcr);
                        final hasKey = ai.ready;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _EngineCards(
                              engine: _engine,
                              hasKey: hasKey,
                              aiName: ai.providerName ?? 'AI',
                              blockedReason: ai.reason,
                              showCost: ai.choice?.provider == 'anthropic',
                              pageCount: _pages.length,
                              onChanged: (e) =>
                                  setState(() => _engine = e),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 52)),
                              onPressed: _pages.isEmpty ||
                                      (_engine == _Engine.ai && !hasKey)
                                  ? null
                                  : _read,
                              icon: const Icon(
                                  Icons.document_scanner_outlined),
                              label: Text(_pages.isEmpty
                                  ? 'Read text'
                                  : 'Read text from ${_pages.length} '
                                      '${_pages.length == 1 ? 'page' : 'pages'}'),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Numbered stepper header for the Capture > Order > Read > Review > Save
/// flow. Display only; [current] is the 0-based stage.
class _FlowSteps extends StatelessWidget {
  final int current;

  const _FlowSteps({required this.current});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _stages.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  margin:
                      const EdgeInsets.only(top: 13, left: 4, right: 4),
                  color:
                      i <= current ? scheme.primary : scheme.outlineVariant,
                ),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StepCircle(index: i, current: current),
                const SizedBox(height: 2),
                Text(
                  _stages[i],
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight:
                        i == current ? FontWeight.w700 : FontWeight.w400,
                    color: i == current
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StepCircle extends StatelessWidget {
  final int index;
  final int current;

  const _StepCircle({required this.index, required this.current});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = index < current;
    final active = index == current;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done || active ? scheme.primary : Colors.transparent,
        border: Border.all(
          color: done || active ? scheme.primary : scheme.outlineVariant,
          width: active ? 2 : 1.5,
        ),
      ),
      child: done
          ? Icon(Icons.check, size: 16, color: scheme.onPrimary)
          : Text(
              '${index + 1}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

/// The two OCR engine options as selectable cards, with a live cost
/// estimate (Claude only; other providers price differently) and a set-up
/// link when the chosen provider is not ready for reading images.
/// The on-phone option is hidden where it cannot run (Windows).
class _EngineCards extends StatelessWidget {
  final _Engine engine;
  final bool hasKey;
  final String aiName;
  final String? blockedReason;
  final bool showCost;
  final int pageCount;
  final ValueChanged<_Engine> onChanged;

  const _EngineCards({
    required this.engine,
    required this.hasKey,
    required this.aiName,
    required this.blockedReason,
    required this.showCost,
    required this.pageCount,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (OnDevicePageReader.available) ...[
          _EngineCard(
            selected: engine == _Engine.device,
            enabled: true,
            icon: Icons.phone_android,
            title: 'On this phone',
            subtitle: 'Free, offline, Latin script only.',
            onTap: () => onChanged(_Engine.device),
          ),
          const SizedBox(height: 8),
        ],
        _EngineCard(
          selected: engine == _Engine.ai,
          enabled: hasKey,
          icon: Icons.auto_awesome,
          title: 'AI · $aiName',
          subtitle: hasKey
              ? 'Any language incl. Telugu. Sends the photo to $aiName with '
                  'your key.'
              : (blockedReason ?? 'Set up an AI provider that reads images.'),
          onTap: hasKey ? () => onChanged(_Engine.ai) : null,
        ),
        if (engine == _Engine.ai && hasKey && pageCount > 0) ...[
          const SizedBox(height: 6),
          Text(
            showCost
                ? _costEstimate(pageCount)
                : 'Cost depends on your $aiName plan and model.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        if (engine == _Engine.ai && !hasKey)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const AiProvidersScreen())),
              icon: const Icon(Icons.key_outlined),
              label: const Text('AI Providers'),
            ),
          ),
      ],
    );
  }
}

String _costEstimate(int pageCount) {
  final low = pageCount * _costLowPerPage;
  final high = pageCount * _costHighPerPage;
  final count = '$pageCount ${pageCount == 1 ? 'page' : 'pages'}';
  return '$count, about \$${low.toStringAsFixed(2)}'
      '–\$${high.toStringAsFixed(2)}';
}

class _EngineCard extends StatelessWidget {
  final bool selected;
  final bool enabled;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _EngineCard({
    required this.selected,
    required this.enabled,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  Icon(icon,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleSmall),
                        Text(subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reading progress: the existing status line and cancel path, plus a
/// progress bar and one status chip per page.
class _ReadingPanel extends StatelessWidget {
  final String progress;
  final int index;
  final int total;
  final VoidCallback onCancel;

  const _ReadingPanel({
    required this.progress,
    required this.index,
    required this.total,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 16),
          Expanded(child: Text(progress)),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
        ]),
        const SizedBox(height: 8),
        LinearProgressIndicator(
            value: total == 0 ? null : index / total),
        if (total > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < total; i++)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: i < index
                      ? Icon(Icons.check,
                          size: 16, color: scheme.primary)
                      : i == index
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.5))
                          : Icon(Icons.hourglass_empty,
                              size: 16,
                              color: scheme.onSurfaceVariant),
                  label: Text('${i + 1}',
                      style: theme.textTheme.labelMedium),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Check and fix the text read from the photos, name the book (or pick a
/// photo book to add these pages to), and save it.
class _ReviewScreen extends StatefulWidget {
  final List<String> paragraphs;

  const _ReviewScreen({required this.paragraphs});

  @override
  State<_ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<_ReviewScreen> {
  final _library = AppServices.instance.library;
  late final _text =
      TextEditingController(text: widget.paragraphs.join('\n\n'));
  late final _title = TextEditingController(text: _defaultTitle());

  /// The photo book these pages are added to, or null for a new book.
  Book? _addTo;
  bool _saving = false;

  List<Book> get _photoBooks =>
      [for (final b in _library.books) if (b.kind == BookKind.photos) b];

  static String _defaultTitle() {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final now = DateTime.now();
    return 'Scanned pages, ${now.day} ${months[now.month - 1]}';
  }

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final paragraphs = paragraphsFromText(_text.text);
    if (paragraphs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('There is no text.')));
      return;
    }
    setState(() => _saving = true);
    final Book book;
    final target = _addTo;
    if (target == null) {
      final title =
          _title.text.trim().isEmpty ? _defaultTitle() : _title.text.trim();
      book = await _library.addImported(
          ImportedBook(title, null, chaptersFromPhotos(paragraphs, 'Part 1')),
          BookKind.photos);
    } else {
      book = target;
      await _library.appendImported(
          book,
          chaptersFromPhotos(
              paragraphs, 'Part ${book.chapters.length + 1}'));
    }
    if (!mounted) return;
    await Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)),
        (route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final photoBooks = _photoBooks;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Check the text'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _FlowSteps(current: _saving ? 4 : 3),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (photoBooks.isNotEmpty) ...[
                    DropdownButtonFormField<Book?>(
                      initialValue: _addTo,
                      decoration: const InputDecoration(
                          labelText: 'Save to',
                          border: OutlineInputBorder()),
                      items: [
                        const DropdownMenuItem(
                            value: null, child: Text('A new book')),
                        for (final b in photoBooks)
                          DropdownMenuItem(
                              value: b,
                              child: Text('Add to “${b.title}”',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (b) => setState(() => _addTo = b),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_addTo == null) ...[
                    TextField(
                      controller: _title,
                      decoration: const InputDecoration(
                          labelText: 'Book title',
                          border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Fix any misread words. A blank line starts a new paragraph; '
                    'lines like “Chapter 2” start a new chapter.',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: theme.textTheme.bodyLarge,
                      decoration:
                          const InputDecoration(border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
