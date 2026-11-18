import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../books/imported_book.dart';
import '../books/ocr_text.dart';
import '../books/page_reader.dart';
import '../books/photo_book.dart';
import '../library/library.dart';
import '../services/app_services.dart';
import 'book_index_screen.dart';

/// Photos are scaled down to this long side: plenty for print, and keeps
/// each well under the AI's 5 MB limit.
const _maxSide = 2400.0;
const _quality = 88;

enum _Engine { device, ai }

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

  bool get _canUseCamera => _picker.supportsImageSource(ImageSource.camera);
  bool get _hasKey => AppServices.instance.settings.hasApiKey;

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
        : AiPageReader(s.settings.apiKey!);
    final pages = <List<String>>[];
    setState(() {
      _cancelled = false;
      _progress = 'Reading page 1 of ${_pages.length}…';
    });
    try {
      for (final (i, photo) in _pages.indexed) {
        if (_cancelled) break;
        setState(
            () => _progress = 'Reading page ${i + 1} of ${_pages.length}…');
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
    return Scaffold(
      appBar: AppBar(title: const Text('Photos to audio')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(children: [
              if (_canUseCamera) ...[
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: busy ? null : _takePhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : _choosePhotos,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Choose photos'),
                ),
              ),
            ]),
          ),
          Expanded(
            child: _pages.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'Photograph pages in order, one page per photo, '
                        'flat and in good light. You can drag pages to '
                        'reorder them.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: _pages.length,
                    buildDefaultDragHandles: !busy,
                    onReorderItem: (from, to) => setState(
                        () => _pages.insert(to, _pages.removeAt(from))),
                    itemBuilder: (context, i) => ListTile(
                      key: ObjectKey(_pages[i]),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.file(File(_pages[i].path),
                            width: 44,
                            height: 60,
                            fit: BoxFit.cover,
                            cacheWidth: 120),
                      ),
                      title: Text('Page ${i + 1}'),
                      trailing: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close),
                        onPressed: busy
                            ? null
                            : () => setState(() => _pages.removeAt(i)),
                      ),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: busy
                  ? Row(children: [
                      const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 3)),
                      const SizedBox(width: 16),
                      Expanded(child: Text(_progress!)),
                      TextButton(
                          onPressed: () => setState(() => _cancelled = true),
                          child: const Text('Cancel')),
                    ])
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EngineChoice(
                          engine: _engine,
                          hasKey: _hasKey,
                          onChanged: (e) => setState(() => _engine = e),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _pages.isEmpty ||
                                  (_engine == _Engine.ai && !_hasKey)
                              ? null
                              : _read,
                          icon: const Icon(Icons.document_scanner_outlined),
                          label: Text(_pages.isEmpty
                              ? 'Read text'
                              : 'Read text from ${_pages.length} '
                                  '${_pages.length == 1 ? 'page' : 'pages'}'),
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

class _EngineChoice extends StatelessWidget {
  final _Engine engine;
  final bool hasKey;
  final ValueChanged<_Engine> onChanged;

  const _EngineChoice(
      {required this.engine, required this.hasKey, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = switch (engine) {
      _Engine.device => 'Free and offline. English (Latin script) only.',
      _Engine.ai when hasKey =>
        'Any language, including తెలుగు. Uses your Anthropic API key.',
      _Engine.ai => 'Needs an Anthropic API key: add one in Settings.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (OnDevicePageReader.available)
          SegmentedButton<_Engine>(
            segments: const [
              ButtonSegment(
                  value: _Engine.device,
                  icon: Icon(Icons.phone_android),
                  label: Text('On this phone')),
              ButtonSegment(
                  value: _Engine.ai,
                  icon: Icon(Icons.auto_awesome),
                  label: Text('Claude AI')),
            ],
            selected: {engine},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        const SizedBox(height: 6),
        Text(note,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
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
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photoBooks.isNotEmpty) ...[
              DropdownButtonFormField<Book?>(
                initialValue: _addTo,
                decoration: const InputDecoration(
                    labelText: 'Save to', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: null, child: Text('A new book')),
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
                    labelText: 'Book title', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              'Fix any misread words. A blank line starts a new paragraph; '
              'lines like “Chapter 2” start a new chapter.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TextField(
                controller: _text,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: theme.textTheme.bodyLarge,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
